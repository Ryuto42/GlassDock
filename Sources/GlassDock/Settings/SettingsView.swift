import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?
    private var closeObserver: NSObjectProtocol?
    private let router = SettingsRouter()

    func show(tab: SettingsTab = .general) {
        router.tab = tab
        router.pane = nil
        present()
    }

    // GlassDock のタブ名か、統合アプリが足したページの id を開く
    func show(pane id: String) {
        router.open(id)
        present()
    }

    private func present() {
        if window == nil {
            let host = NSHostingController(rootView: SettingsView(router: router)
                .environment(DockSettings.shared)
                .environment(DockModel.shared))
            // 中身から大きさを毎回計算し直さない（開いたままでも配置の再計算が続かないように）
            host.sizingOptions = []
            let w = NSWindow(contentViewController: host)
            w.title = AppHost.isStandalone ? "GlassDock" : "Shoji"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.toolbar = NSToolbar(identifier: "settings")
            w.toolbarStyle = .unified
            w.isReleasedWhenClosed = false
            w.setContentSize(NSSize(width: 860, height: 640))
            w.minSize = NSSize(width: 760, height: 520)
            w.center()
            window = w
            // 閉じている間も画面の更新や Timer が動き続けないよう、閉じたら中身ごと手放す（開いていたタブは router が覚えている）
            closeObserver = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
                MainActor.assumeIsolated { SettingsWindowController.shared.windowWillClose() }
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func close() { window?.close() }

    private func windowWillClose() {
        if let closeObserver { NotificationCenter.default.removeObserver(closeObserver) }
        closeObserver = nil
        DispatchQueue.main.async { self.window = nil }
    }
}

@Observable
final class SettingsRouter {
    var tab: SettingsTab = .general
    // 統合アプリが足したページを開いているときの id（nil なら tab を出す）
    var pane: String?
    // 外観・アイコン・配置で編集するディスプレイ（nil なら共通の設定）
    var displayID: String?

    func open(_ id: String) {
        if let t = SettingsTab(rawValue: id) {
            tab = t
            pane = nil
        } else if HostSettings.pane(id) != nil {
            pane = id
        }
    }

    var targetSettings: DockSettings {
        displayID.map(DockSettings.settings(forDisplay:)) ?? .shared
    }
}

enum SettingsTab: String, CaseIterable, Identifiable {
    case general, displays, appearance, icons, widgets, preview, items, presets, permissions
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: loc("一般")
        case .displays: loc("ディスプレイ")
        case .appearance: loc("外観")
        case .icons: loc("アイコン")
        case .widgets: loc("ウィジェット")
        case .preview: loc("プレビュー")
        case .items: loc("アイテム")
        case .presets: loc("プリセット")
        case .permissions: loc("権限")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .displays: "display.2"
        case .appearance: "paintpalette.fill"
        case .icons: "app.badge.fill"
        case .widgets: "square.grid.3x2.fill"
        case .preview: "rectangle.on.rectangle"
        case .items: "dock.rectangle"
        case .presets: "square.stack.3d.up.fill"
        case .permissions: "lock.shield.fill"
        }
    }

    var color: Color {
        switch self {
        case .general: .gray
        case .displays: .cyan
        case .appearance: .pink
        case .icons: .blue
        case .widgets: .orange
        case .preview: .purple
        case .items: .teal
        case .presets: .indigo
        case .permissions: .green
        }
    }
}

struct SettingsView: View {
    @Bindable var router: SettingsRouter

    var body: some View {
        NavigationSplitView {
            List(selection: Binding<String?>(get: { router.pane ?? router.tab.rawValue }, set: { if let id = $0 { router.open(id) } })) {
                if HostSettings.panes.isEmpty {
                    dockItems
                } else {
                    ForEach(hostSections.filter { HostSettings.sectionsBeforeDock.contains($0) }, id: \.self) { section in
                        Section(section) { hostItems(section) }
                    }
                    Section(HostSettings.dockSection) { dockItems }
                    ForEach(hostSections.filter { !HostSettings.sectionsBeforeDock.contains($0) }, id: \.self) { section in
                        Section(section) { hostItems(section) }
                    }
                }
            }
            .navigationSplitViewColumnWidth(200)
        } detail: {
            ZStack {
                SettingsBackdrop()
                if let pane = HostSettings.pane(router.pane), !pane.wrapsInScroll {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(pane.title)
                            .font(.system(size: 28, weight: .bold))
                            .padding(.horizontal, 28)
                            .padding(.top, 8)
                        pane.content()
                            .scrollContentBackground(.hidden)
                    }
                    .id(pane.id)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            Text(HostSettings.pane(router.pane)?.title ?? router.tab.title)
                                .font(.system(size: 28, weight: .bold))
                                .padding(.top, 8)
                            page
                        }
                        .padding(.horizontal, 28)
                        .padding(.bottom, 28)
                        .frame(maxWidth: 720, alignment: .leading)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollEdgeEffectStyle(.soft, for: .top)
                }
            }
            .animation(.smooth(duration: 0.25), value: router.tab)
            .animation(.smooth(duration: 0.25), value: router.pane)
        }
        .environment(router)
    }

    private var hostSections: [String] {
        HostSettings.panes.map(\.section).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    private func hostItems(_ section: String) -> some View {
        ForEach(HostSettings.panes.filter { $0.section == section }) { p in
            sidebarLabel(p.title, symbol: p.symbol, color: p.color).tag(p.id)
        }
    }

    @ViewBuilder private var dockItems: some View {
        ForEach(SettingsTab.allCases) { tab in
            sidebarLabel(tab.title, symbol: tab.symbol, color: tab.color).tag(tab.rawValue)
        }
    }

    private func sidebarLabel(_ title: String, symbol: String, color: Color) -> some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(color.gradient))
        }
    }

    @ViewBuilder private var page: some View {
        if let pane = HostSettings.pane(router.pane) {
            pane.content()
        } else {
            tabPage
        }
    }

    @ViewBuilder private var tabPage: some View {
        switch router.tab {
        case .general: GeneralPage()
        case .displays: DisplaysPage()
        case .appearance: AppearancePage().environment(router.targetSettings)
        case .icons: IconsPage().environment(router.targetSettings)
        case .widgets: WidgetsPage()
        case .preview: PreviewPage()
        case .items: ItemsPage()
        case .presets: PresetsPage()
        case .permissions: PermissionsPage()
        }
    }
}
