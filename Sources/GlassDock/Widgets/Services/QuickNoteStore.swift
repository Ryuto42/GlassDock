import AppKit
import SwiftUI

// MARK: - Quick note

@Observable
final class QuickNoteStore {
    var text: String = UserDefaults.standard.string(forKey: "quickNote") ?? "" {
        didSet { UserDefaults.standard.set(text, forKey: "quickNote") }
    }
}
