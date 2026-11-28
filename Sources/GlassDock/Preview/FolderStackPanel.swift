import QuickLookThumbnailing
import SwiftUI

// MARK: - Folder stack

@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()
    private var images: [String: NSImage] = [:]
    // 先読みと 2 つのコピーの各タイルから同じファイルを同時に頼まれるため、作成中のものは使い回す
    private var pending: [String: Task<NSImage, Never>] = [:]

    func image(for url: URL) -> NSImage? { images[url.path] }

    func load(_ url: URL, size: CGFloat) async -> NSImage {
        let key = url.path
        if let img = images[key] { return img }
        if let task = pending[key] { return await task.value }
        let task = Task {
            let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: size, height: size), scale: 2, representationTypes: .thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { return rep.nsImage }
            return NSWorkspace.shared.icon(forFile: url.resolvingSymlinksInPath().path)
        }
        pending[key] = task
        let img = await task.value
        pending[key] = nil
        if images.count >= 200 { images.removeAll() }
        images[key] = img
        return img
    }
}

struct FolderEntry: Identifiable, Equatable {
    var id: String { url.path }
    let url: URL
    let name: String
    let date: Date

    static func load(_ folder: URL, limit: Int = 12) -> (entries: [FolderEntry], total: Int) {
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        let dated = urls.map { u in
            let v = try? u.resourceValues(forKeys: Set(keys))
            return (url: u, date: v?.addedToDirectoryDate ?? v?.contentModificationDate ?? .distantPast)
        }
        .sorted { $0.date > $1.date }
        // 表示名の取得は重いので、表示する分だけにする（ファイルが多いフォルダでホバーが重くならないように）
        let entries = dated.prefix(limit).map {
            FolderEntry(url: $0.url, name: FileManager.default.displayName(atPath: $0.url.path), date: $0.date)
        }
        return (entries, urls.count)
    }
}

struct FolderStackPanel: View {
    let folder: URL
    let state: PreviewState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                PanelHeader(icon: NSWorkspace.shared.icon(forFile: folder.path),
                            title: FileManager.default.displayName(atPath: folder.path),
                            subtitle: loc("%d 項目・新しい順", state.folderTotal))
                Text(loc("%@ で開く", FileViewer.name))
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(.primary.opacity(0.08)))
                    .onTapGesture {
                        PreviewController.shared.hide(animated: true)
                        FileViewer.open(folder)
                    }
            }
            if state.folderEntries.isEmpty {
                Text("ファイルはありません").font(.system(size: 12)).foregroundStyle(.secondary).padding(.vertical, 20)
                    .frame(maxWidth: .infinity)
            } else {
                // 遅延生成だと開くアニメーション中にセルが順に現れてずれるため、通常の Grid で一度に作る
                let rows = stride(from: 0, to: state.folderEntries.count, by: 4).map {
                    Array(state.folderEntries[$0..<min($0 + 4, state.folderEntries.count)])
                }
                Grid(alignment: .topLeading, horizontalSpacing: 6, verticalSpacing: 8) {
                    ForEach(rows.indices, id: \.self) { r in
                        GridRow {
                            ForEach(rows[r]) { FileTile(entry: $0) }
                        }
                    }
                }
            }
        }
        .frame(width: 4 * 82 + 3 * 6)
    }
}

struct FileTile: View {
    let entry: FolderEntry
    @State private var image: NSImage?
    @State private var hovering = false

    init(entry: FolderEntry) {
        self.entry = entry
        _image = State(initialValue: ThumbnailCache.shared.image(for: entry.url))
    }

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: image ?? NSWorkspace.shared.icon(forFile: entry.url.path))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 52, height: 52)
                .shadow(color: .black.opacity(0.15), radius: 3, y: 1)
            Text(entry.name)
                .font(.system(size: 10, weight: .medium))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .frame(height: 26, alignment: .top)
            Text(entry.date, format: .relative(presentation: .named))
                .font(.system(size: 8.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(5)
        .frame(width: 82)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.primary.opacity(hovering ? 0.1 : 0)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            PreviewController.shared.hide(animated: true)
            FileViewer.openItem(entry.url)
        }
        .draggable(entry.url)
        .help(entry.name)
        .task(id: entry.url) {
            guard image == nil else { return }
            let loaded = await ThumbnailCache.shared.load(entry.url, size: 104)
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { image = loaded }
        }
    }
}
