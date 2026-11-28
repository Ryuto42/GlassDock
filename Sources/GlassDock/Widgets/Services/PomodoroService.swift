import AppKit
import SwiftUI

// MARK: - Pomodoro

@Observable
final class PomodoroService {
    enum Phase { case focus, rest }

    private(set) var phase: Phase = .focus
    private(set) var running = false
    private(set) var remaining: TimeInterval = DockSettings.shared.focusMinutes * 60
    private(set) var completed = 0

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var endDate: Date?

    var total: TimeInterval { (phase == .focus ? DockSettings.shared.focusMinutes : DockSettings.shared.breakMinutes) * 60 }
    var progress: Double { 1 - remaining / max(total, 1) }

    func toggle() { running ? pause() : start() }

    func start() {
        // 前のタイマーを残すと、一時停止しても裏で動き続ける
        timer?.invalidate()
        endDate = Date().addingTimeInterval(remaining)
        running = true
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func pause() {
        timer?.invalidate()
        timer = nil
        running = false
    }

    func reset() {
        pause()
        phase = .focus
        remaining = total
    }

    func skip() {
        let wasRunning = running
        pause()
        if phase == .focus { completed += 1 }
        phase = phase == .focus ? .rest : .focus
        remaining = total
        if wasRunning { start() }
    }

    private func tick() {
        guard let endDate else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        if remaining <= 0 {
            NSSound(named: "Glass")?.play()
            // skip は動作中なら次のフェーズを自動で開始する
            skip()
        }
    }

    var label: String {
        let s = Int(remaining.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
