import QuickLookThumbnailing
import SwiftUI

// MARK: - Music app hover

struct MusicPanel: View {
    let item: DockItem
    @Environment(DockModel.self) private var model
    @State private var scrub: Double?

    var body: some View {
        let media = WidgetHub.shared.media
        let appName = NowPlayingService.playerName(for: item.bundleID)
        let active = appName != nil && media.player == appName
        let position = scrub ?? media.position
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 11) {
                ZStack {
                    if active, let art = media.artwork {
                        Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Image(systemName: "music.note")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 60, height: 60)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(.primary.opacity(0.08)))
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .shadow(color: .black.opacity(0.2), radius: 5, y: 2)
                .scaleEffect(active && media.isPlaying ? 1 : 0.95)
                .animation(.spring(duration: 0.4, bounce: 0.35), value: media.isPlaying)

                VStack(alignment: .leading, spacing: 3) {
                    Text(active && !media.title.isEmpty ? media.title : loc("再生していません"))
                        .font(.system(size: 14, weight: .bold))
                        .lineLimit(1)
                    if active {
                        Text(media.artist).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                        Text(media.album).font(.system(size: 11)).foregroundStyle(.secondary.opacity(0.8)).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }

            VStack(spacing: 3) {
                ProgressTrack(value: active && media.duration > 0 && position.isFinite ? position / media.duration : 0) { fraction, done in
                    guard active, media.duration > 0 else { return }
                    scrub = fraction * media.duration
                    if done, let s = scrub {
                        media.seek(to: s)
                        scrub = nil
                    }
                }
                HStack {
                    Text(active ? Self.time(position) : "0:00")
                    Spacer()
                    Text(active ? Self.time(media.duration) : "0:00")
                }
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 0) {
                Image(nsImage: model.icon(for: item))
                    .resizable()
                    .frame(width: 22, height: 22)
                    .onTapGesture { open() }
                Spacer()
                HStack(spacing: 15) {
                    PlayerButton(symbol: "backward.fill", size: 14) { media.send(.previous, app: appName) }
                    // 別のプレーヤーが再生中のときに、そちらを動かさないようにする
                    PlayerButton(symbol: "gobackward.10", size: 16) { if active { media.seek(to: max(position - 10, 0)) } }
                    PlayerButton(symbol: active && media.isPlaying ? "pause.fill" : "play.fill", size: 21) {
                        media.send(.playPause, app: appName)
                    }
                    .frame(width: 22)
                    PlayerButton(symbol: "goforward.10", size: 16) { if active { media.seek(to: min(position + 10, media.duration)) } }
                    PlayerButton(symbol: "forward.fill", size: 14) { media.send(.next, app: appName) }
                }
                Spacer()
                PlayerButton(symbol: "quote.bubble", size: 13) { open() }
            }
        }
        .frame(width: 260)
        // ボタン以外の空いている場所をクリックしたらアプリを開く
        .contentShape(Rectangle())
        .onTapGesture { open() }
    }

    private func open() {
        PreviewController.shared.hide(animated: true)
        if let url = item.url { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
    }

    static func time(_ s: Double) -> String {
        guard s.isFinite else { return "0:00" }
        let t = Int(max(s, 0).rounded())
        if t >= 3600 { return String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) }
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}

struct PlayerButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void
    @State private var hovering = false
    @State private var pressed = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(hovering ? .primary : .secondary)
            .scaleEffect(pressed ? 0.85 : hovering ? 1.08 : 1)
            .contentTransition(.symbolEffect(.replace))
            .contentShape(Rectangle().inset(by: -6))
            .onHover { h in withAnimation(.spring(duration: 0.2)) { hovering = h } }
            .onTapGesture {
                withAnimation(.spring(duration: 0.12)) { pressed = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    withAnimation(.spring(duration: 0.25, bounce: 0.5)) { pressed = false }
                }
                action()
            }
    }
}

struct ProgressTrack: View {
    let value: Double
    let onScrub: (Double, Bool) -> Void
    @State private var hovering = false

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.18))
                Capsule().fill(.primary.opacity(0.9))
                    .frame(width: max(geo.size.width * min(max(value, 0), 1), hovering ? 8 : 6))
            }
            .frame(height: hovering ? 6 : 4)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { onScrub(min(max($0.location.x / width, 0), 1), false) }
                    .onEnded { onScrub(min(max($0.location.x / width, 0), 1), true) }
            )
            .onHover { h in withAnimation(.spring(duration: 0.2)) { hovering = h } }
        }
        .frame(height: 10)
    }
}
