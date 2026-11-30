// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright 2026 Kuo Feng-Yuan (KuoFengYuan). See LICENSE and NOTICE.
import SwiftUI

/// 拍攝關鍵影格與對應的修正後相機位置同步顯示；並非原始連續錄影。
struct ScanRoutePlaybackView: View {
    let preview: ScanPreview
    @Binding var currentIndex: Int
    @Binding var playbackFPS: Double
    var allowsFullscreen = true
    @Environment(\.scenePhase) private var scenePhase
    @State private var playing = false
    @State private var expanded = false
    @State private var resetCameraToken = 0
    @State private var following = true
    @State private var displayedFrame: ScanPlaybackFrame?
    @State private var settledImageURL: URL?

    private var frames: [ScanPlaybackFrame] {
        preview.playbackFrames.isEmpty
            ? preview.images.map { ScanPlaybackFrame(image: $0, pose: nil, timestamp: nil) }
            : preview.playbackFrames
    }
    private var index: Int { min(max(0, currentIndex), max(0, frames.count - 1)) }
    private var frame: ScanPlaybackFrame? { frames.isEmpty ? nil : frames[index] }

    var body: some View {
        VStack(spacing: DS.Space.s) {
            HStack(spacing: DS.Space.s) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(DS.Palette.accent)
                    .frame(width: 42, height: 42)
                    .background(DS.Palette.accent.opacity(0.12),
                                in: RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("SPATIAL STUDIO")
                        .font(.caption2.weight(.black))
                        .tracking(1.35)
                        .foregroundStyle(DS.Palette.accent)
                    Text(L10n.text("拍攝路線回放"))
                        .font(.headline.weight(.bold))
                        .foregroundStyle(DS.Palette.textPrimary)
                }
                Spacer()
                Text("\(frames.isEmpty ? 0 : index + 1) / \(frames.count)")
                    .font(.subheadline.monospacedDigit().weight(.bold))
                    .foregroundStyle(DS.Palette.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(DS.Palette.surfaceRaised, in: Capsule())
            }
            GeometryReader { geometry in
                Group {
                    if geometry.size.width > geometry.size.height || geometry.size.width >= 700 {
                        HStack(spacing: 4) { photoPane; cloudPane }
                    } else {
                        VStack(spacing: 4) { photoPane; cloudPane }
                    }
                }
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.xl, style: .continuous)
                    .strokeBorder(DS.Palette.strokeStrong, lineWidth: 0.8))
            }
            controls
        }
        .padding(.horizontal, DS.Space.m)
        .padding(.top, DS.Space.s)
        .background(DS.Palette.canvas.ignoresSafeArea())
        .task(id: playing ? playbackFPS : 0) {
            guard playing, frames.count > 1 else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(ScanPlaybackTiming.interval(fps: playbackFPS))) }
                catch { return }
                guard !Task.isCancelled, playing else { return }
                // 解碼較慢時等當張呈現再前進，避免高速播放不停取消載入而閃爍／凍結。
                guard settledImageURL == frame?.image else { continue }
                if currentIndex + 1 < frames.count { currentIndex += 1 }
                if currentIndex >= frames.count - 1 { playing = false; return }
            }
        }
        .onDisappear { playing = false }
        .onChange(of: scenePhase) { _, phase in if phase != .active { playing = false } }
        .fullScreenCover(isPresented: $expanded) {
            NavigationStack {
                ScanRoutePlaybackView(preview: preview, currentIndex: $currentIndex, playbackFPS: $playbackFPS, allowsFullscreen: false)
                    .navigationTitle(L10n.text("拍攝路線回放"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) { Button(L10n.text("完成")) { expanded = false } }
                    }
            }
        }
    }

    private var photoPane: some View {
        ScanPhoto(url: frame?.image,
                  maxDimension: playing && playbackFPS >= 10 ? 960 : (allowsFullscreen ? 1600 : 2400),
                  fit: true, orientation: frame?.imageOrientation) { url, succeeded in
            settledImageURL = url
            displayedFrame = succeeded ? frames.first(where: { $0.image == url }) : nil
        }
            .background(.black)
            .overlay(alignment: .topLeading) { badge(L10n.text("拍攝影像"), icon: "photo") }
            .overlay(alignment: .bottomLeading) {
                if let time = relativeTime {
                    Text(time).font(.caption.monospacedDigit()).padding(.horizontal, 10).padding(.vertical, 7)
                        .hudGlass(Capsule()).foregroundStyle(.white).padding(10)
                }
            }
    }

    private var cloudPane: some View {
        ZStack {
            Color(uiColor: ReviewPointCloudView.canvas)
            if preview.points.isEmpty && preview.trajectory.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "point.3.connected.trianglepath.dotted").font(.title)
                    Text(L10n.text("沒有點雲或路線資料")).font(.subheadline)
                    Text(L10n.text("仍可播放拍攝影像")).font(.caption)
                }.foregroundStyle(.white.opacity(0.7))
            } else {
                ReviewPointCloudView(points: preview.points, trajectory: preview.trajectory,
                                     highlightedPose: displayedFrame?.pose, resetCameraToken: resetCameraToken,
                                     followsHighlightedPose: following, isPlaying: playing,
                                     followTransitionDuration: ScanPlaybackTiming.transitionDuration(fps: playbackFPS))
                    .accessibilityLabel(L10n.text("拍攝路線點雲；第一人稱同步影像位置，總覽顯示橘色相機標記"))
            }
        }
        .overlay(alignment: .topLeading) { badge(preview.points.isEmpty ? L10n.text("拍攝路線") : L10n.text("點雲與路線"), icon: "view.3d") }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 8) {
                Button { following.toggle() } label: {
                    Image(systemName: following ? "location.fill" : "location")
                }
                .buttonStyle(DSIconButtonStyle(isSelected: following, tint: DS.Palette.warning))
                .accessibilityLabel(following ? L10n.text("離開第一人稱") : L10n.text("第一人稱視角"))
                .accessibilityValue(following ? L10n.text("已開啟") : L10n.text("已關閉"))
                Button { playing = false; following = false; resetCameraToken += 1 } label: {
                    Image(systemName: "scope")
                }
                .buttonStyle(DSIconButtonStyle())
                .accessibilityLabel(L10n.text("查看完整路線"))
                if allowsFullscreen {
                    Button { playing = false; expanded = true } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                    }
                    .buttonStyle(DSIconButtonStyle())
                    .accessibilityLabel(L10n.text("全螢幕預覽"))
                }
            }
            .padding(8)
        }
        .overlay(alignment: .bottomLeading) {
            Text(displayedFrame?.pose == nil ? L10n.text("此影像沒有對應位置") : (following ? L10n.text("第一人稱 · 同步拍攝位置與方向") : L10n.text("橘色：目前視角 · 綠色：拍攝路線")))
                .font(.caption2).foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.vertical, 7).hudGlass(Capsule()).padding(8)
                .allowsHitTesting(false)
        }
    }

    private func badge(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon).font(.caption.weight(.semibold))
            .padding(.horizontal, 11).padding(.vertical, 8)
            .background(DS.Palette.surfaceHigh.opacity(0.94), in: Capsule())
            .overlay(Capsule().strokeBorder(DS.Palette.strokeStrong, lineWidth: 0.7))
            .foregroundStyle(DS.Palette.textPrimary)
            .padding(8).allowsHitTesting(false)
    }

    private var controls: some View {
        VStack(spacing: DS.Space.s) {
            HStack(spacing: DS.Space.xs) {
                Text(L10n.text("拍攝影像進度"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DS.Palette.textSecondary)
                Spacer()
                Text(L10n.text("第 \(frames.isEmpty ? 0 : index + 1) 張，共 \(frames.count) 張"))
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(DS.Palette.textPrimary)
            }
            Slider(value: Binding(get: { Double(index) }, set: { playing = false; following = true; currentIndex = Int($0) }),
                   in: 0...Double(max(1, frames.count - 1)), step: 1,
                   onEditingChanged: { _ in playing = false })
                .tint(DS.Palette.accent)
                .disabled(frames.count < 2)
                .accessibilityLabel(L10n.text("拍攝影像進度"))
                .accessibilityValue(L10n.text("第 \(frames.isEmpty ? 0 : index + 1) 張，共 \(frames.count) 張"))
            HStack(spacing: DS.Space.s) {
                Button { playing = false; following = true; currentIndex = max(0, index - 1) } label: {
                    Image(systemName: "backward.end.fill").frame(width: 44, height: 44)
                }
                .buttonStyle(DSIconButtonStyle())
                .disabled(index == 0)
                .accessibilityLabel(L10n.text("上一張"))

                Button {
                    if !playing { following = true }
                    if index == frames.count - 1 { currentIndex = 0 }
                    playing.toggle()
                } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .font(.title2.weight(.bold))
                        .foregroundStyle(DS.Palette.onAccent)
                        .frame(width: 54, height: 54)
                        .background(DS.Palette.accent, in: Circle())
                        .shadow(color: DS.Palette.accent.opacity(0.22), radius: 10, y: 4)
                }
                .disabled(frames.count < 2)
                .accessibilityLabel(playing ? L10n.text("暫停回放") : (index == frames.count - 1 ? L10n.text("重新播放") : L10n.text("播放拍攝路線")))

                Button { playing = false; following = true; currentIndex = min(frames.count - 1, index + 1) } label: {
                    Image(systemName: "forward.end.fill").frame(width: 44, height: 44)
                }
                .buttonStyle(DSIconButtonStyle())
                .disabled(index + 1 >= frames.count)
                .accessibilityLabel(L10n.text("下一張"))

                Spacer(minLength: 0)
                Menu {
                    Picker(L10n.text("每秒影格數"), selection: $playbackFPS) {
                        ForEach(ScanPlaybackTiming.supportedFPS, id: \.self) { fps in
                            Text("\(fps.formatted()) fps").tag(fps)
                        }
                    }
                } label: {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("\(playbackFPS.formatted()) fps")
                            .font(.subheadline.weight(.bold).monospacedDigit())
                        Text(L10n.text("回放速度"))
                            .font(.caption2)
                            .foregroundStyle(DS.Palette.textTertiary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(DS.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
                }
                .accessibilityLabel(L10n.text("回放速度"))
                .accessibilityValue(L10n.text("每秒 \(playbackFPS.formatted()) 張"))
            }
            .buttonStyle(.plain)
        }
        .padding(DS.Space.m)
        .dsFloatingPanel(radius: DS.Radius.xl)
    }

    private var relativeTime: String? {
        guard let start = frames.compactMap(\.timestamp).first, let timestamp = displayedFrame?.timestamp,
              timestamp >= start, timestamp - start < 86_400 else { return nil }
        let seconds = Int(timestamp - start)
        return String(format: L10n.text("拍攝時間 +%02d:%02d"), seconds / 60, seconds % 60)
    }
}
