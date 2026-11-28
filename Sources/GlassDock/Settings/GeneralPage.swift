import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct PlacementCard: View {
    @Environment(DockSettings.self) private var settings

    var body: some View {
        @Bindable var s = settings
        GlassCard(title: "配置") {
            OptionRow(title: "位置", selection: $s.position)
            RowDivider()
            OptionRow(title: "スタイル", selection: $s.layoutStyle)
            RowDivider()
            SwitchRow(title: "自動的に隠す", isOn: $s.autoHide)
            if s.autoHide {
                RowDivider()
                SwitchRow(title: HostSettings.pane("missionView") != nil ? "ウィンドウ一覧を開いている間は表示" : "MissionView を開いている間は表示",
                          isOn: $s.stayOpenInMissionView)
            }
            if HostSettings.pane("missionView") != nil {
                RowDivider()
                SettingsLink("ウィンドウ一覧の設定", pane: "missionView")
            }
        }
    }
}

// 外観・アイコン・配置をどのディスプレイ向けに編集するかを選ぶ
struct DisplayScopeCard: View {
    @Environment(SettingsRouter.self) private var router
    @Environment(DockSettings.self) private var settings

    private var displays: [(id: String, name: String)] {
        var list = NSScreen.screens.map { screen -> (String, String) in
            let id = DockPanelController.screenID(screen)
            return (id, DockSettings.displayName(id))
        }
        // 外しているディスプレイでも、専用の設定があれば選べるようにする
        for id in DockSettings.shared.customDisplays where !list.contains(where: { $0.0 == id }) {
            list.append((id, loc("%@（未接続）", DockSettings.displayName(id))))
        }
        return list.map { (id: $0.0, name: $0.1) }
    }

    // メニューの幅は一番長い項目で決まるため、長い名前は縮めて行からはみ出さないようにする
    private static func short(_ name: String) -> String {
        name.count > 32 ? String(name.prefix(31)) + "…" : name
    }

    var body: some View {
        @Bindable var r = router
        let custom = DockSettings.shared.customDisplays
        GlassCard(title: "対象のディスプレイ",
                  footer: router.displayID == nil
                    ? "専用の設定にしていないすべてのディスプレイに適用されます。"
                    : custom.contains(router.displayID!) ? "このディスプレイだけの設定を編集しています。" : "このディスプレイは共通の設定を使っています。") {
            Row(title: "設定するディスプレイ") {
                Picker("", selection: $r.displayID) {
                    Text("すべて（共通）").tag(String?.none)
                    ForEach(displays, id: \.id) { d in
                        Text(custom.contains(d.id) ? loc("%@（専用）", Self.short(d.name)) : Self.short(d.name)).tag(Optional(d.id))
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            if let id = router.displayID {
                RowDivider()
                SwitchRow(title: "このディスプレイ専用の設定を使う", isOn: Binding(
                    get: { custom.contains(id) },
                    set: { on in withAnimation(.smooth) { DockSettings.setCustom(on, display: id) } }
                ))
            }
        }
    }
}

// 起動時点の表示言語。変更後に別タブへ移っても「再起動して反映」を出し続けるためアプリ全体で持つ
let launchLanguage = AppLanguage.current

struct GeneralPage: View {
    @Environment(DockSettings.self) private var settings
    @Environment(SettingsRouter.self) private var router
    @Environment(DockModel.self) private var model
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var language = AppLanguage.current

    var body: some View {
        @Bindable var s = settings
        // 統合アプリでは表示言語がアプリ全体に効くため出さない
        if AppHost.isStandalone {
            GlassCard(title: "言語", footer: language != launchLanguage ? "表示言語を切り替えるには GlassDock の再起動が必要です。" : nil) {
                Row(title: "表示言語") {
                    Picker("", selection: $language) {
                        ForEach(AppLanguage.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .onChange(of: language) { _, l in l.apply() }
                }
                if language != launchLanguage {
                    RowDivider()
                    Row(title: "再起動して反映") { Button("GlassDock を再起動") { AppHost.relaunch() }.buttonStyle(.glass) }
                }
            }
        }
        GlassCard(title: "Dock の表示") {
            SwitchRow(title: "左端にコントロールセンターを表示", isOn: $s.showControlCenter)
                .onChange(of: s.showControlCenter) { model.rebuild() }
        }
        DisplayScopeCard()
        PlacementCard().environment(router.targetSettings)
        GlassCard(title: "動作") {
            OptionRow(title: "前面のアプリをクリックしたとき", selection: $s.activeClickAction)
            RowDivider()
            SwitchRow(title: "起動中のアプリを表示", isOn: $s.showRunningApps)
                .onChange(of: s.showRunningApps) { model.rebuild() }
            RowDivider()
            SwitchRow(title: "通知バッジを表示", isOn: $s.showBadges)
                .onChange(of: s.showBadges) { model.updateBadgeTimer() }
            RowDivider()
            SwitchRow(title: "起動中にアイコンを弾ませる", isOn: $s.launchBounce)
            RowDivider()
            SwitchRow(title: "Option+Tab でウィンドウを切り替え", isOn: $s.windowSwitcherEnabled)
            RowDivider()
            // 統合アプリではウィンドウ一覧の Option+Tab と取り合うので、片方だけが有効になることを示す
            if HostSettings.pane("missionView") != nil {
                SettingsLink("Option+Tab の切り替え方（ウィンドウ一覧と共通）", pane: "missionView")
                RowDivider()
            }
            FileViewerRow()
            RowDivider()
            SliderRow(title: "アニメーション速度", value: $s.animationSpeed, range: 0.5...2.0, format: "%.1f×", step: 0.1)
        }
        GlassCard(title: "macOS", footer: "標準 Dock の「自動的に隠す」を有効にして表示を遅らせます。オフにするか GlassDock を終了すると元の設定に戻ります。") {
            SwitchRow(title: "macOS の Dock を隠す", isOn: $s.hideSystemDock)
                .onChange(of: s.hideSystemDock) { _, v in SystemDock.setHidden(v) }
            if AppHost.isStandalone {
                RowDivider()
                SwitchRow(title: "ログイン時に起動", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, v in
                        do {
                            if v { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
            }
            RowDivider()
            Row(title: "サイズと見た目を macOS の Dock に合わせる") {
                Button("合わせる") { withAnimation(.smooth) { settings.matchSystemDock() } }
                    .buttonStyle(.glass)
            }
        }
        if let updater = AppHost.updater { UpdateCard(updates: updater) }
    }
}

struct UpdateCard: View {
    let updates: any AppUpdater

    private var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(short) (\(build))"
    }

    var body: some View {
        GlassCard(title: "アップデート", footer: updates.isConfigured
                  ? "新しいバージョンは GitHub のリリースから取得し、署名を検証してから適用します。"
                  : "このビルドにはアップデート用の署名鍵が含まれていないため、自動アップデートは無効です。") {
            Row(title: "バージョン") { Text(version).foregroundStyle(.secondary).monospacedDigit() }
            if updates.isConfigured {
                RowDivider()
                SwitchRow(title: "アップデートを自動的に確認", isOn: Binding(
                    get: { updates.automaticallyChecks },
                    set: { updates.automaticallyChecks = $0 }
                ))
                RowDivider()
                Row(title: "今すぐ確認") {
                    Button("アップデートを確認…") { updates.checkForUpdates() }.buttonStyle(.glass)
                }
            }
        }
    }
}
