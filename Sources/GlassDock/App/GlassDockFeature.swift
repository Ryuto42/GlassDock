import AppKit
import ApplicationServices

// Dock・ウィジェット・プレビュー・ウィンドウ切替などの本体機能。統合アプリ（Shoji）からも使う。
// ステータスバー項目・アップデート・二重起動防止などアプリ全体に関わるものは単体アプリ側で足す
@MainActor
public final class GlassDockFeature: NSObject {
    private var started = false
    private var observingMissionView = false
    private var missionViewObservers: [NSObjectProtocol] = []

    public override init() {
        super.init()
    }

    public func start() {
        guard !started else { return }
        started = true
        // 応答しないアプリがあっても AX の問い合わせで長く止まらないよう、待ち時間の既定（約 6 秒）を短くする
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)

        let settings = DockSettings.shared
        if settings.hideSystemDock { SystemDock.setHidden(true) }
        // 前回クラッシュなどで元に戻せなかった場合は、ここで標準 Dock を戻す
        if !settings.hideSystemDock, SystemDock.hasSavedState { SystemDock.setHidden(false) }

        DockModel.shared.resume()
        DockPanelController.shared.start()
        observeMissionView()
        WindowSwitcher.shared.start()

        if !Permissions.allGranted {
            SettingsWindowController.shared.show(tab: .permissions)
        }
    }

    // restoreSystemDock が false なら標準 Dock を隠したままにする。戻すと Dock が再起動し、
    // macOS が最小化中のウィンドウをすべて元に戻してしまうため、次にまた隠すつもりのときは戻さない
    // 統合アプリでは、単体版に譲るときにも呼ぶ。もう一度 start() すれば動き直す
    public func stop(restoreSystemDock: Bool = true) {
        guard started else { return }
        started = false
        if restoreSystemDock, SystemDock.hasSavedState { SystemDock.setHidden(false) }
        WindowSwitcher.shared.stop()
        DockPanelController.shared.stop()
        DockModel.shared.suspend()
        missionViewObservers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        missionViewObservers = []
        observingMissionView = false
        DockVisibility.heldOpen = false
        SettingsWindowController.shared.close()
    }

    // 隠していた標準 Dock を元に戻す（機能を動かしていないとき、安全モードなどから呼ぶ）
    public static func restoreSystemDock() {
        if SystemDock.hasSavedState { SystemDock.setHidden(false) }
    }

    public func menuItems() -> [NSMenuItem] {
        [
            item(loc("設定…"), #selector(openSettings), key: ","),
            item(loc("ウィジェットを追加…"), #selector(openWidgets)),
            item(loc("Dock を表示/隠す"), #selector(toggleAutoHide)),
        ]
    }

    @objc public func openSettings() { SettingsWindowController.shared.show() }

    // GlassDock のタブ名（general など）か、HostSettings に足したページの id を開く
    public func openSettingsPane(_ id: String) { SettingsWindowController.shared.show(pane: id) }

    // 統合アプリで、Option+Tab をほかの機能と取り合わないよう切り替えるための口
    public var windowSwitcherEnabled: Bool {
        get { DockSettings.shared.windowSwitcherEnabled }
        set { if DockSettings.shared.windowSwitcherEnabled != newValue { DockSettings.shared.windowSwitcherEnabled = newValue } }
    }

    // windowSwitcherEnabled が設定画面などで変わるたびに呼ぶ
    public func observeWindowSwitcher(_ handler: @escaping @MainActor (Bool) -> Void) {
        withObservationTracking {
            _ = DockSettings.shared.windowSwitcherEnabled
        } onChange: {
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    handler(DockSettings.shared.windowSwitcherEnabled)
                    self?.observeWindowSwitcher(handler)
                }
            }
        }
    }

    @objc private func openWidgets() { SettingsWindowController.shared.show(tab: .widgets) }

    // 専用の設定にしたディスプレイの Dock もそろえて切り替える
    @objc private func toggleAutoHide() {
        let on = !DockSettings.shared.autoHide
        DockSettings.allInstances.forEach { $0.autoHide = on }
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    // 純正の Mission Control と同じく、MissionView が開いている間は Dock を画面の下に出しておく
    private func observeMissionView() {
        guard !observingMissionView else { return }
        observingMissionView = true
        let center = DistributedNotificationCenter.default()
        missionViewObservers.append(center.addObserver(forName: .init("com.ryuto.MissionView.didOpen"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                DockVisibility.heldOpen = true
                DockPanelController.shared.contexts
                    .filter { $0.settings.stayOpenInMissionView }
                    .forEach { $0.visibility.reveal() }
            }
        })
        missionViewObservers.append(center.addObserver(forName: .init("com.ryuto.MissionView.didClose"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                DockVisibility.heldOpen = false
                DockPanelController.shared.scheduleHideAll()
            }
        })
    }
}

// 単体アプリとして動くときだけ使うもの。統合アプリに組み込まれたときは既定値のまま
package enum AppHost {
    // 表示言語・ログイン時に起動・終了など、ホストのアプリ全体に効く項目を出すかどうか
    package static var isStandalone = false
    package static var updater: (any AppUpdater)?

    // 統合アプリでは、そのアプリごと再起動する
    static func relaunch() {
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        // パスはシェル文字列に埋め込まず、引数（$0）として渡す。終了処理が長引いても開き直せるよう、自分が終わるのを待つ
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.1; done; /usr/bin/open \"$0\"", path, String(getpid())]
        try? p.run()
        NSApp.terminate(nil)
    }
}

package protocol AppUpdater: AnyObject {
    var isConfigured: Bool { get }
    var automaticallyChecks: Bool { get set }
    func checkForUpdates()
}
