enum CapturePreviewRatio: String, CaseIterable {
    case portrait34 = "3:4"
    case landscape43 = "4:3"
    var value: CGFloat { self == .portrait34 ? 3.0 / 4.0 : 4.0 / 3.0 }
}

// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright 2026 Kuo Feng-Yuan (KuoFengYuan). See LICENSE and NOTICE.
//
//  CaptureView.swift
//  fable — AR scan screen (ARSCNView + HUD overlay)

import SwiftUI
import SceneKit
import ARKit

struct CaptureView: View {
    /// Receives the saved scan when the user chooses to train it right after capture.
    var onTrain: ((URL) -> Void)? = nil
    @StateObject private var controller = CaptureController()
    @Environment(\.scenePhase) private var scenePhase
    @State private var reviewCameraReset = 0
    @State private var previewRatio: CapturePreviewRatio = .portrait34

    var body: some View {
        GeometryReader { geometry in
            let previewSize = framedSize(in: geometry.size, aspectRatio: previewRatio.value)

            ZStack {
                DS.Palette.canvas.ignoresSafeArea()

                if showReview {
                    ReviewPointCloudView(points: controller.reviewPoints,
                                         trajectory: controller.reviewTrajectory,
                                         resetCameraToken: reviewCameraReset)
                        .ignoresSafeArea()
                        .id(controller.reviewPoints.count)
                } else {
                    ARViewContainer(controller: controller,
                                  isActive: controller.phase == .idle || controller.phase == .scanning)
                        .frame(width: previewSize.width, height: previewSize.height)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
                                .strokeBorder(DS.Palette.strokeStrong, lineWidth: 0.9)
                                .allowsHitTesting(false)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: previewRatio)
                }

                if controller.phase == .processing {
                    FusionProcessingView(progress: controller.exportProgress,
                                         stage: controller.processingStage,
                                         detail: controller.statusText,
                                         frameCount: controller.keyframeCount,
                                         startedAt: controller.processingStartedAt)
                } else {
                    HUDOverlay(controller: controller,
                               selectedPreviewRatio: $previewRatio,
                               onResetView: showReview ? { reviewCameraReset += 1 } : nil,
                               onTrain: onTrain)
                }
            }
            .statusBarHidden()
        }
        // 平面图用独立页面而非叠层，避免 HUD 与平面图互相遮挡。
        .fullScreenCover(isPresented: $controller.showFloorPlan) {
            if let fp = controller.floorPlanData {
                FloorPlanView(data: fp,
                              onClose: { controller.showFloorPlan = false },
                              onRename: { i, name in controller.renameRoom(at: i, to: name) },
                              showFurniture: $controller.showPlanFurniture)
            }
        }
        // Capture needs the camera, AR tracking and GPU: 3DGS training waits meanwhile.
        .onAppear { TrainingCenter.shared.setCapturing(true) }
        .onDisappear { TrainingCenter.shared.setCapturing(false) }
        .onChange(of: scenePhase) { _, phase in
            // 系统权限提示的 inactive 不等于离开 App。
            if phase == .background { controller.sceneActivityChanged(isActive: false) }
            if phase == .active { controller.sceneActivityChanged(isActive: true) }
        }
    }

    private func framedSize(in size: CGSize, aspectRatio: CGFloat) -> CGSize {
        guard size.width > 0, size.height > 0 else { return .zero }
        let width = min(size.width, size.height * aspectRatio)
        let height = width / aspectRatio
        return CGSize(width: width, height: height)
    }

    private var showReview: Bool {
        switch controller.phase {
        case .review, .exporting, .done: return !controller.reviewPoints.isEmpty
        default: return false
        }
    }
}

private struct ARViewContainer: UIViewRepresentable {
    let controller: CaptureController
    let isActive: Bool

    func makeUIView(context: Context) -> ARSCNView {
        let view = ARSCNView(frame: .zero)
        view.autoenablesDefaultLighting = true
        view.automaticallyUpdatesLighting = true
        controller.attach(arView: view)
        return view
    }

    func updateUIView(_ uiView: ARSCNView, context: Context) {
        // Keep the session available for resume, but pause rendering while covered.
        uiView.isHidden = !isActive
        uiView.isPlaying = isActive
        uiView.rendersContinuously = isActive
    }

    static func dismantleUIView(_ uiView: ARSCNView, coordinator: Coordinator) {
        // Only tear down the session when the AR view is truly removed.
        coordinator.controller.teardown()
    }

    func makeCoordinator() -> Coordinator { Coordinator(controller: controller) }

    final class Coordinator: NSObject {
        let controller: CaptureController
        init(controller: CaptureController) { self.controller = controller }
    }
}
