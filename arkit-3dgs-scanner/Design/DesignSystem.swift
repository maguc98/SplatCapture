// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright 2026 Kuo Feng-Yuan (KuoFengYuan). See LICENSE and NOTICE.
//
// Spatial Studio design system.
// Visual components only: no data, navigation, capture or training behavior lives here.

import SwiftUI

nonisolated enum DS {
    enum Space {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let s: CGFloat = 12
        static let m: CGFloat = 16
        static let l: CGFloat = 22
        static let xl: CGFloat = 28
        static let xxl: CGFloat = 36
    }

    enum Radius {
        static let s: CGFloat = 12
        static let m: CGFloat = 18
        static let l: CGFloat = 24
        static let xl: CGFloat = 30
    }

    enum Size {
        static let control: CGFloat = 48
        static let primaryHeight: CGFloat = 56
        static let shutter: CGFloat = 86
        static let panelMaxWidth: CGFloat = 600
    }

    enum Palette {
        // Obsidian canvas with restrained spatial-cyan and periwinkle accents.
        static let canvas = Color(red: 0.025, green: 0.039, blue: 0.063)
        static let surface = Color(red: 0.055, green: 0.078, blue: 0.118)
        static let surfaceRaised = Color(red: 0.082, green: 0.114, blue: 0.165)
        static let surfaceHigh = Color(red: 0.105, green: 0.145, blue: 0.204)
        static let disabledFill = Color(red: 0.13, green: 0.17, blue: 0.22)
        static let stroke = Color.white.opacity(0.105)
        static let strokeStrong = Color.white.opacity(0.17)
        static let textPrimary = Color(red: 0.94, green: 0.97, blue: 1.0)
        static let textSecondary = Color(red: 0.66, green: 0.72, blue: 0.81)
        static let textTertiary = Color(red: 0.43, green: 0.50, blue: 0.61)
        static let accent = Color(red: 0.32, green: 0.88, blue: 0.94)
        static let onAccent = Color(red: 0.018, green: 0.09, blue: 0.13)
        static let accentAlt = Color(red: 0.60, green: 0.57, blue: 1.0)
        static let record = Color(red: 1.0, green: 0.29, blue: 0.31)
        static let success = Color(red: 0.34, green: 0.88, blue: 0.67)
        static let warning = Color(red: 1.0, green: 0.72, blue: 0.31)
        static let danger = Color(red: 1.0, green: 0.39, blue: 0.42)
        static let info = Color(red: 0.43, green: 0.68, blue: 1.0)
    }

    enum Tone {
        case neutral, accent, success, warning, danger, info
        var color: Color {
            switch self {
            case .neutral: return Palette.textSecondary
            case .accent: return Palette.accent
            case .success: return Palette.success
            case .warning: return Palette.warning
            case .danger: return Palette.danger
            case .info: return Palette.info
            }
        }
    }

    static let springy = Animation.spring(response: 0.34, dampingFraction: 0.84)
}

// MARK: - App surfaces

extension View {
    /// Elevated surface used for information groups and settings sections.
    func dsCard(radius: CGFloat = DS.Radius.l, padding: CGFloat = DS.Space.m) -> some View {
        self
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(LinearGradient(
                        colors: [DS.Palette.surfaceRaised, DS.Palette.surface],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ))
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [DS.Palette.strokeStrong, DS.Palette.stroke],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 0.8
                    )
            }
            .shadow(color: .black.opacity(0.17), radius: 16, y: 7)
    }

    /// Floating control surface for immersive viewers and bottom action docks.
    func dsFloatingPanel(radius: CGFloat = DS.Radius.xl) -> some View {
        self
            .background {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .environment(\.colorScheme, .dark)
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(DS.Palette.surface.opacity(0.76))
                    }
            }
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(DS.Palette.strokeStrong, lineWidth: 0.8)
            }
            .shadow(color: .black.opacity(0.32), radius: 22, y: 10)
    }

    /// App-wide layered canvas.
    func dsCanvas() -> some View {
        background {
            ZStack {
                DS.Palette.canvas
                LinearGradient(
                    colors: [DS.Palette.accent.opacity(0.075), .clear, DS.Palette.accentAlt.opacity(0.045)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                RadialGradient(colors: [DS.Palette.accent.opacity(0.07), .clear],
                               center: .topTrailing, startRadius: 8, endRadius: 420)
            }
            .ignoresSafeArea()
        }
    }

    func dsSectionEyebrow() -> some View {
        font(.caption.weight(.bold))
            .tracking(1.4)
            .textCase(.uppercase)
            .foregroundStyle(DS.Palette.textTertiary)
    }
}

// MARK: - Buttons

struct DSPrimaryButtonStyle: ButtonStyle {
    var fill = true
    var isLoading = false
    var tint: Color = DS.Palette.accent
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: DS.Space.xs) {
            if isLoading { ProgressView().tint(DS.Palette.onAccent).controlSize(.small) }
            configuration.label.labelStyle(.titleAndIcon)
        }
        .font(.headline.weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .foregroundStyle(isEnabled || isLoading ? DS.Palette.onAccent : DS.Palette.textTertiary)
        .padding(.horizontal, DS.Space.xl)
        .frame(minHeight: DS.Size.primaryHeight)
        .frame(maxWidth: fill ? .infinity : nil)
        .background {
            RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [tint, tint.opacity(0.78)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                )
                .opacity(isEnabled || isLoading ? 1 : 0.28)
        }
        .overlay {
            RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                .strokeBorder(.white.opacity(configuration.isPressed ? 0.32 : 0.18), lineWidth: 0.8)
        }
        .shadow(color: tint.opacity(configuration.isPressed ? 0.12 : 0.20), radius: 14, y: 6)
        .contentShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
        .scaleEffect(configuration.isPressed ? 0.975 : 1)
        .brightness(configuration.isPressed ? -0.05 : 0)
        .animation(DS.springy, value: configuration.isPressed)
        .hoverEffect(.lift)
    }
}

struct DSSecondaryButtonStyle: ButtonStyle {
    var fill = false
    var tint: Color = DS.Palette.textPrimary
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.titleAndIcon)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .foregroundStyle(tint.opacity(isEnabled ? 1 : 0.38))
            .padding(.horizontal, DS.Space.m)
            .frame(minHeight: DS.Size.control)
            .frame(maxWidth: fill ? .infinity : nil)
            .background(DS.Palette.surfaceRaised.opacity(0.88),
                        in: RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                .strokeBorder(DS.Palette.strokeStrong, lineWidth: 0.8))
            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
            .opacity(configuration.isPressed ? 0.78 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(DS.springy, value: configuration.isPressed)
            .hoverEffect(.highlight)
    }
}

struct DSIconButtonStyle: ButtonStyle {
    var isSelected = false
    var tint: Color = DS.Palette.accent
    var size: CGFloat = DS.Size.control
    var foreground: Color = DS.Palette.textPrimary
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: size * 0.36, weight: .semibold))
            .foregroundStyle(isSelected ? tint : foreground)
            .frame(width: size, height: size)
            .background {
                Circle().fill(DS.Palette.surfaceRaised.opacity(0.92))
            }
            .overlay(Circle().strokeBorder(isSelected ? tint.opacity(0.52) : DS.Palette.strokeStrong, lineWidth: 0.8))
            .shadow(color: .black.opacity(0.18), radius: 9, y: 4)
            .contentShape(Circle())
            .opacity(isEnabled ? (configuration.isPressed ? 0.72 : 1) : 0.34)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(DS.springy, value: configuration.isPressed)
            .animation(DS.springy, value: isSelected)
            .hoverEffect(.highlight)
    }
}

// MARK: - Status and metrics

struct DSStatusPill: View {
    let text: String
    var symbol: String? = nil
    var tone: DS.Tone = .neutral
    var pulsing = false
    var maxLines: Int? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 8) {
            if pulsing {
                Circle().fill(DS.Palette.record).frame(width: 7, height: 7)
                    .opacity(pulse ? 0.32 : 1)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.8).repeatForever(), value: pulse)
                    .onAppear { pulse = true }
            } else if let symbol {
                Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(tone.color)
            }
            Text(text)
                .font(.subheadline.weight(.semibold))
                .lineLimit(maxLines ?? (typeSize >= .xLarge ? 4 : 2))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(DS.Palette.textPrimary)
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(DS.Palette.surfaceRaised.opacity(0.92), in: Capsule())
        .overlay(Capsule().strokeBorder(tone.color.opacity(0.25), lineWidth: 0.8))
        .accessibilityElement(children: .combine)
    }
}

struct DSMetric: View {
    let value: String
    let symbol: String
    var tone: DS.Tone = .neutral

    var body: some View {
        Label {
            Text(value).font(.caption.weight(.semibold).monospacedDigit())
        } icon: {
            Image(systemName: symbol).font(.caption.weight(.semibold)).foregroundStyle(tone.color)
        }
        .foregroundStyle(DS.Palette.textPrimary)
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(DS.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
            .strokeBorder(DS.Palette.stroke, lineWidth: 0.7))
        .lineLimit(1)
    }
}

struct DSProgressRing: View {
    let progress: Double
    var lineWidth: CGFloat = 4
    var tint: Color = DS.Palette.accent

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: progress.isFinite ? min(1, max(0, progress)) : 0)
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.35), value: progress)
        }
    }
}

struct DSProgressBar: View {
    let progress: Double
    var height: CGFloat = 6
    var tint: Color = DS.Palette.accent

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule().fill(LinearGradient(colors: [tint, tint.opacity(0.7)],
                                              startPoint: .leading, endPoint: .trailing))
                    .frame(width: geometry.size.width * (progress.isFinite ? min(1, max(0, progress)) : 0))
            }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.35), value: progress)
    }
}

struct DSToast: View {
    let text: String
    var symbol = "checkmark.circle.fill"
    var tone: DS.Tone = .success

    var body: some View {
        HStack(spacing: DS.Space.xs) {
            Image(systemName: symbol).foregroundStyle(tone.color)
            Text(text).font(.subheadline.weight(.semibold))
        }
        .foregroundStyle(DS.Palette.textPrimary)
        .padding(.horizontal, DS.Space.m)
        .padding(.vertical, DS.Space.s)
        .background(DS.Palette.surfaceHigh, in: Capsule())
        .overlay(Capsule().strokeBorder(tone.color.opacity(0.35), lineWidth: 0.8))
        .shadow(color: .black.opacity(0.3), radius: 14, y: 7)
        .transition(.move(edge: .top).combined(with: .opacity))
        .accessibilityAddTraits(.isStaticText)
    }
}

// MARK: - Selection and action cards

struct DSSegment<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    let symbol: String
    var id: Value { value }
}

struct DSSegmentedPicker<Value: Hashable>: View {
    let segments: [DSSegment<Value>]
    @Binding var selection: Value
    var fillsWidth = false
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 4) {
            ForEach(segments) { segment in
                let selected = selection == segment.value
                Button {
                    withAnimation(DS.springy) { selection = segment.value }
                } label: {
                    ViewThatFits(in: .horizontal) {
                        Label(segment.title, systemImage: segment.symbol).lineLimit(1)
                        Text(segment.title).lineLimit(1)
                        Text(segment.title).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8)
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, fillsWidth ? DS.Space.xs : 14)
                    .padding(.vertical, 6)
                    .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 38)
                    .foregroundStyle(selected ? DS.Palette.onAccent : DS.Palette.textSecondary)
                    .background {
                        if selected {
                            RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                                .fill(DS.Palette.accent)
                                .matchedGeometryEffect(id: "selection", in: namespace)
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous))
                }
                .buttonStyle(.plain)
                .hoverEffect(.highlight)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(DS.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
            .strokeBorder(DS.Palette.stroke, lineWidth: 0.8))
    }
}

struct DSActionCardLabel<Leading: View>: View {
    let title: String
    var subtitle: String?
    var tint: Color = DS.Palette.accent
    var trailingSymbol: String? = "chevron.right"
    @ViewBuilder var leading: () -> Leading

    var body: some View {
        HStack(spacing: DS.Space.s) {
            leading().frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(DS.Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if let trailingSymbol {
                Image(systemName: trailingSymbol).font(.footnote.weight(.semibold))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
        }
        .padding(.horizontal, DS.Space.m)
        .padding(.vertical, DS.Space.s)
        .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
        .background(DS.Palette.surfaceRaised, in: RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
            .strokeBorder(tint.opacity(0.3), lineWidth: 0.8))
        .contentShape(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
    }
}

struct DSActionIcon: View {
    let symbol: String
    var tint: Color = DS.Palette.accent

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 42, height: 42)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.s, style: .continuous)
                .strokeBorder(tint.opacity(0.25), lineWidth: 0.7))
    }
}

struct DSCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(DS.springy, value: configuration.isPressed)
            .hoverEffect(.lift)
    }
}

// MARK: - Wrapping layout

struct DSFlowLayout: Layout {
    var spacing: CGFloat = DS.Space.xs

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = Self.size(of: subviews[index], width: bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(width: size.width, height: size.height))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private static func size(of subview: LayoutSubview, width: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard ideal.width > width else { return ideal }
        let wrapped = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
        return wrapped
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = Self.size(of: subviews[index], width: width)
            let next = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if !row.indices.isEmpty && next > width {
                rows.append(row)
                row = Row()
            }
            let current = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.indices.append(index)
            row.width = current
            row.height = max(row.height, size.height)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}
