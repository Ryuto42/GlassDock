import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct PreviewPage: View {
    @Environment(DockSettings.self) private var settings

    var body: some View {
        @Bindable var s = settings
        GlassCard(title: "ウィンドウプレビュー", footer: "サムネイルをクリックするとそのウィンドウを前面に出します。ホバーで最小化・閉じるボタンが出ます。") {
            SwitchRow(title: "ホバーでウィンドウをプレビュー", isOn: $s.previewEnabled)
            RowDivider()
            SwitchRow(title: "ライブ更新（表示中のみ 1 秒ごと）", isOn: $s.livePreview)
            RowDivider()
            SliderRow(title: "サムネイルの大きさ", value: $s.previewSize, range: 140...360, format: "%.0f pt")
            RowDivider()
            SliderRow(title: "表示までの時間", value: $s.previewDelay, range: 0...0.8, format: "%.2f 秒")
        }
    }
}
