// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright 2026 Kuo Feng-Yuan (KuoFengYuan). See LICENSE and NOTICE.
import SwiftUI
import ARKit

/// Home: what the app does, one prominent capture action, and the scan history one tap away.
struct ContentView: View {
    @AppStorage(AppLanguage.preferenceKey) private var language = AppLanguage.simplifiedChinese.rawValue
    @State private var showCapture = false
    @ObservedObject private var trainingCenter = TrainingCenter.shared
    @State private var showGuide = false
    @State private var showHistory = false
    /// Bumped when capture closes so the history shows the scan that was just saved.
    @State private var libraryRevision = 0
    @State private var scanCount: Int?
    /// Scan chosen for training at the end of a capture; opens once the capture has closed.
    @State private var pendingTraining: URL?
    @State private var trainingScan: URL?

    private var hasLiDAR: Bool {
        ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
    }
    private var canScan: Bool { ARWorldTrackingConfiguration.isSupported }

    var body: some View {
        NavigationStack {
            home
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { languageMenu }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { showGuide = true } label: {
                            Label(L10n.text("第一次掃描？查看操作指南"), systemImage: "questionmark.circle")
                        }
                        .labelStyle(.iconOnly)
                    }
                }
                .navigationDestination(isPresented: $showHistory) {
                    ScanHistoryView(revision: libraryRevision)
                }
                .navigationDestination(item: $trainingScan) { scan in
                    GaussianTrainingView(scan: scan) { libraryRevision += 1 }
                }
        }
        .fullScreenCover(isPresented: $showCapture, onDismiss: {
            libraryRevision += 1
            if let scan = pendingTraining { pendingTraining = nil; trainingScan = scan }
        }) { CaptureView(onTrain: { pendingTraining = $0 }) }
        .sheet(isPresented: $showGuide) { ScanGuideSheet(hasLiDAR: hasLiDAR) }
        .task(id: libraryRevision) { await countScans() }
        // Deletions inside the history change the count shown on the card.
        .onChange(of: showHistory) { _, shown in if !shown { Task { await countScans() } } }
        #if DEBUG
        .onAppear {
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains(where: { $0.hasPrefix("--preview-scan-detail") || $0 == "--preview-history" }) {
                showHistory = true
            }
            // `--preview-training[-start] [scan folder name]`: open (and start) 3DGS training of a scan.
            if let index = arguments.firstIndex(where: { $0.hasPrefix("--preview-training") }) {
                let name = arguments.indices.contains(index + 1) && !arguments[index + 1].hasPrefix("-") ? arguments[index + 1] : nil
                Task {
                    let entries = (try? await ScanLibrary.shared.entries()) ?? []
                    trainingScan = (name.flatMap { n in entries.first { $0.id == n } } ?? entries.first)?.directory
                }
            }
        }
        #endif
    }

    private var home: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: DS.Space.l) {
                dashboardHeader
                heroCard
                dashboardMetrics
                historyCard

                if scanCount == 0 {
                    VStack(alignment: .leading, spacing: DS.Space.m) {
                        sectionHeading(L10n.text("從這裡開始"), detail: L10n.text("三個步驟完成一次空間掃描"))
                        ScanGuideSteps()
                    }
                    .padding(DS.Space.l)
                    .dsCard(radius: DS.Radius.xl, padding: 0)
                }

                captureAdvice
            }
            .padding(.horizontal, DS.Space.m)
            .padding(.top, DS.Space.m)
            .padding(.bottom, DS.Space.xl)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .dsCanvas()
        .safeAreaInset(edge: .bottom, spacing: 0) { startBar }
    }

    private var dashboardHeader: some View {
        HStack(alignment: .center, spacing: DS.Space.s) {
            ZStack {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(LinearGradient(colors: [DS.Palette.accent, DS.Palette.accentAlt],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 46, height: 46)
                Image(systemName: "cube.transparent")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(DS.Palette.onAccent)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("SPATIAL STUDIO")
                    .font(.caption2.weight(.black))
                    .tracking(1.8)
                    .foregroundStyle(DS.Palette.accent)
                Text(L10n.text("空間工作台"))
                    .font(.title3.weight(.bold))
                    .foregroundStyle(DS.Palette.textPrimary)
            }
            Spacer()
            HStack(spacing: 6) {
                Circle().fill(canScan ? DS.Palette.success : DS.Palette.danger)
                    .frame(width: 7, height: 7)
                Text(canScan ? L10n.text("AR 就緒") : L10n.text("不支援 AR"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(DS.Palette.surfaceRaised, in: Capsule())
            .overlay(Capsule().strokeBorder(DS.Palette.stroke, lineWidth: 0.7))
        }
    }

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: DS.Space.m) {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: DS.Space.s) {
                    Text(L10n.text("SPATIAL CAPTURE"))
                        .font(.caption.weight(.bold))
                        .tracking(1.7)
                        .foregroundStyle(DS.Palette.accent)
                    VStack(alignment: .leading, spacing: -3) {
                        Text(L10n.text("把真實空間，"))
                        Text(L10n.text("變成 3D 世界。"))
                    }
                    .font(.system(size: 31, weight: .bold, design: .rounded))
                    .tracking(-0.8)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    Text(L10n.text("擷取影像、重建點雲，再將場景送入裝置端 3DGS 訓練。"))
                        .font(.subheadline)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                ZStack {
                    Circle().fill(DS.Palette.accent.opacity(0.10)).frame(width: 116, height: 116)
                    Circle().stroke(DS.Palette.accent.opacity(0.18), lineWidth: 1).frame(width: 92, height: 92)
                    Circle().stroke(DS.Palette.accentAlt.opacity(0.24), lineWidth: 1).frame(width: 70, height: 70)
                    Image(systemName: "cube.transparent")
                        .font(.system(size: 48, weight: .ultraLight))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(DS.Palette.accent, DS.Palette.accentAlt)
                        .shadow(color: DS.Palette.accent.opacity(0.28), radius: 18)
                }
                .frame(width: 116, height: 116)
                .accessibilityHidden(true)
            }

            HStack(spacing: 8) {
                capabilityChip(hasLiDAR ? "LiDAR" : L10n.text("相機模式"),
                               symbol: hasLiDAR ? "sensor.tag.radiowaves.forward" : "camera",
                               tint: hasLiDAR ? DS.Palette.success : DS.Palette.warning)
                capabilityChip(L10n.text("裝置端處理"), symbol: "cpu", tint: DS.Palette.accentAlt)
                capabilityChip(L10n.text("3DGS"), symbol: "sparkles", tint: DS.Palette.accent)
            }
        }
        .padding(DS.Space.l)
        .background {
            RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
                .fill(
                    LinearGradient(colors: [
                        Color(red: 0.10, green: 0.18, blue: 0.26),
                        Color(red: 0.07, green: 0.10, blue: 0.17),
                        Color(red: 0.08, green: 0.09, blue: 0.16)
                    ], startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .overlay(alignment: .topTrailing) {
                    Circle().fill(DS.Palette.accent.opacity(0.11))
                        .frame(width: 190, height: 190).blur(radius: 42)
                        .offset(x: 68, y: -80)
                }
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
        }
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
                .strokeBorder(LinearGradient(colors: [DS.Palette.accent.opacity(0.34), DS.Palette.stroke],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)
        }
        .shadow(color: DS.Palette.accent.opacity(0.08), radius: 24, y: 10)
    }

    private func capabilityChip(_ title: String, symbol: String, tint: Color) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(tint.opacity(0.10), in: Capsule())
            .overlay(Capsule().strokeBorder(tint.opacity(0.18), lineWidth: 0.6))
            .minimumScaleFactor(0.8)
    }

    private var dashboardMetrics: some View {
        HStack(spacing: DS.Space.s) {
            dashboardMetric(value: scanCount.map { String($0) } ?? "—",
                            title: L10n.text("已保存"),
                            subtitle: L10n.text("次掃描"),
                            symbol: "square.stack.3d.up",
                            tint: DS.Palette.accent)
            dashboardMetric(value: hasLiDAR ? "LiDAR" : L10n.text("相機"),
                            title: L10n.text("深度"),
                            subtitle: hasLiDAR ? L10n.text("可用") : L10n.text("標準模式"),
                            symbol: "viewfinder",
                            tint: hasLiDAR ? DS.Palette.success : DS.Palette.warning)
            dashboardMetric(value: trainingCenter.isBusy
                            ? "\(TrainingPresentation.percent(trainingCenter.snapshot))%"
                            : L10n.text("就緒"),
                            title: L10n.text("3DGS"),
                            subtitle: trainingCenter.isBusy ? L10n.text("訓練中") : L10n.text("裝置端"),
                            symbol: "sparkles",
                            tint: trainingCenter.isBusy ? DS.Palette.accentAlt : DS.Palette.textSecondary)
        }
    }

    private func dashboardMetric(value: String, title: String, subtitle: String,
                                 symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 34, height: 34)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            Text(value)
                .font(.system(size: 17, weight: .bold, design: .rounded).monospacedDigit())
                .foregroundStyle(DS.Palette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(DS.Palette.textSecondary)
                Text(subtitle).font(.caption2).foregroundStyle(DS.Palette.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DS.Space.s)
        .background(DS.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
            .strokeBorder(DS.Palette.stroke, lineWidth: 0.7))
    }

    private func sectionHeading(_ title: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.headline.weight(.bold)).foregroundStyle(DS.Palette.textPrimary)
            if let detail {
                Text(detail).font(.caption).foregroundStyle(DS.Palette.textSecondary)
            }
        }
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                sectionHeading(L10n.text("掃描資料庫"), detail: L10n.text("管理已保存的空間與模型"))
                Spacer()
                if let scanCount {
                    Text(L10n.text("\(scanCount) 項"))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(DS.Palette.textSecondary)
                }
            }

            Button { showHistory = true } label: {
                HStack(spacing: DS.Space.m) {
                    ZStack {
                        RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                            .fill(DS.Palette.accent.opacity(0.12))
                            .frame(width: 54, height: 54)
                        Image(systemName: "square.grid.2x2")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(DS.Palette.accent)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.text("打開掃描紀錄"))
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(DS.Palette.textPrimary)
                        Text(L10n.text("預覽點雲、回放拍攝路線、管理檔案"))
                            .font(.caption)
                            .foregroundStyle(DS.Palette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if trainingCenter.isBusy {
                            Label(trainingCenter.snapshot.phase == .paused
                                  ? L10n.text("3DGS 訓練已暫停・\(TrainingPresentation.percent(trainingCenter.snapshot))%")
                                  : L10n.text("3DGS 訓練中・\(TrainingPresentation.percent(trainingCenter.snapshot))%"),
                                  systemImage: "sparkles")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .foregroundStyle(trainingCenter.snapshot.phase == .paused ? DS.Palette.warning : DS.Palette.accent)
                                .padding(.top, 3)
                                .accessibilityIdentifier("homeTrainingStatus")
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(DS.Palette.accent)
                        .frame(width: 38, height: 38)
                        .background(DS.Palette.surfaceHigh, in: Circle())
                }
                .padding(DS.Space.m)
                .background(DS.Palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.l, style: .continuous)
                    .strokeBorder(DS.Palette.strokeStrong, lineWidth: 0.8))
            }
            .buttonStyle(DSCardButtonStyle())
            .accessibilityIdentifier("scanHistory")
        }
    }

    private var captureAdvice: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            sectionHeading(L10n.text("獲得更好的重建結果"),
                           detail: L10n.text("掃描時，讓每個表面都被多個角度看見"))
            HStack(alignment: .top, spacing: DS.Space.s) {
                Image(systemName: "figure.walk.motion")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(DS.Palette.success)
                    .frame(width: 40, height: 40)
                    .background(DS.Palette.success.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.text("慢慢移動，不要只在原地旋轉"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text(L10n.text("保持表面清晰，靠近細節豐富的區域，並適度重訪起點。"))
                        .font(.caption)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if !hasLiDAR {
                Label(L10n.text("此裝置使用相機模式，可擷取影像與稀疏點雲；完整幾何建議使用 LiDAR 裝置。"),
                      systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DS.Space.m)
        .dsCard(radius: DS.Radius.l, padding: 0)
    }

    private var startBar: some View {
        VStack(spacing: 7) {
            Button { showCapture = true } label: {
                HStack(spacing: DS.Space.s) {
                    Image(systemName: "viewfinder").font(.system(size: 18, weight: .bold))
                    Text(L10n.text("開始空間掃描")).font(.headline.weight(.bold))
                    Spacer()
                    Image(systemName: "arrow.right").font(.subheadline.weight(.bold))
                }
                .padding(.horizontal, DS.Space.l)
            }
            .buttonStyle(DSPrimaryButtonStyle())
            .disabled(!canScan)
            .accessibilityIdentifier("startScan")
            Text(canScan ? L10n.text("相機擷取、點雲重建與資料優化都在裝置上進行")
                         : L10n.text("此裝置不支援 AR 掃描"))
                .font(.caption2)
                .foregroundStyle(DS.Palette.textTertiary)
        }
        .frame(maxWidth: 680)
        .padding(.horizontal, DS.Space.m)
        .padding(.top, DS.Space.s)
        .padding(.bottom, DS.Space.s)
        .frame(maxWidth: .infinity)
        .background {
            LinearGradient(colors: [DS.Palette.canvas.opacity(0.02), DS.Palette.canvas.opacity(0.97)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
    }

    private func countScans() async {
        scanCount = (try? await ScanLibrary.shared.entries().count) ?? scanCount
    }

    /// The app language stays selectable directly from the home screen.
    private var languageMenu: some View {
        Menu {
            Picker(L10n.text("語言"), selection: $language) {
                ForEach(AppLanguage.allCases, id: \.rawValue) { option in
                    Text(option.nativeName).tag(option.rawValue)
                }
            }
        } label: {
            Image(systemName: "globe")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(DS.Palette.textPrimary)
                .frame(width: 38, height: 38)
                .background(DS.Palette.surfaceRaised, in: Circle())
                .overlay(Circle().strokeBorder(DS.Palette.strokeStrong, lineWidth: 0.7))
        }
        .accessibilityLabel(L10n.text("語言"))
        .accessibilityValue(AppLanguage.resolve(language).nativeName)
        .accessibilityIdentifier("appLanguage")
    }}

/// How to scan: three steps and the tips that used to crowd the home screen.
struct ScanGuideSheet: View {
    let hasLiDAR: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.xl) {
                    ScanGuideSteps()
                    VStack(alignment: .leading, spacing: DS.Space.s) {
                        Label(L10n.text("多走動、少原地旋轉，讓同一個表面被不同角度看見。"), systemImage: "figure.walk")
                        if !hasLiDAR {
                            Label(L10n.text("此裝置可擷取影像與稀疏點雲；完整幾何與平面圖建議使用 LiDAR 裝置。"),
                                  systemImage: "info.circle")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(DS.Space.l)
                .frame(maxWidth: DS.Size.panelMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .dsCanvas()
            .navigationTitle(L10n.text("第一次掃描？查看操作指南"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L10n.text("完成")) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(DS.Palette.canvas)
        .presentationCornerRadius(DS.Radius.xl)
    }
}

/// Scan → review → export, shared by the empty library and the guide sheet.
struct ScanGuideSteps: View {
    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.l) {
            step("01", L10n.text("緩慢掃描"), L10n.text("沿著空間移動，手機會自動擷取影像。"), "viewfinder")
            step("02", L10n.text("檢查與補掃"), L10n.text("旋轉點雲檢查缺漏，隨時回到原處補拍。"), "cube.transparent")
            step("03", L10n.text("匯出與分享"), L10n.text("匯出影像、相機姿態與點雲，供外部 3DGS 訓練使用。"), "square.and.arrow.up")
        }
    }

    private func step(_ number: String, _ title: String, _ detail: String, _ symbol: String) -> some View {
        HStack(alignment: .top, spacing: DS.Space.m) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(DS.Palette.accent)
                .frame(width: 44, height: 44)
                .background(DS.Palette.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(number)  \(title)").font(.headline).foregroundStyle(DS.Palette.textPrimary)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview { ContentView().preferredColorScheme(.dark) }
