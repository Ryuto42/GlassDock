import AppKit
import SwiftUI

// MARK: - Now Playing (Spotify / Music)

@Observable
final class NowPlayingService {
    enum Command { case playPause, next, previous }

    private(set) var title = ""
    private(set) var artist = ""
    private(set) var album = ""
    private(set) var isPlaying = false
    private(set) var player: String?
    private(set) var artwork: NSImage?
    private(set) var position: Double = 0
    private(set) var duration: Double = 0

    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var artworkKey = ""
    @ObservationIgnored private var progressTimer: Timer?
    @ObservationIgnored private var progressInFlight = false

    func setActive(_ on: Bool) {
        if on && !observers.isEmpty { return }
        let center = DistributedNotificationCenter.default()
        observers.forEach { center.removeObserver($0) }
        observers = []
        guard on else { return }
        for (name, app) in [("com.spotify.client.PlaybackStateChanged", "Spotify"), ("com.apple.Music.playerInfo", "Music")] {
            observers.append(center.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] note in
                let info = note.userInfo as? [String: Any] ?? [:]
                MainActor.assumeIsolated { self?.handle(info, app: app) }
            })
        }
        refresh()
    }

    private func handle(_ info: [String: Any], app: String) {
        let state = info["Player State"] as? String ?? ""
        if state == "Stopped" {
            if player == app { clear() }
            return
        }
        player = app
        title = info["Name"] as? String ?? title
        artist = info["Artist"] as? String ?? artist
        album = info["Album"] as? String ?? album
        isPlaying = state == "Playing"
        loadArtwork()
    }

    private func clear() {
        player = nil
        title = ""
        artist = ""
        album = ""
        isPlaying = false
        artwork = nil
        artworkKey = ""
    }

    func refresh() {
        for app in ["Spotify", "Music"] where isRunning(app) {
            let script = AppleScript.ifRunning(app, """
                if player state is stopped then return "stopped"
                return (player state as string) & "\\n" & name of current track & "\\n" & artist of current track & "\\n" & album of current track
            """)
            Task {
                guard let out = await AppleScript.run(script), out != "stopped" else { return }
                let parts = out.components(separatedBy: "\n")
                guard parts.count >= 4 else { return }
                if self.player == nil || parts[0] == "playing" {
                    self.player = app
                    self.isPlaying = parts[0] == "playing"
                    self.title = parts[1]
                    self.artist = parts[2]
                    self.album = parts[3]
                    self.loadArtwork()
                }
            }
        }
    }

    static func playerName(for bundleID: String?) -> String? {
        switch bundleID {
        case "com.spotify.client": "Spotify"
        case "com.apple.Music": "Music"
        default: nil
        }
    }

    // AppleScript に渡すアプリ名はこの2つだけに限る
    private static let allowedPlayers: Set<String> = ["Spotify", "Music"]

    // パネル表示中だけ再生位置を取りに行く
    func startProgress() {
        stopProgress()
        updateProgress()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.updateProgress() } }
        t.tolerance = 0.3
        RunLoop.main.add(t, forMode: .common)
        progressTimer = t
    }

    func stopProgress() {
        progressTimer?.invalidate()
        progressTimer = nil
    }

    private func updateProgress() {
        guard !progressInFlight, let app = player, Self.allowedPlayers.contains(app), isRunning(app) else { return }
        let script = AppleScript.ifRunning(app, "return (player position as string) & \"|\" & (duration of current track as string)")
        progressInFlight = true
        Task {
            defer { self.progressInFlight = false }
            guard let out = await AppleScript.run(script) else { return }
            let parts = out.replacingOccurrences(of: ",", with: ".").split(separator: "|").map { Double($0) ?? 0 }
            guard parts.count == 2 else { return }
            self.position = parts[0]
            self.duration = app == "Spotify" ? parts[1] / 1000 : parts[1]
        }
    }

    func seek(to seconds: Double) {
        guard let app = player, Self.allowedPlayers.contains(app), seconds.isFinite else { return }
        position = seconds
        // 指数表記（1.0e-05 など）にならないよう、小数点以下を固定した形で渡す
        let value = String(format: "%.2f", max(seconds, 0))
        Task { _ = await AppleScript.run(AppleScript.ifRunning(app, "set player position to \(value)")) }
    }

    func send(_ command: Command, app target: String? = nil) {
        guard let app = target ?? player ?? ["Spotify", "Music"].first(where: isRunning),
              Self.allowedPlayers.contains(app) else { return }
        let verb = switch command {
        case .playPause: "playpause"
        case .next: "next track"
        case .previous: "previous track"
        }
        Task {
            _ = await AppleScript.run(AppleScript.ifRunning(app, verb))
            try? await Task.sleep(for: .milliseconds(300))
            self.refresh()
            self.updateProgress()
        }
    }

    func openPlayer() {
        guard let app = player else { return }
        let id = app == "Spotify" ? "com.spotify.client" : "com.apple.Music"
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    private func isRunning(_ app: String) -> Bool {
        let id = app == "Spotify" ? "com.spotify.client" : "com.apple.Music"
        return !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty
    }

    private func loadArtwork() {
        let key = "\(player ?? "")|\(title)|\(album)"
        guard key != artworkKey, let player, isRunning(player) else { return }
        artworkKey = key
        if player == "Spotify" {
            Task {
                guard let str = await AppleScript.run(AppleScript.ifRunning("Spotify", "return artwork url of current track")),
                      let url = URL(string: str), url.scheme == "https",
                      let host = url.host, host == "scdn.co" || host.hasSuffix(".scdn.co") || host.hasSuffix(".spotifycdn.com"),
                      let (data, _) = try? await URLSession.shared.data(from: url), data.count < 5_000_000
                else {
                    // 取れなかったときに前の曲のジャケットを残さない
                    if self.artworkKey == key { self.artwork = nil }
                    return
                }
                if self.artworkKey == key { self.artwork = NSImage(data: data) }
            }
        } else {
            Task {
                let data = await AppleScript.data(AppleScript.ifRunning("Music", "return raw data of artwork 1 of current track"))
                if self.artworkKey == key { self.artwork = data.flatMap(NSImage.init(data:)) }
            }
        }
    }
}
