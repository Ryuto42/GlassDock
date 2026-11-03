import AppKit
import ApplicationServices
@preconcurrency import ScreenCaptureKit
import SwiftUI

@Observable
final class SwitcherState {
    var windows: [WindowInfo] = []
    var thumbnails: [CGWindowID: CGImage] = [:]
    var appNames: [pid_t: String] = [:]
    var icons: [pid_t: NSImage] = [:]
    var selectedID: CGWindowID?
    var query = ""
    var searching = false
    var visible = false
    // パネル（ガラスの板）の位置。画面全体を覆う透明なウィンドウの中の座標
    var panelRect: CGRect = .zero
    // 各カードの配置（パネル内の座標）。絞り込みで外れたウィンドウは含まない
    @ObservationIgnored var targets: [CGWindowID: CGRect] = [:]

    var items: [WindowInfo] {
        guard !query.isEmpty else { return windows }
        return windows.filter {
            $0.title.localizedCaseInsensitiveContains(query) || (appNames[$0.pid] ?? "").localizedCaseInsensitiveContains(query)
        }
    }
}

nonisolated private struct AXWindowEntry: Sendable {
    let id: CGWindowID
    let title: String
    let minimized: Bool
    let standard: Bool
    let size: CGSize
}

@MainActor
final class WindowSwitcher {
    static let shared = WindowSwitcher()

    let state = SwitcherState()
    private let tap = SwitcherEventTap { command in
        DispatchQueue.main.async { MainActor.assumeIsolated { WindowSwitcher.shared.handle(command) } }
    }
    private var panel: OverlayPanel?
    private var canvas: SwitcherCanvasView?
    private var isOpen = false
    private var shown = false
    private var generation = 0
    private var axTask: Task<Void, Never>?
    private var thumbTask: Task<Void, Never>?
    private var extraThumbTask: Task<Void, Never>?
    private var mouseMonitor: Any?
    private var retryTimer: Timer?
    private var mouseAtOpen: CGPoint = .zero
    private var mouseMoved = false
    private var userMoved = false
    private var reverseAtOpen = false
    private var appOrder: [pid_t] = []
    private var screen: NSScreen?
    private var panelFrame: CGRect = .zero
    // この回に取った ScreenCaptureKit のウィンドウ一覧。AX で後から見つかった最小化ウィンドウを撮るのに使う
    private var content: SCShareableContent?
    private var requested = Set<CGWindowID>()
    // サムネイルなどがそろうまで（最長 0.25 秒）待ってから出す
    private var minDelayPassed = false
    private var axReady = false
    private var thumbsReady = false

    private var running = false
    private var observing = false

    func start() {
        running = true
        applyEnabled()
        guard !observing else { return }
        observing = true
        observeSettings()
    }

    func stop() {
        running = false
        applyEnabled()
    }

    private func observeSettings() {
        withObservationTracking {
            _ = DockSettings.shared.windowSwitcherEnabled
        } onChange: {
            DispatchQueue.main.async {
                WindowSwitcher.shared.applyEnabled()
                WindowSwitcher.shared.observeSettings()
            }
        }
    }

    private func applyEnabled() {
        retryTimer?.invalidate()
        retryTimer = nil
        guard running, DockSettings.shared.windowSwitcherEnabled else {
            tap.stop()
            close()
            return
        }
        guard !tap.start() else { return }
        // アクセシビリティ権限がまだない場合は、許可されるまで間隔をあけて作り直す
        let timer = Timer(timeInterval: 5, repeats: true) { _ in
            MainActor.assumeIsolated {
                let s = WindowSwitcher.shared
                if s.tap.start() { s.retryTimer?.invalidate(); s.retryTimer = nil }
            }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        retryTimer = timer
    }

    private func handle(_ command: SwitcherCommand) {
        if case .open(let reverse) = command {
            if isOpen { step(reverse ? -1 : 1) } else { open(reverse: reverse) }
            return
        }
        guard isOpen else { return }
        switch command {
        case .open: break
        case .step(let d): step(d)
        case .row(let d): row(d)
        case .commit: commit(state.selectedID)
        case .cancel: close()
        case .search: state.searching = true
        case .type(let text):
            state.query += text
            queryChanged()
        case .backspace:
            if !state.query.isEmpty { state.query.removeLast() }
            queryChanged()
        }
    }

    // MARK: - Open / Close

    private func open(reverse: Bool) {
        generation += 1
        let gen = generation
        isOpen = true
        shown = false
        userMoved = false
        mouseMoved = false
        reverseAtOpen = reverse
        mouseAtOpen = NSEvent.mouseLocation
        state.query = ""
        state.searching = false
        state.thumbnails = [:]
        requested = []
        content = nil

        let screen = NSScreen.screens.first { NSMouseInRect(mouseAtOpen, $0.frame, false) } ?? NSScreen.main
        self.screen = screen
        panelFrame = screen?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)

        let windows = onScreenWindows()
        appOrder = []
        for w in windows where !appOrder.contains(w.pid) { appOrder.append(w.pid) }
        let others = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }
            .map(\.processIdentifier)
        for pid in others where !appOrder.contains(pid) { appOrder.append(pid) }
        for pid in Set(windows.map(\.pid)) { loadMeta(pid) }
        state.windows = windows
        relayout()
        selectDefault()

        minDelayPassed = false
        axReady = false
        thumbsReady = !Permissions.screenRecording
        // 素早い Option+Tab（Cmd+Tab と同じ）ではパネルを出さずに切り替える
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, gen == self.generation else { return }
            self.minDelayPassed = true
            self.maybeShow()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, gen == self.generation else { return }
            self.maybeShow(force: true)
        }

        let pids = appOrder
        axTask = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { Self.scanAX(pids) }.value
            guard let self, gen == self.generation, !Task.isCancelled else { return }
            self.merge(result)
            self.axReady = true
            self.maybeShow()
        }
        if Permissions.screenRecording { startCaptures(gen: gen) }
    }

    private func maybeShow(force: Bool = false) {
        guard isOpen, !shown, minDelayPassed, force || (axReady && thumbsReady) else { return }
        showPanel()
    }

    private func showPanel() {
        shown = true
        let p = ensurePanel()
        guard let canvas else { return }
        p.appearance = DockSettings.shared.appearanceMode.nsAppearance
        p.setFrame(panelFrame, display: false)
        p.ignoresMouseEvents = false
        canvas.layoutSubtreeIfNeeded()
        canvas.present(scale: screen?.backingScaleFactor ?? 2)
        p.orderFrontRegardless()
        withAnimation(.easeOut(duration: 0.18)) { state.visible = true }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { _ in
            MainActor.assumeIsolated { WindowSwitcher.shared.close() }
        }
    }

    func close() { close(animated: true) }

    private func close(animated: Bool) {
        guard isOpen else { return }
        isOpen = false
        generation += 1
        let gen = generation
        tap.deactivate()
        axTask?.cancel()
        thumbTask?.cancel()
        extraThumbTask?.cancel()
        content = nil
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        mouseMonitor = nil
        let finish = { [weak self] in
            // 消えている間に開き直したときは、新しい方の状態を消さない
            guard let self, gen == self.generation else { return }
            self.panel?.orderOut(nil)
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) {
                self.state.visible = false
                self.state.windows = []
                self.state.thumbnails = [:]
                self.state.icons = [:]
                self.state.appNames = [:]
                self.state.selectedID = nil
                self.state.query = ""
                self.state.searching = false
                self.state.targets = [:]
            }
        }
        guard shown, let canvas else { return finish() }
        shown = false
        panel?.ignoresMouseEvents = true
        if animated { withAnimation(.easeIn(duration: 0.12)) { state.visible = false } }
        canvas.dismiss(animated: animated, completion: finish)
    }

    func commit(_ id: CGWindowID?) {
        guard isOpen else { return }
        let target = state.windows.first { $0.id == id }
        // ウィンドウを前面に出すのを待たせないよう、決めたときはすぐ消す
        close(animated: false)
        guard let target else { return }
        if let app = NSRunningApplication(processIdentifier: target.pid), app.isHidden { app.unhide() }
        WindowService.shared.focus(target)
    }

    // パネルは中身に合わせた大きさで画面の中央に置く（最大で画面の幅 − 152、高さの 72%）
    private func relayout() {
        let items = state.items
        let pad = SwitcherLayout.panelPadding, top = SwitcherLayout.panelTop
        let maxContent = CGSize(width: panelFrame.width - 152 - pad * 2, height: panelFrame.height * 0.72 - top - pad)
        let frames = SwitcherLayout.compute(
            onScreen: items.filter(\.isOnScreen).map { ($0.id, $0.frame.size) },
            offScreen: items.filter { !$0.isOnScreen }.map { ($0.id, $0.frame.size) },
            maxSize: maxContent
        )
        let shelf = Set(items.filter { !$0.isOnScreen }.map(\.id))
        var union = frames.reduce(CGRect.null) { $0.union(SwitcherLayout.extent($1.value, shelf: shelf.contains($1.key))) }
        if union.isNull { union = CGRect(x: 0, y: 0, width: 330, height: 80) }
        let contentWidth = max(union.width, 200)
        let size = CGSize(width: contentWidth + pad * 2, height: union.height + top + pad)
        let rect = CGRect(
            x: (panelFrame.width - size.width) / 2, y: (panelFrame.height - size.height) / 2,
            width: size.width, height: size.height
        ).integral
        let dx = rect.minX + pad + (contentWidth - union.width) / 2 - union.minX
        let dy = rect.minY + pad - union.minY
        state.targets = frames.mapValues { $0.offsetBy(dx: dx, dy: dy).integral }
        state.panelRect = rect
    }

    // MARK: - Selection

    private func select(_ id: CGWindowID?) {
        guard state.selectedID != id else { return }
        state.selectedID = id
        if shown { canvas?.updateSelection() }
    }

    private func selectDefault() {
        let items = state.items
        guard !items.isEmpty else { select(nil); return }
        // 前面のアプリにウィンドウがない（デスクトップを選んでいる等）ときは先頭から選ぶ
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let first = items[0].pid == front && items.count > 1 ? 1 : 0
        select(reverseAtOpen ? items[items.count - 1].id : items[first].id)
    }

    private func step(_ delta: Int) {
        let items = state.items
        guard !items.isEmpty else { return }
        userMoved = true
        let i = items.firstIndex { $0.id == state.selectedID } ?? 0
        select(items[(i + delta % items.count + items.count) % items.count].id)
    }

    // 上下キーは、並んだ位置でその方向にある一番近い行の、横位置が近いカードへ移る
    private func row(_ delta: Int) {
        guard let current = state.selectedID, let from = state.targets[current] else { return step(delta) }
        var best: (id: CGWindowID, dy: CGFloat, dx: CGFloat)?
        for w in state.items where w.id != current {
            guard let r = state.targets[w.id] else { continue }
            let dy = delta < 0 ? r.minY - from.minY : from.minY - r.minY
            guard dy > 1 else { continue }
            let dx = abs(r.midX - from.midX)
            if let b = best, dy > b.dy + 1 || (abs(dy - b.dy) <= 1 && dx >= b.dx) { continue }
            best = (w.id, dy, dx)
        }
        guard let best else { return }
        userMoved = true
        select(best.id)
    }

    private func queryChanged() {
        withAnimation(.easeOut(duration: 0.25)) { relayout() }
        let items = state.items
        if !items.contains(where: { $0.id == state.selectedID }) { select(items.first?.id) }
        if shown { canvas?.sync() }
    }

    func hover(_ id: CGWindowID) {
        guard isOpen, state.selectedID != id else { return }
        // 開いた瞬間にカーソルの下にあったカードは選ばない（動かしてから反応させる）
        if !mouseMoved {
            let p = NSEvent.mouseLocation
            guard hypot(p.x - mouseAtOpen.x, p.y - mouseAtOpen.y) > 4 else { return }
            mouseMoved = true
        }
        userMoved = true
        select(id)
    }

    // MARK: - Window list

    // 画面上のウィンドウは前面から順に返るので、そのまま最近使った順として扱う
    private func onScreenWindows() -> [WindowInfo] {
        let own = getpid()
        guard let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return [] }
        var regular: [pid_t: Bool] = [:]
        var list: [WindowInfo] = []
        for d in raw {
            guard (d[kCGWindowLayer as String] as? Int) == 0,
                  let pid = d[kCGWindowOwnerPID as String] as? pid_t, pid != own,
                  let id = d[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = d[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds),
                  frame.width > 60, frame.height > 40,
                  (d[kCGWindowAlpha as String] as? Double ?? 1) > 0
            else { continue }
            let isRegular = regular[pid] ?? (NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular)
            regular[pid] = isRegular
            guard isRegular else { continue }
            list.append(WindowInfo(
                id: id, pid: pid, title: d[kCGWindowName as String] as? String ?? "", frame: frame,
                isMinimized: false, isOnScreen: true, thumbnail: nil
            ))
        }
        // タブ付きウィンドウの「タブの中身」側を除く（WindowService と同じ考え方）
        return list.filter { inner in
            !list.contains { outer in
                outer.id != inner.id && outer.pid == inner.pid && outer.title == inner.title
                    && outer.frame != inner.frame && outer.frame.contains(inner.frame)
            }
        }
    }

    private func loadMeta(_ pid: pid_t) {
        guard state.appNames[pid] == nil, let app = NSRunningApplication(processIdentifier: pid) else { return }
        state.appNames[pid] = app.localizedName ?? ""
        if let icon = app.icon { state.icons[pid] = icon }
    }

    // コントロールセンターの「起動中」に出すウィンドウ数にも使う
    nonisolated static func windowCounts(_ pids: [pid_t]) -> [pid_t: Int] {
        scanAX(pids).mapValues(\.count)
    }

    nonisolated private static func scanAX(_ pids: [pid_t]) -> [pid_t: [AXWindowEntry]] {
        func value<T>(_ e: AXUIElement, _ name: String) -> T? {
            var v: CFTypeRef?
            guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success else { return nil }
            return v as? T
        }
        func size(_ e: AXUIElement) -> CGSize {
            var v: CFTypeRef?
            var size = CGSize.zero
            guard AXUIElementCopyAttributeValue(e, kAXSizeAttribute as CFString, &v) == .success, let v,
                  CFGetTypeID(v) == AXValueGetTypeID()
            else { return .zero }
            AXValueGetValue(v as! AXValue, .cgSize, &size)
            return size
        }
        let lock = NSLock()
        var result: [pid_t: [AXWindowEntry]] = [:]
        DispatchQueue.concurrentPerform(iterations: pids.count) { i in
            let pid = pids[i]
            let app = AXUIElementCreateApplication(pid)
            // 応答しないアプリで待たされないよう短めにする
            AXUIElementSetMessagingTimeout(app, 0.3)
            guard let windows: [AXUIElement] = value(app, kAXWindowsAttribute) else { return }
            let entries = windows.compactMap { w -> AXWindowEntry? in
                AXUIElementSetMessagingTimeout(w, 0.3)
                var id: CGWindowID = 0
                guard let getWindow = axGetWindow, getWindow(w, &id) == .success, id != 0 else { return nil }
                let subrole: String? = value(w, kAXSubroleAttribute)
                return AXWindowEntry(
                    id: id, title: value(w, kAXTitleAttribute) ?? "",
                    minimized: value(w, kAXMinimizedAttribute) ?? false,
                    standard: subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole,
                    size: size(w)
                )
            }
            lock.withLock { result[pid] = entries }
        }
        return result
    }

    // AX の結果で、補助的な浮遊ウィンドウを除き、タイトルを補い、最小化・非表示のウィンドウを末尾に足す
    private func merge(_ ax: [pid_t: [AXWindowEntry]]) {
        var list = state.windows.compactMap { w -> WindowInfo? in
            guard let entries = ax[w.pid], !entries.isEmpty else { return w }
            guard let e = entries.first(where: { $0.id == w.id }) else { return nil }
            var w = w
            if w.title.isEmpty { w.title = e.title }
            return w
        }
        var present = Set(list.map(\.id))
        for minimizedPass in [true, false] {
            for pid in appOrder {
                let hidden = NSRunningApplication(processIdentifier: pid)?.isHidden ?? false
                for e in ax[pid] ?? [] where e.standard && !present.contains(e.id) {
                    guard minimizedPass ? (e.minimized && !hidden) : hidden else { continue }
                    list.append(WindowInfo(
                        id: e.id, pid: pid, title: e.title, frame: CGRect(origin: .zero, size: e.size),
                        isMinimized: e.minimized, isOnScreen: false, thumbnail: nil
                    ))
                    present.insert(e.id)
                    loadMeta(pid)
                }
            }
        }
        guard list != state.windows else { return }
        state.windows = list
        withAnimation(shown ? .easeOut(duration: 0.25) : nil) { relayout() }
        if !userMoved || !state.items.contains(where: { $0.id == state.selectedID }) { selectDefault() }
        if shown { canvas?.sync() }
        if content != nil {
            let gen = generation
            extraThumbTask = Task { [weak self] in await self?.captureMissing(gen: gen) }
        }
    }

    // MARK: - Thumbnails

    private func startCaptures(gen: Int) {
        thumbTask = Task { [weak self] in
            // 最小化ウィンドウも撮るため、画面外のウィンドウも含めて取る
            let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            guard let self, gen == self.generation, !Task.isCancelled else { return }
            self.content = content
            await self.captureMissing(gen: gen)
            guard gen == self.generation else { return }
            self.thumbsReady = true
            self.maybeShow()
        }
    }

    // まだ撮っていないウィンドウを、カードの大きさに合わせた解像度で撮る（非表示のアプリのウィンドウは撮れないので除く）
    private func captureMissing(gen: Int) async {
        guard let content else { return }
        let scale = screen?.backingScaleFactor ?? 2
        let byID = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
        var jobs: [(SCWindow, Int, Int)] = []
        for w in state.windows where !requested.contains(w.id) && (w.isOnScreen || w.isMinimized) {
            guard let window = byID[w.id], window.frame.width > 0, window.frame.height > 0 else { continue }
            requested.insert(w.id)
            let target = state.targets[w.id]?.width ?? window.frame.width * 0.3
            var width = max(target * scale, 64)
            var height = width * window.frame.height / window.frame.width
            let k = min(1, 1200 / max(width, height))
            width *= k
            height *= k
            jobs.append((window, max(Int(width.rounded()), 1), max(Int(height.rounded()), 1)))
        }
        guard !jobs.isEmpty else { return }
        await withTaskGroup(of: (CGWindowID, CGImage?).self) { group in
            for (window, width, height) in jobs {
                let filter = SCContentFilter(desktopIndependentWindow: window)
                let config = SCStreamConfiguration()
                config.width = width
                config.height = height
                config.showsCursor = false
                config.ignoreShadowsSingleWindow = true
                let id = window.windowID
                group.addTask {
                    (id, try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config))
                }
            }
            for await (id, image) in group {
                guard gen == generation, let image else { continue }
                state.thumbnails[id] = image
                if shown { canvas?.thumbnailArrived(id) }
            }
        }
    }

    private func ensurePanel() -> OverlayPanel {
        if let panel { return panel }
        let p = OverlayPanel(level: .popUpMenu)
        p.collectionBehavior.insert(.fullScreenAuxiliary)
        let canvas = SwitcherCanvasView(state: state)
        p.contentView = canvas
        self.canvas = canvas
        panel = p
        return p
    }
}
