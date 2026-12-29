import Foundation
import HushCore

enum Preferences {
    private static let shortcutKey = "shortcut"

    static var shortcut: KeyCombo {
        get {
            UserDefaults.standard.data(forKey: shortcutKey)
                .flatMap { try? JSONDecoder().decode(KeyCombo.self, from: $0) } ?? .standard
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: shortcutKey) }
    }
}
