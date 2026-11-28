import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

// ガラスの屈折が分かるよう、色のある背景を敷く
struct SettingsBackdrop: View {
    @Environment(DockSettings.self) private var settings
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let accent = settings.tintStrength > 0.05 ? settings.tint : Color.accentColor
        let dark = scheme == .dark
        MeshGradient(
            width: 3, height: 3,
            points: [[0, 0], [0.5, 0], [1, 0], [0, 0.5], [0.6, 0.45], [1, 0.5], [0, 1], [0.5, 1], [1, 1]],
            colors: [
                accent.opacity(dark ? 0.55 : 0.35), .purple.opacity(dark ? 0.45 : 0.25), .blue.opacity(dark ? 0.5 : 0.3),
                .indigo.opacity(dark ? 0.4 : 0.2), accent.opacity(dark ? 0.25 : 0.15), .pink.opacity(dark ? 0.4 : 0.25),
                .blue.opacity(dark ? 0.35 : 0.2), .teal.opacity(dark ? 0.35 : 0.2), .purple.opacity(dark ? 0.45 : 0.25),
            ]
        )
        .background(dark ? Color.black : Color.white)
        .ignoresSafeArea()
    }
}

// MARK: - Building blocks

struct GlassCard<Content: View>: View {
    var title: String?
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                Text(loc(title))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                    .padding(.bottom, 4)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 18)
                .padding(.vertical, 6)
            if let footer {
                Text(loc(footer))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppGlass(cornerRadius: 22))
    }
}

struct Row<Control: View>: View {
    let title: String
    var symbol: String?
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 12) {
            if let symbol {
                Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 18)
            }
            Text(loc(title))
            Spacer(minLength: 16)
            control
        }
        .frame(minHeight: 34)
    }
}

struct SwitchRow: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Row(title: title) { Toggle("", isOn: $isOn).toggleStyle(.switch).labelsHidden() }
    }
}

struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var format = "%.0f"
    var scale = 1.0
    var step: Double?

    var body: some View {
        Row(title: title) {
            Group {
                if let step { Slider(value: $value, in: range, step: step) } else { Slider(value: $value, in: range) }
            }
            .frame(width: 220)
            // 訳や桁で幅が足りなくても「…」で切れないよう、最低幅だけ決めて必要なら広げる
            Text(String(format: loc(format), locale: .current, value * scale))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize()
                .frame(minWidth: 56, alignment: .trailing)
        }
    }
}

struct OptionRow<T: LabeledOption>: View {
    let title: String
    @Binding var selection: T

    var body: some View {
        Row(title: title) {
            Picker(title, selection: $selection) {
                ForEach(Array(T.allCases)) { Text($0.label).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .fixedSize()
        }
    }
}

// 「Finder に表示」やフォルダを開くときに使うアプリ
struct FileViewerRow: View {
    @Environment(DockSettings.self) private var settings
    @State private var candidates: [URL] = []
    private static let other = "\u{1}other"

    var body: some View {
        Row(title: "フォルダを開くアプリ") {
            Picker("フォルダを開くアプリ", selection: Binding(get: { settings.fileViewer }, set: select)) {
                Text(loc("自動（%@）", FileViewer.displayName(FileViewer.systemDefault))).tag("")
                Divider()
                ForEach(candidates, id: \.self) { url in
                    if let id = Bundle(url: url)?.bundleIdentifier {
                        Label {
                            Text(FileViewer.displayName(url))
                        } icon: {
                            Image(nsImage: Self.icon(url))
                        }
                        .tag(id)
                    }
                }
                Divider()
                Text("その他のアプリ…").tag(Self.other)
            }
            .labelsHidden()
            .fixedSize()
        }
        .onAppear { candidates = FileViewer.candidates() }
    }

    private func select(_ id: String) {
        guard id == Self.other else {
            settings.fileViewer = id
            return
        }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = loc("選択")
        guard panel.runModal() == .OK, let url = panel.url, let picked = Bundle(url: url)?.bundleIdentifier else { return }
        settings.fileViewer = picked
        candidates = FileViewer.candidates()
    }

    private static func icon(_ url: URL) -> NSImage {
        let image = NSWorkspace.shared.icon(forFile: url.path)
        image.size = NSSize(width: 16, height: 16)
        return image
    }
}

struct RowDivider: View {
    var body: some View { Divider().opacity(0.5) }
}

// MARK: - Pages
