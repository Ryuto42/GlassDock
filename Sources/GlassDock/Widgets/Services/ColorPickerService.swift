import AppKit
import SwiftUI

// MARK: - Color picker

@Observable
final class ColorPickerService {
    private(set) var history: [String] = UserDefaults.standard.stringArray(forKey: "pickedColors") ?? []

    func pick() {
        NSColorSampler().show { [weak self] color in
            guard let color, let self else { return }
            let hex = Color(nsColor: color).hexString
            MainActor.assumeIsolated { self.add(hex) }
        }
    }

    func add(_ hex: String) {
        history.removeAll { $0 == hex }
        history.insert(hex, at: 0)
        history = Array(history.prefix(12))
        UserDefaults.standard.set(history, forKey: "pickedColors")
        copy(hex)
    }

    func copy(_ hex: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hex, forType: .string)
    }
}
