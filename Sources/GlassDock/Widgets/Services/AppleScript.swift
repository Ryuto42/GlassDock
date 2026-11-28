import AppKit
import SwiftUI

// NSAppleScript はスレッドセーフではないため、専用のキューで1つずつ実行する。
// 相手のアプリが固まっても待ち続けないよう、スクリプト側でタイムアウトを付ける
enum AppleScript {
    private static let queue = DispatchQueue(label: "GlassDock.AppleScript", qos: .utility)

    private static func wrapped(_ source: String) -> String {
        "with timeout of 3 seconds\n\(source)\nend timeout"
    }

    static func run(_ source: String) async -> String? {
        await withCheckedContinuation { continuation in
            queue.async {
                var error: NSDictionary?
                let result = NSAppleScript(source: wrapped(source))?.executeAndReturnError(&error).stringValue
                continuation.resume(returning: result)
            }
        }
    }

    static func data(_ source: String) async -> Data? {
        await withCheckedContinuation { continuation in
            queue.async {
                var error: NSDictionary?
                let result = NSAppleScript(source: wrapped(source))?.executeAndReturnError(&error).data
                continuation.resume(returning: result)
            }
        }
    }

    // 対象のアプリが終了していたら起動し直さないよう、スクリプトの中でも起動状態を確かめる
    static func ifRunning(_ app: String, _ body: String) -> String {
        "if application \"\(app)\" is running then\ntell application \"\(app)\"\n\(body)\nend tell\nend if"
    }
}
