import QuickLookThumbnailing
import SwiftUI

// MARK: - Trash

struct TrashActions: View {
    @State private var emptying = false
    private let session = PreviewController.shared.session

    var body: some View {
        let count = session.trashCount
        let confirming = session.trashConfirming
        VStack(alignment: .leading, spacing: 8) {
            Text(count.map { $0 == 0 ? loc("ゴミ箱は空です") : loc("%d 項目", $0) } ?? loc("確認中…"))
                .font(.system(size: 12)).foregroundStyle(.secondary)
            TileGrid(columns: 2) {
                ActionTile(symbol: "trash", title: "開く") {
                    PreviewController.shared.hide(animated: true)
                    if let url = DockItem.trash.url { NSWorkspace.shared.open(url) }
                }
                ActionTile(symbol: confirming ? "exclamationmark.triangle.fill" : "trash.slash",
                           title: emptying ? "処理中…" : confirming ? "本当に空にする" : "空にする",
                           destructive: true) {
                    guard (count ?? 0) > 0, !emptying else { return }
                    if confirming {
                        emptying = true
                        Task {
                            await AppActions.emptyTrash()
                            session.trashCount = await AppActions.trashCount()
                            emptying = false
                            session.trashConfirming = false
                            DockModel.shared.invalidateIcons()
                        }
                    } else {
                        withAnimation(.spring(duration: 0.25)) { session.trashConfirming = true }
                    }
                }
                .opacity((count ?? 0) > 0 ? 1 : 0.4)
            }
            if confirming {
                Text("ゴミ箱の項目は完全に削除され、取り消せません。")
                    .font(.system(size: 10)).foregroundStyle(.red)
                    .transition(.opacity)
            }
        }
        .onAppear { session.loadTrashCount() }
    }
}

struct TrashPanel: View {
    @Environment(DockModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelHeader(icon: model.icon(for: .trash), title: "ゴミ箱")
            TrashActions()
        }
        .frame(width: 240)
    }
}
