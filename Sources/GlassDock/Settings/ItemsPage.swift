import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct ItemsPage: View {
    @Environment(DockModel.self) private var model
    @Environment(DockSettings.self) private var settings

    var body: some View {
        GlassCard(title: "アプリ", footer: "ドラッグで並べ替えられます。アイコンは PNG や ICNS などの画像に差し替えられます。") {
            row(.app(url: DockModel.finderURL, pinned: true), removable: false)
            ForEach(model.pinnedApps, id: \.self) { url in
                RowDivider()
                row(.app(url: url, pinned: true))
                    .draggable(url.path)
                    .dropDestination(for: String.self) { paths, _ in
                        return reorder(paths.first, onto: url.path, in: model.pinnedApps.map(\.path)) { model.movePinnedApps(from: $0, to: $1) }
                    }
            }
        }
        GlassCard(title: "フォルダとゴミ箱", footer: "スイッチをオフにすると、固定したまま Dock から隠せます。") {
            ForEach(Array(model.pinnedFolders.enumerated()), id: \.element) { i, url in
                if i > 0 { RowDivider() }
                row(.folder(url: url), visible: Binding(
                    get: { !settings.hiddenFolders.contains(url.path) },
                    set: { show in
                        if show { settings.hiddenFolders.removeAll { $0 == url.path } } else { settings.hiddenFolders.append(url.path) }
                        withAnimation(.smooth) { model.rebuild() }
                    }
                ))
                .draggable(url.path)
                .dropDestination(for: String.self) { paths, _ in
                    return reorder(paths.first, onto: url.path, in: model.pinnedFolders.map(\.path)) { model.movePinnedFolders(from: $0, to: $1) }
                }
            }
            if !model.pinnedFolders.isEmpty { RowDivider() }
            row(.trash, removable: false, iconChange: false, visible: Binding(
                get: { settings.showTrash },
                set: { settings.showTrash = $0; withAnimation(.smooth) { model.rebuild() } }
            ))
        }
        GlassCard(title: "ウィジェット", footer: "Dock 上でもドラッグで並べ替え、上へドラッグで削除できます。") {
            let placed = model.leadingWidgets.map { ($0, true) } + model.trailingWidgets.map { ($0, false) }
            if placed.isEmpty {
                Text("ウィジェットは置かれていません").font(.system(size: 12)).foregroundStyle(.secondary).frame(minHeight: 40)
            }
            ForEach(Array(placed.enumerated()), id: \.element.0) { i, entry in
                if i > 0 { RowDivider() }
                HStack(spacing: 12) {
                    WidgetTile(kind: entry.0, size: 34)
                        .frame(width: 72, alignment: .leading)
                    Text(loc(entry.0.title))
                    Spacer()
                    Picker("", selection: Binding(get: { entry.1 }, set: { model.setWidget(entry.0, leading: $0) })) {
                        Text("左端").tag(true)
                        Text("右端").tag(false)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                    Button { withAnimation(.smooth) { model.remove(.widget(entry.0)) } } label: { Image(systemName: "minus.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
            }
            RowDivider()
            HStack {
                Menu("ウィジェットを追加") {
                    ForEach(WidgetCategory.allCases) { category in
                        Section(loc(category.label)) {
                            ForEach(WidgetKind.allCases.filter { $0.category == category && !model.hasWidget($0) }) { kind in
                                Button(loc(kind.title), systemImage: kind.symbol) { withAnimation(.smooth) { model.addWidget(kind) } }
                            }
                        }
                    }
                }
                .fixedSize()
                Spacer()
                Button("ウィジェットの設定…") { SettingsWindowController.shared.show(tab: .widgets) }
                    .buttonStyle(.borderless)
            }
            .frame(minHeight: 40)
        }
        HStack {
            Button("追加…", systemImage: "plus") { add() }.buttonStyle(.glassProminent)
            Spacer()
            Button("macOS の Dock から読み込む") { model.importFromSystemDock() }.buttonStyle(.glass)
        }
    }

    private func reorder(_ source: String?, onto target: String, in list: [String], move: (IndexSet, Int) -> Void) -> Bool {
        guard let source, let from = list.firstIndex(of: source), let to = list.firstIndex(of: target) else { return false }
        withAnimation(.smooth) { move(IndexSet(integer: from), to > from ? to + 1 : to) }
        return true
    }

    private func row(_ item: DockItem, removable: Bool = true, iconChange: Bool = true, visible: Binding<Bool>? = nil) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: model.icon(for: item)).resizable().frame(width: 28, height: 28)
                .opacity(visible?.wrappedValue == false ? 0.4 : 1)
            Text(item.name)
                .foregroundStyle(visible?.wrappedValue == false ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(item.name)
            Spacer()
            if iconChange {
                Button("アイコン変更") { model.chooseCustomIcon(for: item) }.buttonStyle(.borderless).fixedSize()
                if model.customIcons[model.iconKey(for: item)] != nil {
                    Button("元に戻す") { model.setCustomIcon(nil, for: item) }.buttonStyle(.borderless).fixedSize()
                }
            }
            if let visible {
                Toggle("表示", isOn: visible).toggleStyle(.switch).controlSize(.small).labelsHidden()
                    .help("Dock に表示")
            }
            if removable {
                Button { withAnimation(.smooth) { model.remove(item) } } label: { Image(systemName: "minus.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 40)
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK { model.addToDock(panel.urls) }
    }
}
