import CoreAudio
import QuickLookThumbnailing
import SwiftUI

// MARK: - Control center

struct ControlCenterPanel: View {
    @Environment(DockSettings.self) private var settings
    @Environment(DockModel.self) private var model
    @Bindable private var session = PreviewController.shared.session
    @State private var presets = SettingsPresets.shared
    @State private var hint: String?
    @FocusState private var nameFocused: Bool
    @State private var dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua

    private let perPage = 13

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            leftColumn.frame(width: 272)
            rightColumn.frame(width: 252)
        }
        .onAppear { session.prepareControlCenter(pids: running.map(\.processIdentifier)) }
    }

    // MARK: Left

    private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            SearchField(prompt: "検索", text: $session.controlQuery) {
                if let first = AppActions.searchApps(session.controlQuery).first { launch(first) }
            }
            if session.controlQuery.isEmpty {
                section("固定")
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 10) {
                    ForEach(pinned, id: \.self) { url in
                        AppGridIcon(url: url, removable: url != DockModel.finderURL) { launch(url) } onRemove: {
                            withAnimation(.smooth) { togglePin(url) }
                        }
                    }
                    AddAppTile { addApps() }
                }
            } else {
                section("検索結果")
                let results = AppActions.searchApps(session.controlQuery)
                VStack(spacing: 0) {
                    ForEach(results, id: \.self) { url in
                        HStack(spacing: 8) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.resolvingSymlinksInPath().path)).resizable().frame(width: 22, height: 22)
                            MenuRow(symbol: nil, title: appDisplayName(url)) { launch(url) }
                            PinButton(pinned: isPinned(url)) { withAnimation(.smooth) { togglePin(url) } }
                        }
                    }
                    if results.isEmpty {
                        Text("見つかりません").font(.system(size: 12)).foregroundStyle(.secondary).padding(6)
                    }
                }
            }

            HStack {
                section("プリセット")
                Spacer()
                Menu {
                    Section("外観だけを適用") {
                        ForEach(DockPreset.all) { preset in
                            Button(loc(preset.name)) { withAnimation(.smooth) { settings.apply(preset) } }
                        }
                    }
                } label: {
                    Image(systemName: "paintpalette").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .fixedSize()
                .help("外観テーマ")
            }
            presetCard

            section("システム")
            systemCard

            @Bindable var s = settings
            let magnifying = s.magnificationStyle != .none
            HStack(spacing: 6) {
                SmallToggle(symbol: "gearshape", active: false, hint: loc("設定を開く"), hovered: $hint) {
                    close { SettingsWindowController.shared.show() }
                }
                SmallToggle(symbol: dark ? "moon.fill" : "sun.max.fill", active: dark,
                            hint: loc("ダークモード：%@", dark ? loc("オン") : loc("オフ")), hovered: $hint) {
                    dark.toggle()
                    AppActions.toggleDarkMode()
                }
                SmallToggle(symbol: "dock.arrow.down.rectangle", active: s.autoHide,
                            hint: loc("自動的に隠す：%@", s.autoHide ? loc("オン") : loc("オフ")), hovered: $hint) { s.autoHide.toggle() }
                SmallToggle(symbol: "plus.magnifyingglass", active: magnifying,
                            hint: loc("拡大：%@", magnifying ? loc("オン") : loc("オフ")), hovered: $hint) {
                    s.magnificationStyle = magnifying ? .none : .standard
                }
                SmallToggle(symbol: "moon.zzz", active: false, hint: loc("スリープ"), hovered: $hint) { close { AppActions.sleep() } }
            }
            .padding(6)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.primary.opacity(0.06)))
            .overlay(alignment: .top) {
                if let hint {
                    Text(loc(hint))
                        .font(.system(size: 11, weight: .medium))
                        .contentTransition(.interpolate)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .glassEffect(.regular, in: .capsule)
                        .fixedSize()
                        .offset(y: -32)
                        .allowsHitTesting(false)
                        .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .bottom)).combined(with: .offset(y: 4)))
                }
            }
            .animation(.spring(duration: 0.28, bounce: 0.25), value: hint)
        }
    }

    // MARK: Presets

    private var presetCard: some View {
        let current = presets.currentID()
        let rows = VStack(spacing: 0) {
            ForEach(presets.presets) { p in
                PresetRow(name: p.name, current: p.id == current) { close { presets.apply(p.id) } }
            }
        }
        return VStack(spacing: 0) {
            if presets.presets.isEmpty {
                Text("現在の設定を保存すると、ここから切り替えられます")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 4)
            } else if presets.presets.count > 4 {
                ScrollView { rows }.frame(height: 4 * 30).scrollIndicators(.never).padding(4)
            } else {
                rows.padding(4)
            }
            Divider().opacity(0.4).padding(.horizontal, 12)
            if session.presetNaming {
                HStack(spacing: 8) {
                    TextField("名前", text: $session.presetName)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .focused($nameFocused)
                        .onSubmit(saveNew)
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 15))
                        .foregroundStyle(Color.accentColor)
                        .onTapGesture(perform: saveNew)
                    Image(systemName: "xmark.circle.fill").font(.system(size: 15))
                        .foregroundStyle(.tertiary)
                        .onTapGesture { withAnimation(.smooth(duration: 0.25)) { session.presetNaming = false } }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .transition(.opacity)
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "plus").font(.system(size: 12)).frame(width: 18)
                    Text("現在の設定を保存…").font(.system(size: 12.5))
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
                .onTapGesture {
                    session.presetName = presets.defaultName()
                    withAnimation(.smooth(duration: 0.25)) { session.presetNaming = true }
                    DispatchQueue.main.async { nameFocused = true }
                }
                .transition(.opacity)
            }
        }
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.primary.opacity(0.06)))
    }

    private func saveNew() {
        let name = session.presetName.trimmingCharacters(in: .whitespaces)
        withAnimation(.smooth(duration: 0.3)) {
            presets.saveCurrent(name: name.isEmpty ? presets.defaultName() : name)
            session.presetNaming = false
        }
    }

    private var systemCard: some View {
        let volume = WidgetHub.shared.volume
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: volume.symbol)
                    .font(.system(size: 12))
                    .frame(width: 18)
                    .contentTransition(.symbolEffect(.replace))
                    .onTapGesture { volume.toggleMute() }
                Slider(value: Binding(get: { Double(volume.volume) }, set: { volume.set(Float($0)) }), in: 0...1)
                    .controlSize(.small)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            Divider().opacity(0.4).padding(.horizontal, 12)
            Menu {
                ForEach(session.devices) { d in
                    Button {
                        session.output = d.id
                        AudioDevices.setDefaultOutput(d.id)
                        volume.setActive(false)
                        volume.setActive(true)
                    } label: {
                        if d.id == session.output { Label(d.name, systemImage: "checkmark") } else { Text(d.name) }
                    }
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "speaker.wave.2").font(.system(size: 12)).frame(width: 18)
                    Text(session.devices.first { $0.id == session.output }?.name ?? loc("出力")).font(.system(size: 12.5)).lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
        }
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.primary.opacity(0.06)))
    }

    // MARK: Right

    private var running: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .sorted { ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending }
    }

    private var rightColumn: some View {
        let apps = running
        let pages = max(1, Int(ceil(Double(apps.count) / Double(perPage))))
        let current = min(session.controlPage, pages - 1)
        let slice = Array(apps.dropFirst(current * perPage).prefix(perPage))
        return VStack(alignment: .leading, spacing: 8) {
            section(loc("起動中 - %d", apps.count))
            VStack(spacing: 2) {
                ForEach(slice, id: \.processIdentifier) { app in
                    RunningRow(app: app, windows: session.windowCounts.map { $0[app.processIdentifier] ?? 0 },
                               frontmost: app.isActive,
                               pinned: app.bundleURL.map(isPinned),
                               onPin: { if let url = app.bundleURL { withAnimation(.smooth) { togglePin(url) } } }) {
                        close { app.unhide(); app.activate() }
                    } more: {
                        if let item = model.items.first(where: { $0.runningApp?.processIdentifier == app.processIdentifier }) {
                            PreviewController.shared.showMenu(for: item)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            if pages > 1 {
                HStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(current > 0 ? .primary : .tertiary)
                        .onTapGesture { withAnimation(.smooth) { session.controlPage = max(current - 1, 0) } }
                    ForEach(0..<pages, id: \.self) { i in
                        Capsule().fill(.primary.opacity(i == current ? 0.8 : 0.25)).frame(width: i == current ? 14 : 5, height: 5)
                    }
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(current < pages - 1 ? .primary : .tertiary)
                        .onTapGesture { withAnimation(.smooth) { session.controlPage = min(current + 1, pages - 1) } }
                    Spacer()
                }
            }
        }
        .frame(minHeight: 470, alignment: .top)
    }

    // MARK: Helpers

    private var pinned: [URL] {
        Array(([DockModel.finderURL] + model.pinnedApps).prefix(15))
    }

    private func isPinned(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return path == DockModel.finderURL.path || model.pinnedApps.contains { $0.standardizedFileURL.path == path }
    }

    private func togglePin(_ url: URL) {
        guard url.standardizedFileURL.path != DockModel.finderURL.path else { return }
        if isPinned(url) {
            model.remove(.app(url: url, pinned: true))
        } else {
            model.pin(url)
        }
    }

    private func addApps() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.message = loc("Dock に固定するアプリを選んでください")
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK { model.addToDock(panel.urls) }
    }

    private func section(_ title: String) -> some View {
        Text(loc(title)).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 2)
    }

    private func launch(_ url: URL) {
        close { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
    }

    private func close(_ action: @escaping () -> Void) {
        PreviewController.shared.hide(animated: true)
        action()
    }
}

struct PinButton: View {
    let pinned: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Image(systemName: pinned ? "pin.fill" : "pin")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(pinned ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
            .rotationEffect(.degrees(45))
            .frame(width: 20, height: 20)
            .background(Circle().fill(.primary.opacity(hovering ? 0.12 : 0)))
            .contentShape(Circle())
            .onHover { hovering = $0 }
            .onTapGesture(perform: action)
            .help(pinned ? loc("Dock から削除") : loc("Dock に固定"))
    }
}

struct AddAppTile: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "plus")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 38, height: 38)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(.primary.opacity(hovering ? 0.4 : 0.2), style: StrokeStyle(lineWidth: 1, dash: [3, 3])))
            Text("追加").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: action)
        .help("アプリを Dock に固定")
    }
}

struct SmallToggle: View {
    let symbol: String
    let active: Bool
    let hint: String
    @Binding var hovered: String?
    let action: () -> Void
    @State private var hovering = false
    @State private var pressed = false
    @State private var taps = 0

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(active ? .white : .primary)
            .contentTransition(.symbolEffect(.replace))
            .symbolEffect(.bounce, value: taps)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.primary.opacity(hovering ? 0.14 : 0.07))
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.accentColor.gradient).opacity(active ? 1 : 0)
                }
            }
            .scaleEffect(pressed ? 0.9 : 1)
            .animation(.smooth(duration: 0.3), value: active)
            .contentShape(Rectangle())
            .onHover { h in
                withAnimation(.spring(duration: 0.2)) { hovering = h }
                if h { hovered = hint } else if hovered == hint { hovered = nil }
            }
            .onChange(of: hint) { _, new in if hovering { hovered = new } }
            .onTapGesture {
                taps += 1
                withAnimation(.spring(duration: 0.12)) { pressed = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    withAnimation(.spring(duration: 0.3, bounce: 0.5)) { pressed = false }
                }
                action()
            }
    }
}

struct PresetRow: View {
    let name: String
    let current: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(hovering ? AnyShapeStyle(.white) : AnyShapeStyle(Color.accentColor))
                .opacity(current ? 1 : 0)
                .frame(width: 16)
            Text(loc(name)).font(.system(size: 12.5, weight: current ? .semibold : .regular)).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(hovering ? .white : .primary)
            Spacer(minLength: 6)
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Color.accentColor.opacity(0.85) : .clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: action)
    }
}

struct AppGridIcon: View {
    let url: URL
    var removable = false
    let action: () -> Void
    var onRemove: () -> Void = {}
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.resolvingSymlinksInPath().path))
                .resizable()
                .frame(width: 38, height: 38)
                .scaleEffect(hovering ? 1.1 : 1)
                .overlay(alignment: .topLeading) {
                    if hovering && removable {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .gray)
                            .offset(x: -5, y: -5)
                            .onTapGesture(perform: onRemove)
                            .help("Dock から削除")
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            Text(appDisplayName(url))
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.spring(duration: 0.2)) { hovering = h } }
        .onTapGesture(perform: action)
    }
}

struct RunningRow: View {
    let app: NSRunningApplication
    let windows: Int?
    let frontmost: Bool
    let pinned: Bool?
    let onPin: () -> Void
    let open: () -> Void
    let more: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 9) {
            Image(nsImage: app.icon ?? NSImage()).resizable().frame(width: 20, height: 20)
            Text(app.localizedName ?? "").font(.system(size: 12.5, weight: frontmost ? .semibold : .regular)).lineLimit(1)
            Spacer(minLength: 4)
            if app.isHidden {
                Image(systemName: "eye.slash").font(.system(size: 10)).foregroundStyle(.secondary)
            }
            if let pinned, hovering || pinned {
                PinButton(pinned: pinned, action: onPin)
            }
            if let windows {
                // 桁が増えても折り返さず、カプセルが数字に合わせて伸びるようにする
                Text("\(windows)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .frame(minWidth: 18, minHeight: 16)
                    .background(Capsule().fill(.primary.opacity(0.1)))
            }
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.tertiary)
                .frame(width: 16, height: 20)
                .contentShape(Rectangle())
                .onTapGesture(perform: more)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(frontmost ? Color.accentColor.opacity(0.25) : .primary.opacity(hovering ? 0.08 : 0)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: open)
    }
}

struct ControlTile: View {
    let size: CGFloat

    var body: some View {
        let inset = size * 0.08
        let h = size - inset * 2
        ZStack {
            Image(systemName: "switch.2")
                .font(.system(size: h * 0.42, weight: .semibold))
                .foregroundStyle(.primary)
        }
        .frame(width: h, height: h)
        .background(AppGlass(cornerRadius: h * 0.24))
        .padding(inset)
    }
}
