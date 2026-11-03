import AppKit
import GlassDockKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let feature = GlassDockFeature()
    private var statusItem: NSStatusItem?
    private var signalSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 二重に起動すると、あとから終了した方が標準 Dock を元に戻してしまうため、先に動いている方に任せて終わる
        let me = ProcessInfo.processInfo.processIdentifier
        if NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .contains(where: { $0.processIdentifier != me }) {
            exit(0)
        }
        AppHost.isStandalone = true
        AppHost.updater = UpdateController.shared

        feature.start()
        setupStatusItem()
        UpdateController.shared.start()

        // kill などで終了されたときも標準 Dock の設定を戻す
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        signalSource = source
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Shoji が動いていて標準 Dock を隠す設定なら、終了後は Shoji が Dock を引き継ぐので戻さない
        // （戻すと Dock が再起動し、最小化中のウィンドウがすべて開いてしまう）
        let shojiTakesOver = !NSRunningApplication.runningApplications(withBundleIdentifier: "com.ryuto.Shoji").isEmpty
            && UserDefaults.standard.persistentDomain(forName: "com.ryuto.Shoji")?["hideSystemDock"] as? Bool == true
        feature.stop(restoreSystemDock: !shojiTakesOver)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        feature.openSettings()
        return false
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: "GlassDock")
        let menu = NSMenu()
        feature.menuItems().forEach(menu.addItem)
        menu.addItem(.separator())
        if UpdateController.isConfigured {
            menu.addItem(withTitle: loc("アップデートを確認…"), action: #selector(checkForUpdates), keyEquivalent: "").target = self
        }
        menu.addItem(withTitle: loc("GlassDock について"), action: #selector(showAbout), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: loc("GlassDock を終了"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc private func checkForUpdates() { UpdateController.shared.checkForUpdates() }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(
                string: loc("Liquid Glass のカスタム Dock") + "\nhttps://github.com/Ryuto42/GlassDock\nGPL-3.0",
                attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]
            ),
        ])
    }
}
