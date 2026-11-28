import CoreAudio
import QuickLookThumbnailing
import SwiftUI

// MARK: - Shared parts

struct PanelHeader: View {
    let icon: NSImage?
    let title: String
    var subtitle: String?

    var body: some View {
        HStack(spacing: 10) {
            if let icon {
                Image(nsImage: icon).resizable().frame(width: 32, height: 32)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(loc(title)).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                if let subtitle {
                    Text(loc(subtitle)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

struct SearchField: View {
    let prompt: String
    @Binding var text: String
    var onSubmit: () -> Void = {}

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            TextField(loc(prompt), text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .onSubmit(onSubmit)
            if !text.isEmpty {
                Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(.tertiary)
                    .onTapGesture { text = "" }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Capsule().fill(.primary.opacity(0.07)))
    }
}

struct ActionTile: View {
    let symbol: String
    let title: String
    var destructive = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(height: 18)
            Text(loc(title))
                .font(.system(size: 10, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(destructive ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 9)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.primary.opacity(hovering ? 0.14 : 0.07))
        }
        .scaleEffect(hovering ? 1.03 : 1)
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onHover { h in withAnimation(.spring(duration: 0.2)) { hovering = h } }
        .onTapGesture(perform: action)
    }
}

struct MenuRow: View {
    let symbol: String?
    let title: String
    var detail: String?
    var destructive = false
    var titleLines = 1
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 12)).frame(width: 16)
                    .foregroundStyle(hovering ? .white : destructive ? .red : .secondary)
            }
            Text(loc(title)).font(.system(size: 12.5)).lineLimit(titleLines).truncationMode(.middle)
                .foregroundStyle(hovering ? .white : destructive ? .red : .primary)
            Spacer(minLength: 6)
            if let detail {
                Text(loc(detail)).font(.system(size: 11)).foregroundStyle(hovering ? .white.opacity(0.8) : .secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Color.accentColor.opacity(0.85) : .clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: action)
    }
}

// 表示用と大きさを測る用（PreviewRootView の非表示コピー）の 2 つで値が食い違うとガラスの大きさが中身と合わなくなるため、
// 高さが変わる一時的な状態と、開くたびに 1 回だけ読み込むものはコピーごとの @State ではなくここに置く
@Observable
final class PanelSession {
    var confirmForceQuit = false
    var trashConfirming = false
    var trashCount: Int?
    var controlQuery = ""
    var controlPage = 0
    var presetNaming = false
    var presetName = ""
    var devices: [AudioDevice] = []
    var output: AudioObjectID = 0
    var windowCounts: [pid_t: Int]?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var trashLoading = false
    @ObservationIgnored private var controlLoaded = false

    func reset() {
        generation += 1
        trashLoading = false
        controlLoaded = false
        confirmForceQuit = false
        trashConfirming = false
        trashCount = nil
        controlQuery = ""
        controlPage = 0
        presetNaming = false
        presetName = ""
        devices = []
        output = 0
        windowCounts = nil
    }

    func loadTrashCount() {
        guard !trashLoading else { return }
        trashLoading = true
        let gen = generation
        Task {
            let count = await AppActions.trashCount()
            guard gen == generation else { return }
            trashCount = count
        }
    }

    // ウィンドウ数は応答しないアプリで待たされないよう、メインスレッドの外でまとめて数える
    func prepareControlCenter(pids: [pid_t]) {
        guard !controlLoaded else { return }
        controlLoaded = true
        devices = AudioDevices.outputs()
        output = AudioDevices.defaultOutput
        WidgetHub.shared.volume.refresh()
        let gen = generation
        Task {
            let counts = await Task.detached(priority: .userInitiated) { WindowSwitcher.windowCounts(pids) }.value
            guard gen == generation else { return }
            windowCounts = counts
        }
    }
}

func appDisplayName(_ url: URL) -> String {
    FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
}

struct TileGrid<Content: View>: View {
    let columns: Int
    @ViewBuilder let content: Content

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) { content }
    }
}

struct MenuSectionLabel: View {
    let title: LocalizedStringKey

    var body: some View {
        Text(title).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).padding(.horizontal, 8)
    }
}
