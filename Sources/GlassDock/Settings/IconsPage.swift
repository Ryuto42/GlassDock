import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct IconsPage: View {
    @Environment(DockSettings.self) private var settings
    @Environment(DockModel.self) private var model

    var body: some View {
        @Bindable var s = settings
        DisplayScopeCard()
        DockPreviewMini()
        GlassCard(title: "サイズ") {
            SliderRow(title: "アイコン", value: $s.iconSize, range: 20...110, format: "%.0f pt")
            RowDivider()
            SliderRow(title: "間隔", value: $s.spacing, range: 0...24, format: "%.0f pt")
        }
        GlassCard(title: "拡大") {
            OptionRow(title: "スタイル", selection: $s.magnificationStyle)
            if s.magnification {
                RowDivider()
                SliderRow(title: "拡大サイズ", value: $s.magnifiedSize, range: s.iconSize...180, format: "%.0f pt")
                RowDivider()
                SliderRow(title: "範囲", value: $s.magnificationRange, range: 1.5...5, format: "%.1f")
            }
            RowDivider()
            OptionRow(title: "ホバー効果", selection: $s.hoverEffect)
        }
        GlassCard(title: "スタイル") {
            OptionRow(title: "アイコン", selection: $s.iconStyle)
            if s.iconStyle == .tinted {
                RowDivider()
                Row(title: "アイコンの色") { ColorPicker("", selection: $s.iconTint, supportsOpacity: false).labelsHidden() }
            }
            RowDivider()
            SwitchRow(title: "起動していないアプリを薄く", isOn: $s.dimInactive)
            RowDivider()
            SwitchRow(title: "最小化中・非表示中のアプリを薄く", isOn: $s.dimMinimized)
            RowDivider()
            SwitchRow(title: "アイコンに影", isOn: $s.iconShadow)
            RowDivider()
            SwitchRow(title: "名前を常に表示", isOn: $s.alwaysShowLabels)
        }
        GlassCard(title: "インジケータとバッジ") {
            OptionRow(title: "起動中の表示", selection: $s.indicator)
            RowDivider()
            SwitchRow(title: "ウィンドウの数だけ丸を表示（最大3つ）", isOn: $s.indicatorShowsWindowCount)
            RowDivider()
            Row(title: "インジケータの色") {
                if !s.indicatorHex.isEmpty {
                    Button("自動に戻す") { s.indicatorHex = "" }.buttonStyle(.borderless)
                }
                ColorPicker("", selection: $s.indicatorColor, supportsOpacity: false).labelsHidden()
            }
            RowDivider()
            Row(title: "バッジの色") { ColorPicker("", selection: $s.badgeColor, supportsOpacity: false).labelsHidden() }
        }
    }
}
