import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct PermissionsPage: View {
    @State private var ax = Permissions.accessibility
    @State private var sr = Permissions.screenRecording
    private let timer = Timer.publish(every: 1.5, on: .main, in: .common).autoconnect()

    var body: some View {
        GlassCard(title: "必須", footer: "画面収録は許可後に GlassDock の再起動が必要な場合があります。") {
            permission("アクセシビリティ", "ウィンドウの切り替え・最小化・閉じる、バッジの取得に使います。", ax) {
                Permissions.requestAccessibility()
            }
            RowDivider()
            permission("画面収録", "ウィンドウのサムネイルとタイトルの取得に使います。", sr) {
                Permissions.requestScreenRecording()
            }
            if !sr {
                RowDivider()
                Row(title: "許可したあとに") { Button("GlassDock を再起動") { AppHost.relaunch() }.buttonStyle(.glass) }
            }
        }
        GlassCard(title: "ウィジェット用（そのウィジェットを追加したときだけ確認されます）") {
            Row(title: "カレンダー・リマインダー", symbol: "calendar") { Text("予定・リマインダー").foregroundStyle(.secondary) }
            RowDivider()
            Row(title: "位置情報", symbol: "location") { Text("天気").foregroundStyle(.secondary) }
            RowDivider()
            Row(title: "オートメーション", symbol: "music.note") { Text("再生中の曲").foregroundStyle(.secondary) }
        }
        .onReceive(timer) { _ in
            ax = Permissions.accessibility
            sr = Permissions.screenRecording
        }
    }

    private func permission(_ title: String, _ detail: String, _ granted: Bool, request: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .font(.title2)
                .foregroundStyle(granted ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(loc(title)).font(.headline)
                Text(loc(detail)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !granted { Button("許可する", action: request).buttonStyle(.glassProminent) }
        }
        .padding(.vertical, 8)
    }
}
