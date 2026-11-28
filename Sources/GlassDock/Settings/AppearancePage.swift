import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct DockPreviewMini: View {
    @Environment(DockSettings.self) private var settings
    @Environment(DockModel.self) private var model
    @Environment(\.colorScheme) private var systemScheme

    var body: some View {
        let items = Array(model.items.filter { if case .app = $0.kind { return true } else { return false } }.prefix(7))
        let size: CGFloat = min(CGFloat(settings.iconSize), 46)
        let pad = max(4, size * 0.25 * CGFloat(settings.paddingScale))
        let thickness = size + pad * 2
        HStack(spacing: CGFloat(settings.spacing)) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                miniIcon(item, size: size, pad: pad)
                if i == 3 && settings.dividerStyle == .line {
                    Capsule().fill(.primary.opacity(0.22)).frame(width: 1, height: size * 0.7)
                }
            }
        }
        .padding(pad)
        .background {
            DockSurface(cornerRadius: settings.layoutStyle == .taskbar ? 6 : thickness * CGFloat(settings.cornerRatio))
        }
        .environment(\.colorScheme, scheme)
        .frame(maxWidth: .infinity)
        .frame(height: 150)
        .background {
            ZStack {
                LinearGradient(colors: [.orange, .pink, .purple, .blue], startPoint: .topLeading, endPoint: .bottomTrailing)
                Circle().fill(.yellow.opacity(0.7)).frame(width: 120).offset(x: -160, y: -30).blur(radius: 20)
                Circle().fill(.cyan.opacity(0.6)).frame(width: 160).offset(x: 170, y: 40).blur(radius: 24)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(alignment: .topLeading) {
            Text("プレビュー")
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(AppGlass(cornerRadius: 11))
                .padding(12)
        }
    }

    private var scheme: ColorScheme {
        switch settings.appearanceMode {
        case .light: .light
        case .dark: .dark
        case .system: systemScheme
        }
    }

    private func miniIcon(_ item: DockItem, size: CGFloat, pad: CGFloat) -> some View {
        let image = Image(nsImage: model.icon(for: item)).resizable()
        return Group {
            switch settings.iconStyle {
            case .original: image
            case .monochrome: image.saturation(0).contrast(1.1)
            case .tinted: image.saturation(0).brightness(0.15).colorMultiply(settings.iconTint)
            }
        }
        .frame(width: size, height: size)
        .overlay(alignment: .bottom) {
            if item.isRunning, [.dot, .bar, .glow].contains(settings.indicator) {
                Capsule().fill(settings.indicatorColor.opacity(0.8))
                    .frame(width: settings.indicator == .dot ? 4 : size * 0.4, height: settings.indicator == .glow ? 3 : 4)
                    .shadow(color: settings.indicator == .glow ? settings.indicatorColor : .clear, radius: 5)
                    .offset(y: pad / 2 + 2)
            }
        }
    }
}

struct AppearancePage: View {
    @Environment(DockSettings.self) private var settings

    var body: some View {
        @Bindable var s = settings
        DisplayScopeCard()
        DockPreviewMini()
        GlassCard(title: "プリセット") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(DockPreset.all) { PresetChip(preset: $0) }
                }
                .padding(.vertical, 8)
            }
        }
        GlassCard(title: "素材") {
            OptionRow(title: "背景", selection: $s.material)
            RowDivider()
            OptionRow(title: "外観モード", selection: $s.appearanceMode)
            RowDivider()
            Row(title: "色") { ColorPicker("", selection: $s.tint, supportsOpacity: false).labelsHidden() }
            RowDivider()
            SliderRow(title: "色の濃さ", value: $s.tintStrength, range: 0...1, format: "%.0f%%", scale: 100)
            RowDivider()
            SliderRow(title: "ダークモード時の透明度", value: $s.darkTransparency, range: 0...0.6, format: "%.0f%%", scale: 100)
        }
        GlassCard(title: "形") {
            SliderRow(title: "角の丸み", value: $s.cornerRatio, range: 0...0.5, format: "%.0f%%", scale: 200)
            RowDivider()
            SliderRow(title: "内側の余白", value: $s.paddingScale, range: 0.4...2, format: "%.1f×")
            RowDivider()
            SliderRow(title: "枠線の太さ", value: $s.borderWidth, range: 0...3, format: "%.1f pt")
            if s.borderWidth > 0 {
                RowDivider()
                SliderRow(title: "枠線の濃さ", value: $s.borderOpacity, range: 0...1, format: "%.0f%%", scale: 100)
            }
            RowDivider()
            SliderRow(title: "影", value: $s.shadowStrength, range: 0...1, format: "%.0f%%", scale: 100)
            RowDivider()
            OptionRow(title: "区切り", selection: $s.dividerStyle)
        }
    }
}

struct PresetChip: View {
    let preset: DockPreset
    @Environment(DockSettings.self) private var settings
    @State private var hovering = false

    var body: some View {
        let radius = preset.layoutStyle == .taskbar ? 2 : 22 * preset.cornerRatio
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let tint = preset.tintStrength > 0 ? Color(hex: preset.tintHex).opacity(preset.tintStrength) : nil
        VStack(spacing: 6) {
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [.orange, .pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
                HStack(spacing: 4) {
                    ForEach(0..<4) { i in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill([Color.blue, .green, .orange, .red][i].gradient)
                            .saturation(preset.iconStyle == .monochrome ? 0 : 1)
                            .frame(width: 12, height: 12)
                    }
                }
                .frame(width: preset.layoutStyle == .taskbar ? 104 : 80, height: 22)
                .background {
                    if preset.material == .solid {
                        shape.fill(Color(hex: preset.tintHex).opacity(0.3 + preset.tintStrength * 0.7))
                    } else {
                        Color.clear.glassEffect((preset.material == .clearGlass ? Glass.clear : .regular).tint(tint), in: shape)
                    }
                }
                .padding(.bottom, preset.layoutStyle == .taskbar ? 0 : 6)
            }
            .frame(width: 104, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .scaleEffect(hovering ? 1.05 : 1)
            Text(preset.name).font(.system(size: 11, weight: .medium))
        }
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.spring(duration: 0.25)) { hovering = h } }
        .onTapGesture { withAnimation(.smooth) { settings.apply(preset) } }
    }
}
