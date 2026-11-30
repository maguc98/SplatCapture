// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Copyright 2026 Kuo Feng-Yuan (KuoFengYuan). See LICENSE and NOTICE.
//
//  CameraControlBar.swift
//  fable — 相機設定：具名控制項與自適應滑桿
//

import SwiftUI

struct CameraControlBar: View {
    @ObservedObject var controls: CameraControls
    /// 掃描中不給調 —— 中途改曝光會讓前後幀成像不一致，等於自己製造外觀不一致
    let enabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.s) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("CAMERA CONTROLS")
                        .font(.caption2.weight(.black))
                        .tracking(1.35)
                        .foregroundStyle(DS.Palette.accent)
                    Text(L10n.text("相機進階控制"))
                        .font(.headline.weight(.bold))
                        .foregroundStyle(DS.Palette.textPrimary)
                }
                Spacer()
                if !enabled {
                    Label(L10n.text("掃描中已鎖定"), systemImage: "lock.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(DS.Palette.warning)
                }
            }
            ForEach(CameraControls.Item.allCases) { item in
                DisclosureGroup(isExpanded: Binding(
                    get: { controls.expanded == item },
                    set: { expanded in
                        if expanded { controls.syncFromDevice() }
                        controls.expanded = expanded ? item : nil
                    })) {
                    slider(for: item)
                        .padding(.top, DS.Space.xs)
                } label: {
                    HStack(spacing: DS.Space.s) {
                        Image(systemName: item.symbol)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(DS.Palette.accent)
                            .frame(width: 38, height: 38)
                            .background(DS.Palette.accent.opacity(0.11),
                                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(item.label)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DS.Palette.textPrimary)
                            Text(valueText(item))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(DS.Palette.textSecondary)
                        }
                        Spacer()
                        if controls.expanded == item {
                            Text(L10n.text("調整中"))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(DS.Palette.accent)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .padding(DS.Space.s)
                .background(DS.Palette.surfaceRaised,
                            in: RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.m, style: .continuous)
                    .strokeBorder(controls.expanded == item ? DS.Palette.accent.opacity(0.35) : DS.Palette.stroke,
                                  lineWidth: 0.8))
                .tint(DS.Palette.accent)
            }
            Button {
                controls.resetAll()
                controls.expanded = nil
            } label: {
                Label(L10n.text("重設相機參數"), systemImage: "arrow.uturn.backward")
                    .frame(maxWidth: .infinity, minHeight: DS.Size.control)
            }
            .buttonStyle(DSSecondaryButtonStyle(fill: true))
            .disabled(!controls.hasManualOverride)
        }
        .disabled(!enabled)
    }

    // MARK: - 展開的滑桿

    @ViewBuilder
    private func slider(for item: CameraControls.Item) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            switch item {
            case .ev:
                Slider(value: $controls.ev, in: controls.evRange) { _ in controls.applyEV() }
                    .onChange(of: controls.ev) { _, _ in controls.applyEV() }
            case .shutter:
                Slider(value: $controls.shutterSec, in: controls.shutterRange) { editing in
                    if editing { controls.shutterManual = true }
                    controls.applyExposure()
                }
                .onChange(of: controls.shutterSec) { _, _ in
                    controls.shutterManual = true; controls.applyExposure()
                }
            case .iso:
                Slider(value: $controls.iso, in: controls.isoRange) { editing in
                    if editing { controls.isoManual = true }
                    controls.applyExposure()
                }
                .onChange(of: controls.iso) { _, _ in
                    controls.isoManual = true; controls.applyExposure()
                }
            case .wb:
                Slider(value: $controls.kelvin, in: controls.kelvinRange) { editing in
                    if editing { controls.wbManual = true }
                    controls.applyWhiteBalance()
                }
                .onChange(of: controls.kelvin) { _, _ in
                    controls.wbManual = true; controls.applyWhiteBalance()
                }
            case .focus:
                Slider(value: $controls.lensPosition, in: 0...1) { editing in
                    if editing { controls.focusManual = true }
                    controls.applyFocus()
                }
                .onChange(of: controls.lensPosition) { _, _ in
                    controls.focusManual = true; controls.applyFocus()
                }
            }
            if item == .shutter {
                Text(L10n.text("較長曝光會增加運動模糊風險"))
                    .font(.caption2).foregroundStyle(DS.Palette.textSecondary)
            }
        }
        .tint(DS.Palette.accent)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(item.label)
        .padding(.vertical, 10)
    }

    private func valueText(_ item: CameraControls.Item) -> String {
        switch item {
        case .ev:      String(format: "%+.1f EV", controls.ev)
        case .shutter: controls.shutterManual
                        ? "1/\(Int((1 / controls.shutterSec).rounded()))s" : L10n.text("自動")
        case .iso:     controls.isoManual ? "\(Int(controls.iso))" : L10n.text("自動")
        case .wb:      controls.wbManual ? "\(Int(controls.kelvin))K" : L10n.text("自動")
        case .focus:   controls.focusManual
                        ? String(format: "%.2f", controls.lensPosition) : L10n.text("自動")
        }
    }
}
