import AppKit
import ApplicationServices

// ウィンドウ数と、すべて最小化されているかを、ポーリングせずに AX の通知で追跡する
@MainActor
final class MinimizeTracker {
    static let shared = MinimizeTracker()

    private var observers: [pid_t: AXObserver] = [:]
    // Chromium 系など AX の応答が遅いアプリでメインスレッドを止めないよう、数え直しは別のキューで行う
    private let queue = DispatchQueue(label: "GlassDock.MinimizeTracker", qos: .utility)
    private var inFlight: Set<pid_t> = []
    private var dirty: Set<pid_t> = []
    private let notifications = [
        kAXWindowMiniaturizedNotification,
        kAXWindowDeminiaturizedNotification,
        kAXWindowCreatedNotification,
        kAXFocusedWindowChangedNotification,
        kAXWindowResizedNotification,
        kAXWindowMovedNotification,
    ]

    func sync(_ apps: [NSRunningApplication]) {
        guard AXIsProcessTrusted() else { return }
        lastApps = apps
        let pids = Set(apps.map(\.processIdentifier))
        for pid in observers.keys where !pids.contains(pid) {
            if let obs = observers.removeValue(forKey: pid) {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
            }
            DockModel.shared.setMinimized(pid, false)
            DockModel.shared.setWindowCount(pid, 0)
            Self.forgetMinimized(pid: pid, keeping: [], force: true)
        }
        for pid in pids where observers[pid] == nil {
            var obs: AXObserver?
            guard AXObserverCreate(pid, { _, element, notification, refcon in
                let owner = pid_t(Int(bitPattern: refcon))
                MainActor.assumeIsolated {
                    let name = notification as String
                    if name == kAXWindowResizedNotification {
                        WindowFitter.shared.windowResized(element)
                        return
                    }
                    if name == kAXWindowMovedNotification {
                        WindowFitter.shared.windowMoved(element)
                        return
                    }
                    if name == kAXWindowCreatedNotification { WindowFitter.shared.windowChanged(element) }
                    if name == kAXWindowMiniaturizedNotification || name == kAXWindowDeminiaturizedNotification {
                        MinimizeTracker.noteMinimized(element, owner: owner, name == kAXWindowMiniaturizedNotification)
                    }
                    // 破棄されたウィンドウからは pid が取れないため、登録時の pid を使う
                    if name == kAXUIElementDestroyedNotification {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { MinimizeTracker.shared.refresh(owner) }
                    } else {
                        var pid: pid_t = 0
                        AXUIElementGetPid(element, &pid)
                        let target = pid == 0 ? owner : pid
                        MinimizeTracker.shared.refresh(target)
                        // 最小化・元に戻すの直後は、ウィンドウの状態がまだ切り替わっていないことがあるので、少し後にもう一度確かめる
                        if name == kAXWindowMiniaturizedNotification || name == kAXWindowDeminiaturizedNotification {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MinimizeTracker.shared.refresh(target) }
                        }
                    }
                }
            }, &obs) == .success, let obs else { continue }
            let app = AXUIElementCreateApplication(pid)
            let refcon = UnsafeMutableRawPointer(bitPattern: Int(pid))
            // 起動直後のアプリ（Discord など）は AX の準備ができておらず登録に失敗する。そのままだと最小化に気づけないので、少し待って登録し直す
            let failed = notifications.contains {
                let r = AXObserverAddNotification(obs, app, $0 as CFString, refcon)
                return r != .success && r != .notificationAlreadyRegistered
            }
            if failed {
                let tries = retries[pid, default: 0]
                if tries < 30 {
                    retries[pid] = tries + 1
                    if !retryScheduled {
                        retryScheduled = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                            let tracker = MinimizeTracker.shared
                            tracker.retryScheduled = false
                            tracker.sync(tracker.lastApps)
                        }
                    }
                    continue
                }
            }
            retries[pid] = nil
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
            observers[pid] = obs
            refresh(pid)
        }
    }
    private var retries: [pid_t: Int] = [:]
    private var retryScheduled = false
    private var lastApps: [NSRunningApplication] = []

    // 通知が続けて届いても、同じアプリの数え直しは1つずつ行い、途中で届いた分は終わってからもう一度だけ行う
    func refresh(_ pid: pid_t) {
        guard !inFlight.contains(pid) else {
            dirty.insert(pid)
            return
        }
        inFlight.insert(pid)
        nonisolated(unsafe) let observer = observers[pid]
        queue.async {
            let result = Self.scan(pid: pid, observer: observer)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { MinimizeTracker.shared.apply(pid, result) }
            }
        }
    }

    private func apply(_ pid: pid_t, _ result: Scan) {
        inFlight.remove(pid)
        // 数えている間にアプリが終了していたら反映しない
        guard observers[pid] != nil else { return }
        for (window, frame) in result.windows { WindowFitter.shared.noteFrameIfUnknown(window, frame: frame) }
        // 通知を取りこぼしても、元に戻した・閉じたウィンドウを最小化の記録に残さない
        if let ids = result.minimizedIDs { Self.forgetMinimized(pid: pid, keeping: ids) }
        DockModel.shared.setMinimized(pid, result.allMinimized)
        DockModel.shared.setWindowCount(pid, result.count)
        if dirty.remove(pid) != nil { refresh(pid) }
    }

    nonisolated struct Scan: @unchecked Sendable {
        var windows: [(AXUIElement, CGRect)] = []
        var allMinimized = false
        var count = 0
        // いま最小化中のウィンドウ。ID が取れないものがあったときは nil
        var minimizedIDs: Set<CGWindowID>? = []
    }

    nonisolated private static func scan(pid: pid_t, observer: AXObserver?) -> Scan {
        let app = AXUIElementCreateApplication(pid)
        // プレビューなどは最小化中のウィンドウが AXDialog になるため、それも数える
        let windows: [AXUIElement] = (app.attribute(kAXWindowsAttribute) ?? []).filter {
            let subrole: String? = $0.attribute(kAXSubroleAttribute)
            return subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole
        }
        // 閉じたときにも気づけるよう、各ウィンドウの破棄通知を登録する（登録済みならエラーが返るだけ）
        if let observer {
            let refcon = UnsafeMutableRawPointer(bitPattern: Int(pid))
            for w in windows { AXObserverAddNotification(observer, w, kAXUIElementDestroyedNotification as CFString, refcon) }
        }
        var result = Scan()
        var minimized = 0
        var keys = Set<String>()
        for w in windows {
            var pos = CGPoint.zero, size = CGSize.zero
            if let p: AXValue = w.attribute(kAXPositionAttribute) { AXValueGetValue(p, .cgPoint, &pos) }
            if let s: AXValue = w.attribute(kAXSizeAttribute) { AXValueGetValue(s, .cgSize, &size) }
            if (w.attribute(kAXMinimizedAttribute) as Bool?) ?? false {
                minimized += 1
                var id: CGWindowID = 0
                if let axGetWindow, axGetWindow(w, &id) == .success, id != 0 { result.minimizedIDs?.insert(id) } else { result.minimizedIDs = nil }
            }
            result.windows.append((w, CGRect(origin: pos, size: size)))
            // タブはそれぞれ別のウィンドウとして返ってくるため、位置と大きさが同じものは1枚として数える
            keys.insert("\(Int(pos.x)),\(Int(pos.y)),\(Int(size.width)),\(Int(size.height))")
        }
        result.allMinimized = minimized > 0 && minimized == windows.count
        result.count = keys.count
        return result
    }

    // MARK: - 最小化した順番

    nonisolated private struct Minimized {
        let pid: pid_t
        let time: TimeInterval
    }

    nonisolated private static let minimizedLock = NSLock()
    // Shoji を再起動・更新しても順番を失わないよう保存しておく。終了したアプリのものは読み込まない
    nonisolated(unsafe) private static var minimized: [CGWindowID: Minimized] = {
        let saved = UserDefaults.standard.dictionary(forKey: savedKey) as? [String: [Double]] ?? [:]
        let running = Set(NSWorkspace.shared.runningApplications.map(\.processIdentifier))
        var result: [CGWindowID: Minimized] = [:]
        for (key, v) in saved {
            guard let id = CGWindowID(key), v.count == 2, running.contains(pid_t(v[0])) else { continue }
            result[id] = Minimized(pid: pid_t(v[0]), time: v[1])
        }
        return result
    }()
    nonisolated private static let savedKey = "minimizedWindows"

    // minimizedLock の中で呼ぶ
    nonisolated private static func save() {
        let value = Dictionary(uniqueKeysWithValues: minimized.map { (String($0.key), [Double($0.value.pid), $0.value.time]) })
        UserDefaults.standard.set(value, forKey: savedKey)
    }

    private static func noteMinimized(_ element: AXUIElement, owner: pid_t, _ on: Bool) {
        var id: CGWindowID = 0
        guard let axGetWindow, axGetWindow(element, &id) == .success, id != 0 else { return }
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        let now = Date.timeIntervalSinceReferenceDate
        minimizedLock.withLock {
            minimized[id] = on ? Minimized(pid: pid == 0 ? owner : pid, time: now) : nil
            save()
        }
        SharedWindows.onMinimizeChange?(pid == 0 ? owner : pid, id, on)
    }

    // 通知の直後は AX の最小化状態がまだ切り替わっていないことがあるため、記録したばかりのものは消さない
    private static func forgetMinimized(pid: pid_t, keeping ids: Set<CGWindowID>, force: Bool = false) {
        let recent = force ? .infinity : Date.timeIntervalSinceReferenceDate - 1.5
        minimizedLock.withLock {
            let stale = minimized.filter { $0.value.pid == pid && !ids.contains($0.key) && $0.value.time < recent }
            guard !stale.isEmpty else { return }
            for id in stale.keys { minimized[id] = nil }
            save()
        }
    }

    nonisolated static func minimizedTimes() -> [CGWindowID: TimeInterval] {
        minimizedLock.withLock { minimized.mapValues(\.time) }
    }

    nonisolated static func lastMinimized() -> (pid: pid_t, windowID: CGWindowID)? {
        minimizedLock.withLock {
            minimized.max { $0.value.time < $1.value.time }.map { ($0.value.pid, $0.key) }
        }
    }
}
