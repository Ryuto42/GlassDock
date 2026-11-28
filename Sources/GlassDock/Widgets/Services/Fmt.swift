import AppKit
import SwiftUI

// 数値と単位の書式（桁が増えたら上の単位に切り替える。丸めで「1000 KB/s」のようにならないよう境界は丸め後で判定する）
enum Fmt {
    static func rate(_ bytes: Double) -> String {
        let v = bytes.isFinite ? max(bytes, 0) : 0
        return switch v {
        case ..<999.5: String(format: "%.0f B/s", v)
        case ..<999_500: String(format: "%.0f KB/s", v / 1e3)
        case ..<999_950_000: String(format: "%.1f MB/s", v / 1e6)
        default: String(format: "%.1f GB/s", v / 1e9)
        }
    }

    // ストレージ容量（10 進の GB を受け取る）
    static func storage(_ gb: Double) -> String {
        let v = gb.isFinite ? max(gb, 0) : 0
        return v >= 999.5 ? String(format: "%.1f TB", v / 1000) : String(format: "%.0f GB", v)
    }

    // メモリ量（バイト、2 進）
    static func memory(_ bytes: Double) -> String {
        let mb = (bytes.isFinite ? max(bytes, 0) : 0) / 1_048_576
        return mb >= 1023.5 ? String(format: "%.1f GB", mb / 1024) : String(format: "%.0f MB", mb)
    }

    // 0〜1 の割合を整数の % に（NaN や範囲外でも落ちない）
    static func percent(_ fraction: Double) -> Int {
        fraction.isFinite ? Int(min(max(fraction, 0), 1) * 100) : 0
    }
}
