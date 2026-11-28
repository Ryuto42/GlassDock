import QuickLookThumbnailing
import SwiftUI

// MARK: - Context menu

@Observable
final class MenuSearch {
    var query = ""
    @ObservationIgnored private var cache: (pid: pid_t, commands: [AppActions.MenuCommand])?

    func commands(pid: pid_t) -> [AppActions.MenuCommand] {
        if cache?.pid != pid { cache = (pid, AppActions.menuCommands(pid: pid)) }
        return cache?.commands ?? []
    }

    func reset() {
        query = ""
        cache = nil
    }
}

struct ContextMenuPanel: View {
    let item: DockItem
    let state: PreviewState
    @Environment(DockModel.self) private var model
    private let controller = PreviewController.shared

    var body: some View {
        let search = controller.menuSearch
        VStack(alignment: .leading, spacing: 10) {
            PanelHeader(icon: icon, title: item.name, subtitle: subtitle)
            if !state.dockMenu.isEmpty, case .app(let url) = item.kind {
                // 最近使った書類などで項目が多いアプリでは、パネルが画面からはみ出さないようスクロールさせる
                let rows = VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(state.dockMenu.enumerated()), id: \.offset) { _, title in
                        MenuRow(symbol: Self.symbol(for: title), title: title) {
                            run { AppActions.pressDockMenuItem(for: url, title: title) }
                        }
                    }
                }
                Group {
                    if state.dockMenu.count > 8 {
                        ScrollView { rows }.frame(maxHeight: 8 * 27)
                    } else {
                        rows
                    }
                }
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.primary.opacity(0.05)))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if let app = item.runningApp {
                SearchField(prompt: "ウィンドウやメニューを検索", text: Binding(get: { search.query }, set: { search.query = $0 }))
                if search.query.isEmpty {
                    windowList(app)
                    actionGrid(app)
                } else {
                    searchResults(app, query: search.query)
                }
            } else {
                staticActions
            }
            Divider().opacity(0.5)
            secondaryRows
        }
        .frame(width: 290)
    }

    private var icon: NSImage? {
        item.widgetKind == nil ? model.icon(for: item) : nil
    }

    private var subtitle: String? {
        switch item.kind {
        case .app:
            if item.runningApp != nil {
                return state.windows.isEmpty ? "実行中" : loc("実行中・ウィンドウ %d", state.windows.count)
            }
            if item.isLingering { return "バックグラウンドで実行中" }
            return item.isPinned ? "Dock に固定" : nil
        case .folder: return "フォルダ"
        case .trash: return "ゴミ箱"
        case .widget: return "ウィジェット"
        default: return nil
        }
    }

    @ViewBuilder private func windowList(_ app: NSRunningApplication) -> some View {
        if !state.windows.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                MenuSectionLabel(title: "ウィンドウ").padding(.bottom, 2)
                ForEach(state.windows.prefix(6)) { w in
                    MenuRow(symbol: w.isMinimized ? "minus.square" : "macwindow",
                            title: w.title.isEmpty ? loc("名称未設定") : w.title,
                            detail: w.isMinimized ? loc("最小化中") : nil) {
                        controller.focus(w)
                    }
                }
            }
        }
    }

    private func actionGrid(_ app: NSRunningApplication) -> some View {
        TileGrid(columns: 3) {
            ActionTile(symbol: "plus.rectangle.on.rectangle", title: "新規ウインドウ") { run { AppActions.newWindow(app) } }
            ActionTile(symbol: "minus.rectangle", title: "すべて最小化") { run { WindowService.shared.minimizeAll(pid: app.processIdentifier) } }
            ActionTile(symbol: "xmark.rectangle", title: "すべて閉じる") { run { AppActions.closeAll(app) } }
            ActionTile(symbol: app.isHidden ? "eye" : "eye.slash", title: app.isHidden ? "表示" : "隠す") {
                run { if app.isHidden { app.unhide() } else { app.hide() } }
            }
            ActionTile(symbol: "arrow.clockwise", title: "再起動") { run { AppActions.relaunch(app) } }
            ActionTile(symbol: "power", title: "終了", destructive: true) { run { app.terminate() } }
        }
    }

    @ViewBuilder private func searchResults(_ app: NSRunningApplication, query: String) -> some View {
        let q = query.lowercased()
        let windows = state.windows.filter { $0.title.lowercased().contains(q) }.prefix(4)
        let commands = controller.menuSearch.commands(pid: app.processIdentifier)
            .filter { $0.title.lowercased().contains(q) || $0.path.lowercased().contains(q) }
            .prefix(8)
        VStack(alignment: .leading, spacing: 0) {
            if !windows.isEmpty {
                MenuSectionLabel(title: "ウィンドウ")
                ForEach(Array(windows)) { w in
                    MenuRow(symbol: "macwindow", title: w.title) { controller.focus(w) }
                }
            }
            if !commands.isEmpty {
                MenuSectionLabel(title: "メニュー").padding(.top, 4)
                ForEach(Array(commands)) { c in
                    MenuRow(symbol: "filemenu.and.selection", title: c.title, detail: c.shortcut.isEmpty ? c.path : c.shortcut) {
                        run {
                            app.activate()
                            c.element.perform(kAXPressAction)
                        }
                    }
                    .help(c.path)
                }
            }
            if windows.isEmpty && commands.isEmpty {
                Text("見つかりません").font(.system(size: 12)).foregroundStyle(.secondary).padding(8)
            }
        }
    }

    @ViewBuilder private var staticActions: some View {
        switch item.kind {
        case .app:
            TileGrid(columns: 2) {
                ActionTile(symbol: "arrow.up.forward.app", title: "開く") { run { model.activate(item) } }
                ActionTile(symbol: "folder", title: loc("%@ に表示", FileViewer.name)) { run { reveal() } }
            }
        case .folder(let url):
            TileGrid(columns: 2) {
                ActionTile(symbol: "folder", title: "開く") { run { FileViewer.open(url) } }
                ActionTile(symbol: "magnifyingglass", title: loc("%@ に表示", FileViewer.name)) { run { reveal() } }
            }
        case .trash:
            TrashActions()
        case .widget(let kind):
            TileGrid(columns: 2) {
                ActionTile(symbol: model.leadingWidgets.contains(kind) ? "arrow.right.to.line" : "arrow.left.to.line",
                           title: model.leadingWidgets.contains(kind) ? "右端へ移動" : "左端へ移動") {
                    run { model.setWidget(kind, leading: !model.leadingWidgets.contains(kind)) }
                }
                ActionTile(symbol: "square.grid.3x2", title: "ウィジェット") { run { SettingsWindowController.shared.show(tab: .widgets) } }
            }
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var secondaryRows: some View {
        VStack(alignment: .leading, spacing: 0) {
            if case .app(let url) = item.kind {
                if item.runningApp != nil {
                    MenuRow(symbol: "magnifyingglass", title: loc("%@ に表示", FileViewer.name)) { run { reveal() } }
                }
                if url != DockModel.finderURL {
                    if item.isPinned {
                        MenuRow(symbol: "pin.slash", title: "Dock から削除") { run { model.remove(item) } }
                    } else {
                        MenuRow(symbol: "pin", title: "Dock に固定") { run { model.pin(url) } }
                    }
                }
            }
            if case .folder = item.kind {
                MenuRow(symbol: "pin.slash", title: "Dock から削除") { run { model.remove(item) } }
            }
            if case .widget = item.kind {
                MenuRow(symbol: "trash", title: "Dock から削除", destructive: true) { run { model.remove(item) } }
            }
            if item.widgetKind == nil, item.kind != .trash, item.kind != .control {
                MenuRow(symbol: "photo", title: "アイコンを変更…") { run { model.chooseCustomIcon(for: item) } }
                if model.customIcons[model.iconKey(for: item)] != nil {
                    MenuRow(symbol: "arrow.uturn.backward", title: "アイコンを元に戻す") { run { model.setCustomIcon(nil, for: item) } }
                }
            }
            if item.runningApp != nil || item.isLingering, item.url != DockModel.finderURL {
                // 未保存のデータが消えるため、もう一度押したときだけ実行する
                let session = controller.session
                MenuRow(symbol: "exclamationmark.octagon", title: session.confirmForceQuit ? "もう一度押すと強制終了（未保存の内容は失われます）" : "強制終了",
                        destructive: true, titleLines: 2) {
                    if session.confirmForceQuit {
                        run {
                            if let app = item.runningApp { app.forceTerminate() } else { model.forceQuitLingering(item) }
                        }
                    } else {
                        withAnimation(.spring(duration: 0.2)) { session.confirmForceQuit = true }
                    }
                }
            }
            MenuRow(symbol: "gearshape", title: "Dock 設定…") { run { SettingsWindowController.shared.show() } }
        }
    }

    private func reveal() {
        if let url = item.url { FileViewer.reveal(url) }
    }

    static func symbol(for title: String) -> String {
        let t = title.lowercased()
        if t.contains("シークレット") || t.contains("プライベート") || t.contains("incognito") || t.contains("private") { return "eyeglasses" }
        if t.contains("ウインドウ") || t.contains("ウィンドウ") || t.contains("window") { return "macwindow.badge.plus" }
        if t.contains("タブ") || t.contains("tab") { return "plus.square.on.square" }
        if t.contains("新規") || t.contains("new") { return "plus" }
        if t.contains("再生") || t.contains("play") { return "play.fill" }
        if t.contains("次") || t.contains("next") { return "forward.fill" }
        if t.contains("前") || t.contains("previous") { return "backward.fill" }
        return "app.badge"
    }

    private func run(_ action: @escaping () -> Void) {
        controller.hide(animated: true)
        action()
    }
}
