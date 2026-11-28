// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright 2026 Kuo Feng-Yuan (KuoFengYuan). See LICENSE and NOTICE.
//
//  FrameWriter.swift
//  fable — 非同步關鍵幀寫入（actor：JPEG 編碼 / 深度 raw / poses.jsonl）
//
//  actor 序列化 JPEG 編碼與磁碟 I/O，主執行緒只複製相機 buffer。
//  實際排隊、編碼與寫檔耗時分別量測；不假設固定照片 FPS 或真機耗時。
//  背壓由 CaptureController.pendingWrites 控制，佇列滿時直接跳過該幀。

import Foundation
import CoreImage
import CoreVideo
import ImageIO

actor FrameWriter {

    private let sessionDir: URL
    private let imagesDir: URL
    private let depthDir: URL?
    private var posesHandle: FileHandle?
    private let jpegQuality: Double
    private let denoiseISOThreshold: Double
    private let denoiseMaxNoiseLevel: Double
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    private let encoder: JSONEncoder
    private(set) var records: [FrameRecord] = []

    // Stereo is an auxiliary sidecar, not part of primary ARKit poses.
    private var stereoImagesDir: URL?
    private var stereoRecordsHandle: FileHandle?
    private var stereoFrameIndex = 0

    init(sessionDir: URL, saveDepth: Bool, jpegQuality: Double,
         denoiseISOThreshold: Double = .infinity, denoiseMaxNoiseLevel: Double = 0) throws {
        self.sessionDir = sessionDir
        self.jpegQuality = jpegQuality
        self.denoiseISOThreshold = denoiseISOThreshold
        self.denoiseMaxNoiseLevel = denoiseMaxNoiseLevel

        imagesDir = sessionDir.appendingPathComponent("images", isDirectory: true)
        try FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)

        if saveDepth {
            let d = sessionDir.appendingPathComponent("depth", isDirectory: true)
            try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            depthDir = d
        } else {
            depthDir = nil
        }

        let posesURL = sessionDir.appendingPathComponent("poses.jsonl")
        FileManager.default.createFile(atPath: posesURL.path, contents: nil)
        posesHandle = try FileHandle(forWritingTo: posesURL)

        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        encoder = enc
    }

    enum WriteError: LocalizedError {
        case closed, jpegEncoding, stereoNotPrepared, stereoJpegEncoding
        var errorDescription: String? {
            switch self {
            case .closed: return L10n.text("掃描檔案已關閉")
            case .jpegEncoding: return L10n.text("無法編碼影像")
            case .stereoNotPrepared: return L10n.text("雙攝輔助資料夾尚未準備")
            case .stereoJpegEncoding: return L10n.text("無法編碼超廣角影像")
            }
        }
    }

    struct WriteTiming: Sendable {
        var queueMS: Double
        var jpegMS: Double
        var fileWriteMS: Double
    }

    @discardableResult
    func write(_ kf: Keyframe, enqueuedAt: TimeInterval? = nil) throws -> WriteTiming {
        let started = ProcessInfo.processInfo.systemUptime
        return try autoreleasepool {
            try writeOwned(kf, started: started, enqueuedAt: enqueuedAt)
        }
    }

    private func writeOwned(_ kf: Keyframe, started: TimeInterval, enqueuedAt: TimeInterval?) throws -> WriteTiming {
        guard let posesHandle else { throw WriteError.closed }
        var record = kf.record
        // JPEG 編碼（sensor 原始方向，與 intrinsics / transform 自洽）
        let src = CIImage(cvPixelBuffer: kf.pixelBuffer)
        var ci = src
        if let level = noiseLevel(forISO: record.iso) {
            // inputSharpness 刻意壓在 0.2（Apple 預設 0.4）：降噪後的再銳化會沿邊緣造光暈，
            // 那是憑空生出來、且各幀不一致的高頻 —— 3DGS 會試圖用高斯去解釋它。
            ci = src.applyingFilter("CINoiseReduction",
                                    parameters: ["inputNoiseLevel": level,
                                                 "inputSharpness": 0.2])
                    .cropped(to: src.extent)
        }
        let qualityKey = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        guard let jpeg = ciContext.jpegRepresentation(of: ci, colorSpace: colorSpace,
                                                      options: [qualityKey: jpegQuality]) else {
            throw WriteError.jpegEncoding
        }
        let encodedAt = ProcessInfo.processInfo.systemUptime
        try jpeg.write(to: imagesDir.appendingPathComponent(record.imageFile), options: [.atomic])

        // 深度 / 信心圖（raw little-endian，Python 端 np.fromfile 直接讀）
        if let depthDir, let depthData = kf.depthData, let depthName = record.depthFile {
            try depthData.write(to: depthDir.appendingPathComponent(depthName))
            if let confData = kf.confidenceData, let confName = record.confidenceFile {
                try confData.write(to: depthDir.appendingPathComponent(confName))
            }
        } else {
            record.depthFile = nil
            record.confidenceFile = nil
        }

        // poses.jsonl：一幀一行，即寫即 flush 到 handle（中途 crash 也不丟已拍資料）
        var line = try encoder.encode(record)
        line.append(0x0A)
        try posesHandle.write(contentsOf: line)
        records.append(record)
        return WriteTiming(queueMS: max(0, started - (enqueuedAt ?? started)) * 1000,
                           jpegMS: (encodedAt - started) * 1000,
                           fileWriteMS: (ProcessInfo.processInfo.systemUptime - encodedAt) * 1000)
    }

    /// Prepare a separate sidecar. Existing records are appended when the user resumes a scan.
    func prepareStereo(metadata: StereoCameraMetadata) throws {
        let stereoDir = sessionDir.appendingPathComponent("stereo", isDirectory: true)
        let imagesDir = stereoDir.appendingPathComponent("ultra_wide", isDirectory: true)
        try FileManager.default.createDirectory(at: imagesDir, withIntermediateDirectories: true)

        let cameraURL = stereoDir.appendingPathComponent("camera.json")
        let cameraData = try encoder.encode(metadata)
        try cameraData.write(to: cameraURL, options: [.atomic])

        let recordsURL = stereoDir.appendingPathComponent("frames.jsonl")
        if stereoRecordsHandle == nil {
            if FileManager.default.fileExists(atPath: recordsURL.path),
               let existing = try? Data(contentsOf: recordsURL) {
                stereoFrameIndex = existing.reduce(into: 0) { count, byte in
                    if byte == 0x0A { count += 1 }
                }
            } else {
                FileManager.default.createFile(atPath: recordsURL.path, contents: nil)
            }
            stereoRecordsHandle = try FileHandle(forWritingTo: recordsURL)
            try stereoRecordsHandle?.seekToEnd()
        }
        stereoImagesDir = imagesDir
    }

    /// Encode and append one ultra-wide frame. Invalid pose matches are still retained,
    /// but their pose fields stay nil and poseMatchValid is false.
    func writeStereo(_ packet: StereoKeyframe) throws {
        guard let stereoImagesDir, let stereoRecordsHandle else {
            throw WriteError.stereoNotPrepared
        }
        let nextID = stereoFrameIndex + 1
        let filename = String(format: "ultra_%06d.jpg", nextID)
        let image = CIImage(cvPixelBuffer: packet.pixelBuffer)
        let qualityKey = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        guard let jpeg = ciContext.jpegRepresentation(of: image, colorSpace: colorSpace,
                                                      options: [qualityKey: jpegQuality]) else {
            throw WriteError.stereoJpegEncoding
        }
        try jpeg.write(to: stereoImagesDir.appendingPathComponent(filename), options: [.atomic])

        let record = StereoFrameRecord(
            id: nextID,
            imageFile: "ultra_wide/\(filename)",
            captureTimestamp: packet.captureTimestamp,
            timestampClock: packet.timestampClock,
            matchedARFrameTimestamp: packet.matchedARFrameTimestamp,
            timestampDeltaMS: packet.timestampDeltaMS,
            wideCameraToWorld: packet.wideCameraToWorld,
            ultraWideIntrinsicsColumnMajor: packet.ultraWideIntrinsicsColumnMajor,
            width: packet.width,
            height: packet.height,
            poseMatchValid: packet.poseMatchValid
        )
        var line = try encoder.encode(record)
        line.append(0x0A)
        try stereoRecordsHandle.write(contentsOf: line)
        stereoFrameIndex = nextID
    }

    /// Writes a summary after capture callbacks and all sidecar writes have drained.
    func writeStereoReport(_ report: StereoCaptureReport) {
        let stereoDir = sessionDir.appendingPathComponent("stereo", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: stereoDir, withIntermediateDirectories: true)
            let reportURL = stereoDir.appendingPathComponent("report.json")
            var combined = report
            // A scan can be paused in the background and resumed. Keep one cumulative report
            // that describes every stereo segment appended to this scan's sidecar.
            if let previousData = try? Data(contentsOf: reportURL),
               let previous = try? JSONDecoder().decode(StereoCaptureReport.self, from: previousData) {
                let previousMatched = previous.poseMatchedFrames
                let currentMatched = report.poseMatchedFrames
                let totalMatched = previousMatched + currentMatched
                combined.sourceFrames += previous.sourceFrames
                combined.sampleRateDroppedFrames += previous.sampleRateDroppedFrames
                combined.backpressureDroppedFrames += previous.backpressureDroppedFrames
                combined.pixelBufferCopyFailures += previous.pixelBufferCopyFailures
                combined.poseMatchedFrames = totalMatched
                combined.poseUnmatchedFrames += previous.poseUnmatchedFrames
                combined.intrinsicsAvailableFrames += previous.intrinsicsAvailableFrames
                combined.intrinsicsMissingFrames += previous.intrinsicsMissingFrames
                combined.savedFrames += previous.savedFrames
                combined.writeFailures += previous.writeFailures
                if totalMatched > 0 {
                    let weightedDelta =
                        (previous.meanPoseDeltaMS ?? 0) * Double(previousMatched)
                        + (report.meanPoseDeltaMS ?? 0) * Double(currentMatched)
                    combined.meanPoseDeltaMS = weightedDelta / Double(totalMatched)
                    combined.maxPoseDeltaMS = max(previous.maxPoseDeltaMS ?? 0,
                                                   report.maxPoseDeltaMS ?? 0)
                }
            }
            let reportEncoder = JSONEncoder()
            reportEncoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try reportEncoder.encode(combined)
            try data.write(to: reportURL, options: [.atomic])
        } catch {
            print("[StereoCapture] 無法儲存同步驗收報告：\(error.localizedDescription)")
        }
    }

    func flushStereo() {
        try? stereoRecordsHandle?.synchronize()
    }

    /// ISO → 降噪強度。門檻以下回 nil（完全不套濾鏡，連 GPU pass 都省）。
    /// 強度隨 ISO 以 log2 內插：門檻處 0、4× 門檻處封頂。
    /// 用 log 而非線性，是因為雜訊的標準差大致 ∝ √ISO、感知上也是對數的。
    private func noiseLevel(forISO iso: Double) -> Double? {
        guard denoiseMaxNoiseLevel > 0, iso > denoiseISOThreshold else { return nil }
        let t = min(1, log2(iso / denoiseISOThreshold) / 2)     // 2 個 stop 到頂
        let level = denoiseMaxNoiseLevel * t
        return level > 1e-4 ? level : nil
    }

    /// Encoding has drained before offline work starts; release Core Image/Metal caches while
    /// keeping the writer open so resume does not lose the append-only capture records.
    func releaseEncodingCaches() { ciContext.clearCaches() }

    /// 讀取目前累積的紀錄（不關檔 —— review 後仍可「繼續掃描」續寫）
    func snapshotRecords() -> [FrameRecord] {
        records
    }

    /// 關檔並回傳全部成功寫入的紀錄（確認匯出時呼叫）
    func finish() -> [FrameRecord] {
        try? posesHandle?.close()
        posesHandle = nil
        try? stereoRecordsHandle?.synchronize()
        try? stereoRecordsHandle?.close()
        stereoRecordsHandle = nil
        return records
    }
}