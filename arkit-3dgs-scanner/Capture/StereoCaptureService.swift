// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright 2026 Kuo Feng-Yuan (KuoFengYuan). See LICENSE and NOTICE.
//
// Experimental auxiliary ultra-wide stream for the ARKit 3DGS capture pipeline.
// The sidecar remains separate from the primary ARKit poses until real-device
// clock alignment and the AVFoundation extrinsic convention are validated.

import Foundation
import AVFoundation
import ARKit
import CoreMedia
import CoreVideo

nonisolated struct StereoCameraMetadata: Codable, Sendable {
    var schemaVersion: Int = 1
    var wideCameraName: String
    var wideCameraDeviceID: String
    var ultraWideCameraName: String
    var ultraWideCameraDeviceID: String
    var wideFromUltraWideExtrinsicBase64: String?
    /// Rotation R in column-major order (nine Float32 values converted to Double).
    var wideFromUltraWideRotationColumnMajor: [Double]?
    /// Translation t in millimeters, as defined by AVFoundation.
    var wideFromUltraWideTranslationMillimeters: [Double]?
    var wideFromUltraWideBaselineMillimeters: Double?
    var extrinsicDirection: String = "X_wide = R * X_ultraWide + t; source=ultraWide, destination=wide."
    var extrinsicRepresentation: String = "matrix_float4x3 column-major: 3x3 rotation followed by 3x1 translation; translation unit=millimeter."
    var timestampMapping: String = "AVCaptureSession.synchronizationClock -> CMClockGetHostTimeClock; matched against ARFrame.timestamp."
    var poseMatchToleranceMS: Double = 30
    var maxFramesPerSecond: Double = 5
    var imageOrientation: String = "sensor_native"
}

nonisolated struct StereoPoseSample: Sendable {
    var timestamp: Double
    var wideCameraToWorld: [Double]
}

/// Counts are diagnostic, not proof of stereo calibration. Pose deltas are measured after
/// converting the MultiCam clock to host monotonic time.
nonisolated struct StereoCaptureReport: Codable, Sendable {
    var schemaVersion: Int = 1
    var sourceFrames: Int
    var sampleRateDroppedFrames: Int
    var backpressureDroppedFrames: Int
    var pixelBufferCopyFailures: Int
    var poseMatchedFrames: Int
    var poseUnmatchedFrames: Int
    var intrinsicsAvailableFrames: Int
    var intrinsicsMissingFrames: Int
    var savedFrames: Int
    var writeFailures: Int
    var meanPoseDeltaMS: Double?
    var maxPoseDeltaMS: Double?
    var poseMatchToleranceMS: Double
    var configuredMaxFramesPerSecond: Double
}

nonisolated struct StereoFrameRecord: Codable, Sendable {
    var id: Int
    var imageFile: String
    var captureTimestamp: Double
    var timestampClock: String
    var matchedARFrameTimestamp: Double?
    var timestampDeltaMS: Double?
    var wideCameraToWorld: [Double]?
    var ultraWideIntrinsicsColumnMajor: [Double]?
    var width: Int
    var height: Int
    var poseMatchValid: Bool
}

nonisolated struct StereoKeyframe: @unchecked Sendable {
    let pixelBuffer: CVPixelBuffer
    let captureTimestamp: Double
    let timestampClock: String
    let matchedARFrameTimestamp: Double?
    let timestampDeltaMS: Double?
    let wideCameraToWorld: [Double]?
    let ultraWideIntrinsicsColumnMajor: [Double]?
    let width: Int
    let height: Int
    let poseMatchValid: Bool
}

nonisolated final class StereoCaptureService: NSObject, @unchecked Sendable {
    private enum CaptureError: LocalizedError {
        case unsupported
        case devicesUnavailable
        case inputUnavailable
        case outputUnavailable
        case connectionUnavailable
        case startFailed

        var errorDescription: String? {
            switch self {
            case .unsupported: "此裝置不支援 MultiCam。"
            case .devicesUnavailable: "無法取得後置廣角或超廣角相機。"
            case .inputUnavailable: "無法同時加入廣角與超廣角輸入。"
            case .outputUnavailable: "無法加入雙路影片輸出。"
            case .connectionUnavailable: "無法建立雙路相機連線。"
            case .startFailed: "MultiCam session 未能啟動。"
            }
        }
    }

    private let writer: FrameWriter
    private let session = AVCaptureMultiCamSession()
    private let sessionQueue = DispatchQueue(label: "SplatCapture.stereo.session", qos: .userInitiated)
    private let wideQueue = DispatchQueue(label: "SplatCapture.stereo.wide", qos: .userInitiated)
    private let ultraWideQueue = DispatchQueue(label: "SplatCapture.stereo.ultra-wide", qos: .userInitiated)
    private let wideOutput = AVCaptureVideoDataOutput()
    private let ultraWideOutput = AVCaptureVideoDataOutput()
    private let wideDevice: AVCaptureDevice
    private let ultraWideDevice: AVCaptureDevice
    private let poseLock = NSLock()
    private var poseSamples: [StereoPoseSample] = []
    private let clockLock = NSLock()
    private var captureClock: CMClock?
    private var pixelBufferPool: CVPixelBufferPool?
    /// Accessed only by the serial ultra-wide output delegate queue.
    private var lastAcceptedTimestamp: Double?
    private var isConfigured = false
    private let pendingWrites = DispatchGroup()
    // Keep at most two copied frames waiting for JPEG/disk work; never grow memory without bound.
    private let writeSlots = DispatchSemaphore(value: 2)
    private struct Metrics {
        var sourceFrames = 0
        var sampleRateDroppedFrames = 0
        var backpressureDroppedFrames = 0
        var pixelBufferCopyFailures = 0
        var poseMatchedFrames = 0
        var poseUnmatchedFrames = 0
        var intrinsicsAvailableFrames = 0
        var intrinsicsMissingFrames = 0
        var savedFrames = 0
        var writeFailures = 0
        var poseDeltaTotalMS = 0.0
        var poseDeltaMaxMS = 0.0
    }
    private let metricsLock = NSLock()
    private var metrics = Metrics()

    let metadata: StereoCameraMetadata

    init(writer: FrameWriter) throws {
        guard AVCaptureMultiCamSession.isMultiCamSupported else {
            throw CaptureError.unsupported
        }
        guard let wide = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let ultra = AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back) else {
            throw CaptureError.devicesUnavailable
        }
        self.writer = writer
        wideDevice = wide
        ultraWideDevice = ultra
        let extrinsic = AVCaptureDevice.extrinsicMatrix(from: ultra, to: wide)
        let components = Self.extrinsicComponents(extrinsic)
        metadata = StereoCameraMetadata(
            wideCameraName: wide.localizedName,
            wideCameraDeviceID: wide.uniqueID,
            ultraWideCameraName: ultra.localizedName,
            ultraWideCameraDeviceID: ultra.uniqueID,
            wideFromUltraWideExtrinsicBase64: extrinsic?.base64EncodedString(),
            wideFromUltraWideRotationColumnMajor: components?.rotation,
            wideFromUltraWideTranslationMillimeters: components?.translationMillimeters,
            wideFromUltraWideBaselineMillimeters: components?.baselineMillimeters
        )
        super.init()
    }

    private struct ExtrinsicComponents {
        var rotation: [Double]
        var translationMillimeters: [Double]
        var baselineMillimeters: Double
    }

    /// Apple's API returns matrix_float4x3: four column vectors of three Float32 values.
    /// Keep the original Data too; this decoded form is metadata only, not yet a validated
    /// ARKit camera-to-world transform.
    private static func extrinsicComponents(_ data: Data?) -> ExtrinsicComponents? {
        let stride = MemoryLayout<Float>.size
        guard let data, data.count == stride * 12 else { return nil }
        let values = data.withUnsafeBytes { raw -> [Double] in
            (0..<12).map { index in
                Double(raw.loadUnaligned(fromByteOffset: index * stride, as: Float.self))
            }
        }
        guard values.allSatisfy(\.isFinite) else { return nil }
        let translation = Array(values[9..<12])
        let length = sqrt(translation.reduce(0.0) { $0 + $1 * $1 })
        return ExtrinsicComponents(rotation: Array(values[0..<9]),
                                   translationMillimeters: translation,
                                   baselineMillimeters: length)
    }

    func recordARFrame(timestamp: Double, cameraToWorld: [Double]) {
        guard timestamp.isFinite, cameraToWorld.count == 16 else { return }
        poseLock.lock()
        poseSamples.append(StereoPoseSample(timestamp: timestamp, wideCameraToWorld: cameraToWorld))
        if poseSamples.count > 240 {
            poseSamples.removeFirst(poseSamples.count - 240)
        }
        poseLock.unlock()
    }

    private func updateMetrics(_ update: (inout Metrics) -> Void) {
        metricsLock.lock()
        update(&metrics)
        metricsLock.unlock()
    }

    private func captureReport() -> StereoCaptureReport {
        metricsLock.lock()
        let value = metrics
        metricsLock.unlock()
        return StereoCaptureReport(
            sourceFrames: value.sourceFrames,
            sampleRateDroppedFrames: value.sampleRateDroppedFrames,
            backpressureDroppedFrames: value.backpressureDroppedFrames,
            pixelBufferCopyFailures: value.pixelBufferCopyFailures,
            poseMatchedFrames: value.poseMatchedFrames,
            poseUnmatchedFrames: value.poseUnmatchedFrames,
            intrinsicsAvailableFrames: value.intrinsicsAvailableFrames,
            intrinsicsMissingFrames: value.intrinsicsMissingFrames,
            savedFrames: value.savedFrames,
            writeFailures: value.writeFailures,
            meanPoseDeltaMS: value.poseMatchedFrames > 0
                ? value.poseDeltaTotalMS / Double(value.poseMatchedFrames) : nil,
            maxPoseDeltaMS: value.poseMatchedFrames > 0 ? value.poseDeltaMaxMS : nil,
            poseMatchToleranceMS: metadata.poseMatchToleranceMS,
            configuredMaxFramesPerSecond: metadata.maxFramesPerSecond
        )
    }

    private func setCaptureClock(_ clock: CMClock?) {
        clockLock.lock()
        captureClock = clock
        clockLock.unlock()
    }

    private func currentCaptureClock() -> CMClock? {
        clockLock.lock()
        defer { clockLock.unlock() }
        return captureClock
    }

    func start() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            sessionQueue.async {
                do {
                    if !self.isConfigured { try self.configureSession() }
                    self.session.startRunning()
                    guard self.session.isRunning else { throw CaptureError.startFailed }
                    self.setCaptureClock(self.session.synchronizationClock)
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func stop() async {
        await withCheckedContinuation { continuation in
            sessionQueue.async {
                if self.session.isRunning { self.session.stopRunning() }
                continuation.resume()
            }
        }
        // Drain both AVFoundation delegate queues before waiting for actor writes.
        await withCheckedContinuation { continuation in
            wideQueue.async { continuation.resume() }
        }
        await withCheckedContinuation { continuation in
            ultraWideQueue.async { continuation.resume() }
        }
        await withCheckedContinuation { continuation in
            pendingWrites.notify(queue: DispatchQueue.global(qos: .utility)) {
                continuation.resume()
            }
        }
        await writer.writeStereoReport(captureReport())
        await writer.flushStereo()
    }

    private func configureSession() throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .inputPriority

        let wideInput = try AVCaptureDeviceInput(device: wideDevice)
        let ultraInput = try AVCaptureDeviceInput(device: ultraWideDevice)
        guard session.canAddInput(wideInput), session.canAddInput(ultraInput) else {
            throw CaptureError.inputUnavailable
        }
        session.addInputWithNoConnections(wideInput)
        session.addInputWithNoConnections(ultraInput)

        wideOutput.alwaysDiscardsLateVideoFrames = true
        ultraWideOutput.alwaysDiscardsLateVideoFrames = true
        guard session.canAddOutput(wideOutput), session.canAddOutput(ultraWideOutput) else {
            throw CaptureError.outputUnavailable
        }
        session.addOutputWithNoConnections(wideOutput)
        session.addOutputWithNoConnections(ultraWideOutput)

        guard let widePort = wideInput.ports.first(where: { $0.mediaType == .video }),
              let ultraPort = ultraInput.ports.first(where: { $0.mediaType == .video }) else {
            throw CaptureError.connectionUnavailable
        }
        let wideConnection = AVCaptureConnection(inputPorts: [widePort], output: wideOutput)
        let ultraConnection = AVCaptureConnection(inputPorts: [ultraPort], output: ultraWideOutput)
        guard session.canAddConnection(wideConnection), session.canAddConnection(ultraConnection) else {
            throw CaptureError.connectionUnavailable
        }
        // Factory physical-camera extrinsics are only valid for unstabilized image geometry.
        wideConnection.preferredVideoStabilizationMode = .off
        ultraConnection.preferredVideoStabilizationMode = .off
        session.addConnection(wideConnection)
        session.addConnection(ultraConnection)

        if ultraConnection.isCameraIntrinsicMatrixDeliverySupported {
            ultraConnection.isCameraIntrinsicMatrixDeliveryEnabled = true
        }
        wideOutput.setSampleBufferDelegate(self, queue: wideQueue)
        ultraWideOutput.setSampleBufferDelegate(self, queue: ultraWideQueue)
        isConfigured = true
    }

    private func nearestPose(to timestamp: Double) -> (StereoPoseSample, Double)? {
        poseLock.lock()
        defer { poseLock.unlock() }
        guard let pose = poseSamples.min(by: {
            abs($0.timestamp - timestamp) < abs($1.timestamp - timestamp)
        }) else { return nil }
        return (pose, abs(pose.timestamp - timestamp))
    }

    private static func intrinsicValues(from sampleBuffer: CMSampleBuffer) -> [Double]? {
        guard let attachment = CMGetAttachment(
            sampleBuffer,
            key: kCMSampleBufferAttachmentKey_CameraIntrinsicMatrix,
            attachmentModeOut: nil
        ), let data = attachment as? Data,
           data.count >= MemoryLayout<Float>.size * 9 else { return nil }
        return data.withUnsafeBytes { raw in
            let values = raw.bindMemory(to: Float.self)
            return (0..<9).map { Double(values[$0]) }
        }
    }
}

nonisolated extension StereoCaptureService: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(_ output: AVCaptureOutput,
                                   didOutput sampleBuffer: CMSampleBuffer,
                                   from connection: AVCaptureConnection) {
        guard output === ultraWideOutput else { return }
        updateMetrics { $0.sourceFrames += 1 }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let timestamp: Double
        let clockDomain: String
        if let captureClock = currentCaptureClock() {
            let hostTime = CMSyncConvertTime(pts, from: captureClock, to: CMClockGetHostTimeClock())
            timestamp = CMTimeGetSeconds(hostTime)
            clockDomain = "host_monotonic"
        } else {
            timestamp = CMTimeGetSeconds(pts)
            clockDomain = "capture_session_unconverted"
        }
        guard timestamp.isFinite else { return }
        // Keep the sidecar useful for pose pairing without writing every 30/60 FPS camera frame.
        // Update the timestamp only after acquiring a bounded write slot, so backpressure does not
        // accidentally consume a sampling interval and discard the next otherwise-valid frame.
        let minimumInterval = 1.0 / metadata.maxFramesPerSecond
        if let last = lastAcceptedTimestamp, timestamp >= last,
           timestamp - last < minimumInterval {
            updateMetrics { $0.sampleRateDroppedFrames += 1 }
            return
        }
        // Capture callbacks must never enqueue an unbounded number of full-resolution buffers.
        guard writeSlots.wait(timeout: .now()) == .success else {
            updateMetrics { $0.backpressureDroppedFrames += 1 }
            return
        }
        lastAcceptedTimestamp = timestamp
        guard let source = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            updateMetrics { $0.pixelBufferCopyFailures += 1 }
            writeSlots.signal()
            return
        }
        let width = CVPixelBufferGetWidth(source)
        let height = CVPixelBufferGetHeight(source)
        if pixelBufferPool == nil {
            pixelBufferPool = PixelBufferUtil.makePool(
                width: width,
                height: height,
                pixelFormat: CVPixelBufferGetPixelFormatType(source)
            )
        }
        guard let pool = pixelBufferPool,
              let copy = PixelBufferUtil.clone(source, pool: pool) else {
            updateMetrics { $0.pixelBufferCopyFailures += 1 }
            writeSlots.signal()
            return
        }

        let match = clockDomain == "host_monotonic" ? nearestPose(to: timestamp) : nil
        let deltaMS = match.map { $0.1 * 1000 }
        let poseValid = deltaMS.map { $0 <= metadata.poseMatchToleranceMS } ?? false
        let intrinsics = Self.intrinsicValues(from: sampleBuffer)
        updateMetrics {
            if poseValid, let deltaMS {
                $0.poseMatchedFrames += 1
                $0.poseDeltaTotalMS += deltaMS
                $0.poseDeltaMaxMS = max($0.poseDeltaMaxMS, deltaMS)
            } else {
                $0.poseUnmatchedFrames += 1
            }
            if intrinsics != nil { $0.intrinsicsAvailableFrames += 1 }
            else { $0.intrinsicsMissingFrames += 1 }
        }
        let record = StereoKeyframe(
            pixelBuffer: copy,
            captureTimestamp: timestamp,
            timestampClock: clockDomain,
            matchedARFrameTimestamp: poseValid ? match?.0.timestamp : nil,
            timestampDeltaMS: deltaMS,
            wideCameraToWorld: poseValid ? match?.0.wideCameraToWorld : nil,
            ultraWideIntrinsicsColumnMajor: intrinsics,
            width: width,
            height: height,
            poseMatchValid: poseValid
        )

        pendingWrites.enter()
        Task {
            defer {
                pendingWrites.leave()
                writeSlots.signal()
            }
            do {
                try await writer.writeStereo(record)
                updateMetrics { $0.savedFrames += 1 }
            } catch {
                updateMetrics { $0.writeFailures += 1 }
                print("[StereoCapture] 超廣角影像寫入失敗：\(error.localizedDescription)")
            }
        }
    }
}
