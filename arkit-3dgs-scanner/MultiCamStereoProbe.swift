// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright 2026 Kuo Feng-Yuan (KuoFengYuan). See LICENSE and NOTICE.
//
// Temporary research diagnostic: checks rear Wide + Ultra Wide simultaneous capture,
// measures delivered frame rates/timestamp deltas, and optionally tests ARSession coexistence.

import SwiftUI
import Combine
import AVFoundation
import ARKit

@MainActor
final class MultiCamStereoProbe: NSObject, ObservableObject {
    @Published var report = "准备检查相机能力…"
    @Published var wideFPS = 0.0
    @Published var ultraFPS = 0.0
    @Published var wideFrames = 0
    @Published var ultraFrames = 0
    @Published var isRunning = false
    @Published var isTestingAR = false
    @Published var arState = "ARKit 尚未启动"

    private let session = AVCaptureMultiCamSession()
    private let sessionQueue = DispatchQueue(label: "StereoProbe.session", qos: .userInitiated)
    private let wideOutput = AVCaptureVideoDataOutput()
    private let ultraOutput = AVCaptureVideoDataOutput()
    private let wideQueue = DispatchQueue(label: "StereoProbe.wide", qos: .userInitiated)
    private let ultraQueue = DispatchQueue(label: "StereoProbe.ultra", qos: .userInitiated)
    private var wideDevice: AVCaptureDevice?
    private var ultraDevice: AVCaptureDevice?
    private var wideTimes: [Double] = []
    private var ultraTimes: [Double] = []
    private var arSession: ARSession?

    func inspect() {
        let multicam = AVCaptureMultiCamSession.isMultiCamSupported
        let wide = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        let ultra = AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back)
        let dualWide = AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back)
        wideDevice = wide
        ultraDevice = ultra
        report = """
        硬件能力检查
        MultiCam 支持：\(multicam ? "是" : "否")
        后置广角：\(wide?.localizedName ?? "未发现")
        后置超广角：\(ultra?.localizedName ?? "未发现")
        双广角虚拟设备：\(dualWide?.localizedName ?? "未发现")
        广角 + 超广角物理输入：\(wide != nil && ultra != nil ? "均可枚举" : "缺少设备")
        """
    }

    func start() {
        Task { await startAuthorized() }
    }

    private func startAuthorized() async {
        var authorization = AVCaptureDevice.authorizationStatus(for: .video)
        if authorization == .notDetermined {
            authorization = await AVCaptureDevice.requestAccess(for: .video) ? .authorized : .denied
        }
        guard authorization == .authorized else {
            report += "\n\n相機權限未授權；請在系統設定允許相機存取。"
            return
        }
        guard AVCaptureMultiCamSession.isMultiCamSupported else {
            report += "\n\n此设备/系统不支持 AVCaptureMultiCamSession。"
            return
        }
        guard let wideDevice, let ultraDevice else {
            inspect()
            report += "\n\n无法取得广角或超广角设备。"
            return
        }
        stop()
        wideTimes.removeAll()
        ultraTimes.removeAll()
        wideFrames = 0
        ultraFrames = 0
        do {
            session.beginConfiguration()
            session.sessionPreset = .inputPriority

            let wideInput = try AVCaptureDeviceInput(device: wideDevice)
            let ultraInput = try AVCaptureDeviceInput(device: ultraDevice)
            guard session.canAddInput(wideInput), session.canAddInput(ultraInput) else {
                session.commitConfiguration()
                report += "\n\n失败：MultiCam 无法同时添加两路物理相机输入。"
                return
            }
            session.addInputWithNoConnections(wideInput)
            session.addInputWithNoConnections(ultraInput)

            wideOutput.alwaysDiscardsLateVideoFrames = true
            ultraOutput.alwaysDiscardsLateVideoFrames = true
            wideOutput.setSampleBufferDelegate(self, queue: wideQueue)
            ultraOutput.setSampleBufferDelegate(self, queue: ultraQueue)
            guard session.canAddOutput(wideOutput), session.canAddOutput(ultraOutput) else {
                session.commitConfiguration()
                report += "\n\n失败：无法添加双路视频输出。"
                return
            }
            session.addOutputWithNoConnections(wideOutput)
            session.addOutputWithNoConnections(ultraOutput)

            let widePort = wideInput.ports.first(where: { $0.mediaType == .video })
            let ultraPort = ultraInput.ports.first(where: { $0.mediaType == .video })
            guard let widePort, let ultraPort else {
                session.commitConfiguration()
                report += "\n\n失败：视频输入端口不存在。"
                return
            }
            let wideConnection = AVCaptureConnection(inputPorts: [widePort], output: wideOutput)
            let ultraConnection = AVCaptureConnection(inputPorts: [ultraPort], output: ultraOutput)
            guard session.canAddConnection(wideConnection), session.canAddConnection(ultraConnection) else {
                session.commitConfiguration()
                report += "\n\n失败：无法连接两路视频输出。"
                return
            }
            session.addConnection(wideConnection)
            session.addConnection(ultraConnection)
            session.commitConfiguration()

            let started = await withCheckedContinuation { continuation in
                sessionQueue.async {
                    self.session.startRunning()
                    continuation.resume(returning: self.session.isRunning)
                }
            }
            isRunning = started
            report += "\n\n双摄采集：\(isRunning ? "启动成功" : "未启动")\n请保持运行约 15 秒观察帧率。"
        } catch {
            if session.isRunning { session.stopRunning() }
            report += "\n\n启动失败：\(error.localizedDescription)"
        }
    }

    func testARCoexistence() {
        guard isRunning else {
            arState = "请先启动双摄采集"
            return
        }
        if isTestingAR {
            arSession?.pause()
            arSession = nil
            isTestingAR = false
            arState = "ARSession 已停止"
            return
        }
        guard ARWorldTrackingConfiguration.isSupported else {
            arState = "本设备不支持 ARWorldTracking"
            return
        }
        let ar = ARSession()
        ar.delegate = self
        let config = ARWorldTrackingConfiguration()
        config.worldAlignment = .gravity
        arSession = ar
        ar.run(config)
        isTestingAR = true
        arState = "ARSession 已调用 run()，观察双摄帧率是否掉帧/停止以及 AR tracking 状态。"
    }

    func stop() {
        if isRunning { sessionQueue.async { self.session.stopRunning() } }
        isRunning = false
        if isTestingAR { arSession?.pause() }
        arSession = nil
        isTestingAR = false
        arState = "ARKit 尚未启动"
    }

    private func accept(_ output: AVCaptureOutput, sampleBuffer: CMSampleBuffer) {
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard timestamp.isFinite else { return }
        DispatchQueue.main.async {
            if output === self.wideOutput {
                self.wideFrames += 1
                self.wideTimes.append(timestamp)
                if self.wideTimes.count > 60 { self.wideTimes.removeFirst(self.wideTimes.count - 60) }
                self.wideFPS = self.fps(self.wideTimes)
            } else if output === self.ultraOutput {
                self.ultraFrames += 1
                self.ultraTimes.append(timestamp)
                if self.ultraTimes.count > 60 { self.ultraTimes.removeFirst(self.ultraTimes.count - 60) }
                self.ultraFPS = self.fps(self.ultraTimes)
            }
        }
    }

    private func fps(_ times: [Double]) -> Double {
        guard times.count >= 2, let first = times.first, let last = times.last else { return 0 }
        let duration = last - first
        return duration > 0 ? Double(times.count - 1) / duration : 0
    }

}

extension MultiCamStereoProbe: AVCaptureVideoDataOutputSampleBufferDelegate {
    nonisolated func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        Task { @MainActor in accept(output, sampleBuffer: sampleBuffer) }
    }
}

extension MultiCamStereoProbe: @preconcurrency ARSessionDelegate {
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let state: String
        switch frame.camera.trackingState {
        case .normal: state = "AR tracking: 正常"
        case .notAvailable: state = "AR tracking: 不可用"
        case .limited(let reason): state = "AR tracking: 受限 (\(reason))"
        }
        arState = state
    }
    func session(_ session: ARSession, didFailWithError error: Error) {
        arState = "ARSession 错误：\(error.localizedDescription)"
    }
}

struct MultiCamStereoProbeView: View {
    @StateObject private var probe = MultiCamStereoProbe()
    @State private var elapsed = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("双摄立体深度可行性测试")
                    .font(.title2.bold())
                Text("仅研究测试：不会修改扫描数据，也不会启动正式扫描。先测试双摄独立采集，再尝试与 ARKit 同时运行。")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("检查硬件能力") { probe.inspect() }
                    .buttonStyle(.bordered)
                Text(probe.report)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                HStack {
                    metric("广角", fps: probe.wideFPS, count: probe.wideFrames)
                    metric("超广角", fps: probe.ultraFPS, count: probe.ultraFrames)
                }
                Button(probe.isRunning ? "停止双摄采集" : "开始双摄采集") {
                    if probe.isRunning { probe.stop() } else { probe.start() }
                }
                .buttonStyle(.borderedProminent)
                .disabled(probe.isTestingAR)
                Button(probe.isTestingAR ? "停止 ARKit 共存测试" : "测试 ARKit 同时运行") {
                    probe.testARCoexistence()
                }
                .buttonStyle(.bordered)
                .disabled(!probe.isRunning)
                Text(probe.arState)
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                Text("建议测试顺序：能力检查 → 双摄单独运行 15–30 秒 → 启动 ARKit 共存 → 观察两路 FPS 与 tracking 状态 → 停止。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle("Stereo Probe")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { probe.inspect() }
        .onDisappear { probe.stop() }
    }

    private func metric(_ name: String, fps: Double, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.headline)
            Text(String(format: "%.1f FPS", fps)).font(.title.bold().monospacedDigit())
            Text("帧数：\(count)").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }
}
