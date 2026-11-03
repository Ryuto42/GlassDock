import SwiftUI

// 統合アプリ（Shoji）が、GlassDock の設定ウィンドウのサイドバーにほかの機能のページを足すための口。
// 単体アプリでは空のままなので、これまでどおり GlassDock の項目だけが並ぶ
public struct HostSettingsPane: Identifiable {
    public let id: String
    public let title: String
    public let symbol: String
    public let color: Color
    public let section: String
    // 中身が自分でスクロールする（Form など）なら false。GlassDock のページと同じ ScrollView には入れない
    public let wrapsInScroll: Bool
    let content: () -> AnyView

    public init(id: String, title: String, symbol: String, color: Color, section: String, wrapsInScroll: Bool = true,
                @ViewBuilder content: @escaping () -> some View) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.color = color
        self.section = section
        self.wrapsInScroll = wrapsInScroll
        self.content = { AnyView(content()) }
    }
}

@MainActor
public enum HostSettings {
    public static var panes: [HostSettingsPane] = []
    // サイドバーで GlassDock の項目をまとめる見出し（足したページがあるときだけ使う）
    public static var dockSection = "Dock"
    // GlassDock の項目より上に並べる見出し（統合アプリ全体の設定など）
    public static var sectionsBeforeDock: [String] = []

    static func pane(_ id: String?) -> HostSettingsPane? { id.flatMap { id in panes.first { $0.id == id } } }
}

// ほかの機能のページも GlassDock と同じ見た目で作れるよう、部品を公開する（設定ウィンドウの中でだけ使える）
public struct SettingsCard<Content: View>: View {
    var title: String?
    var footer: String?
    var content: Content

    public init(title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    public var body: some View { GlassCard(title: title, footer: footer) { content } }
}

public struct SettingsSwitch: View {
    let title: String
    @Binding var isOn: Bool

    public init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    public var body: some View { SwitchRow(title: title, isOn: $isOn) }
}

public struct SettingsRow<Control: View>: View {
    let title: String
    var control: Control

    public init(_ title: String, @ViewBuilder control: () -> Control) {
        self.title = title
        self.control = control()
    }

    public var body: some View { Row(title: title) { control } }
}

public struct SettingsDivider: View {
    public init() {}
    public var body: some View { RowDivider() }
}

// 別のページへ移るボタン。pane は GlassDock のタブ名（general など）か、足したページの id
public struct SettingsLink: View {
    let title: String
    let pane: String
    @Environment(SettingsRouter.self) private var router

    public init(_ title: String, pane: String) {
        self.title = title
        self.pane = pane
    }

    public var body: some View {
        Row(title: title) {
            Button { router.open(pane) } label: {
                Label(loc("開く"), systemImage: "arrow.right.circle.fill")
            }
            .buttonStyle(.glass)
        }
    }
}
