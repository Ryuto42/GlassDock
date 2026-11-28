import AppKit
import SwiftUI

// Dock に置かれているウィジェットの分だけサービスを動かす
@MainActor
final class WidgetHub {
    static let shared = WidgetHub()

    let weather = WeatherService()
    let calendar = CalendarService()
    let media = NowPlayingService()
    let system = SystemStatsService()
    let battery = BatteryService()
    let volume = VolumeService()
    let pomodoro = PomodoroService()
    let clipboard = ClipboardService()
    let notes = QuickNoteStore()
    let colors = ColorPickerService()
    let gpu = GPUService()
    let processes = ProcessMonitor()
    let peripherals = PeripheralBatteryService()
    let health = HealthService()

    // nil は未適用（起動直後・止めたあと）。ウィジェットが 0 個でも一度は適用して、常に動かすものを動かす
    private var active: Set<WidgetKind>?
    private var dockVisible = true

    private init() {
        SystemActivity.shared.onChange { _ in WidgetHub.shared.applyPolling() }
    }

    func update(_ kinds: Set<WidgetKind>) {
        guard kinds != active else { return }
        active = kinds
        weather.setActive(kinds.contains(.weather) || kinds.contains(.weatherCompact))
        calendar.setActive(events: kinds.contains(.calendar) || kinds.contains(.agenda), reminders: kinds.contains(.reminders))
        // 音楽アプリのホバー表示でも使うので常に動かす（通知を受けるだけで軽い）
        media.setActive(true)
        let overview = kinds.contains(.overview)
        battery.setActive(overview || kinds.contains(.battery) || kinds.contains(.health))
        health.setActive(overview || kinds.contains(.health))
        volume.setActive(kinds.contains(.volume))
        if !kinds.contains(.pomodoro) { pomodoro.reset() }
        // クリップボード履歴は隠れている間のコピーも記録する必要があるため、表示状態に関係なく動かす
        clipboard.setActive(kinds.contains(.clipboard))
        applyPolling()
    }

    // 統合アプリで機能を止めるときに、すべてのサービスを止める
    func suspend() {
        weather.setActive(false)
        calendar.setActive(events: false, reminders: false)
        media.setActive(false)
        battery.setActive(false)
        health.setActive(false)
        volume.setActive(false)
        clipboard.setActive(false)
        pomodoro.reset()
        setDockVisible(false)
        active = nil
    }

    // Dock が「自動的に隠す」で隠れている間はウィジェットが見えないので、定期的に取得する処理を止める
    func setDockVisible(_ visible: Bool) {
        guard visible != dockVisible else { return }
        dockVisible = visible
        applyPolling()
    }

    private func applyPolling() {
        let k = active ?? []
        let on = dockVisible && SystemActivity.shared.isActive
        let overview = k.contains(.overview)
        system.setActive(on && (overview || !k.isDisjoint(with: [.systemMonitor, .network, .storage, .memory, .health])))
        gpu.setActive(on && (overview || k.contains(.gpu)))
        processes.setActive(on && (overview || k.contains(.processes) || k.contains(.health)))
        peripherals.setActive(on && (overview || k.contains(.peripherals)))
    }

    func primaryAction(_ kind: WidgetKind) {
        func open(_ path: String) { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
        func settings(_ id: String) {
            if let url = URL(string: "x-apple.systempreferences:\(id)") { NSWorkspace.shared.open(url) }
        }
        switch kind {
        case .analogClock, .digitalClock, .worldClock, .dayProgress:
            if FileManager.default.fileExists(atPath: "/System/Applications/Clock.app") {
                open("/System/Applications/Clock.app")
            } else {
                open("/System/Applications/Calendar.app")
            }
        case .calendar, .agenda: open("/System/Applications/Calendar.app")
        case .reminders: open("/System/Applications/Reminders.app")
        case .weather, .weatherCompact: open("/System/Applications/Weather.app")
        case .nowPlaying: media.send(.playPause)
        case .volume: volume.toggleMute()
        case .systemMonitor, .network, .gpu, .memory, .processes, .health, .overview:
            open("/System/Applications/Utilities/Activity Monitor.app")
        case .peripherals: settings("com.apple.BluetoothSettings")
        case .battery: settings("com.apple.Battery-Settings.extension")
        case .storage: settings("com.apple.settings.Storage")
        case .pomodoro: pomodoro.toggle()
        case .quickNote, .clipboard: break
        case .colorPicker: colors.pick()
        }
    }
}
