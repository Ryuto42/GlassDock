import AppKit

// 画面のスリープや画面ロックの間は定期処理を止めたいので、その状態を共有する
@MainActor
final class SystemActivity {
    static let shared = SystemActivity()

    private(set) var isActive = true
    private var handlers: [(Bool) -> Void] = []
    private var asleep = false
    private var locked = false

    private init() {
        let center = NSWorkspace.shared.notificationCenter
        let events: [(Notification.Name, Bool)] = [
            (NSWorkspace.screensDidSleepNotification, true),
            (NSWorkspace.screensDidWakeNotification, false),
            (NSWorkspace.sessionDidResignActiveNotification, true),
            (NSWorkspace.sessionDidBecomeActiveNotification, false),
        ]
        for (name, idle) in events {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    let me = SystemActivity.shared
                    if name == NSWorkspace.screensDidSleepNotification || name == NSWorkspace.screensDidWakeNotification {
                        me.asleep = idle
                    } else {
                        me.locked = idle
                    }
                    me.update()
                }
            }
        }
    }

    // 状態が変わったときに呼ばれる。引数は変更後の isActive
    func onChange(_ handler: @escaping (Bool) -> Void) {
        handlers.append(handler)
    }

    private func update() {
        let now = !asleep && !locked
        guard now != isActive else { return }
        isActive = now
        for handler in handlers { handler(now) }
    }
}
