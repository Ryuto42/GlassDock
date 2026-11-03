import AppKit
import ApplicationServices

// Dock・ウィンドウ一覧・タブなど、ほかの機能（Shoji に組み込んだ MissionView など）とも共有するウィンドウの情報
public nonisolated enum SharedWindows {
    // AX の kAXWindows のうち、ユーザーが開いた本物のウィンドウの ID。
    // Brave のダウンロードや権限のポップアップなど、layer 0 の別ウィンドウとして出る補助ウィンドウ（AXUnknown・
    // AXFloatingWindow・AXSystemDialog など）は除く。最小化中のプレビュー.app などは AXDialog になるため残す。
    // AX が取れない（権限がない・応答しない）ときは nil。メインスレッド以外からも呼べる
    public static func userWindowIDs(pid: pid_t) -> Set<CGWindowID>? {
        guard let axGetWindow, AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return nil }
        var ids = Set<CGWindowID>()
        for w in windows where isUserWindow(subrole: w.attribute(kAXSubroleAttribute)) {
            var id: CGWindowID = 0
            if axGetWindow(w, &id) == .success, id != 0 { ids.insert(id) }
        }
        return ids
    }

    // サブロールが読めない（応答が遅い・古いアプリ）ものは、本物のウィンドウを落とさないよう残す
    static func isUserWindow(subrole: String?) -> Bool {
        subrole == nil || subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole
    }

    // 最小化した時刻（Date.timeIntervalSinceReferenceDate）。元に戻したり閉じたりしたものは含まない
    public static var minimizedTimes: [CGWindowID: TimeInterval] {
        MinimizeTracker.minimizedTimes()
    }

    // 分割表示で組になっているウィンドウ（左・上から順）。Shoji で ShelfTabs・MissionView から教えてもらう
    @MainActor public static var splitSets: (() -> [[(pid: pid_t, windowID: CGWindowID)]])?

    // ウィンドウを最小化した（true）・元に戻した（false）ときに呼ぶ
    @MainActor public static var onMinimizeChange: ((pid_t, CGWindowID, Bool) -> Void)?

    // 最後に最小化され、まだ最小化中のウィンドウ
    public static var lastMinimized: (pid: pid_t, windowID: CGWindowID)? {
        MinimizeTracker.lastMinimized()
    }

    // Dock のプレビューで撮ったウィンドウの画像を、ほかの機能でも使い回す
    @MainActor public static func cachedThumbnail(_ id: CGWindowID) -> CGImage? {
        WindowService.shared.cachedThumbnail(id)
    }

    @MainActor public static func storeThumbnail(_ image: CGImage, for id: CGWindowID) {
        WindowService.shared.storeThumbnail(image, for: id)
    }
}
