import Combine
import Foundation

@MainActor
final class PanelDisplaySettings: ObservableObject {
    private let defaults: UserDefaults
    private let compactModeKey = "FolderBeacon.panel.compactMode"
    private let autoFocusSearchKey = "FolderBeacon.panel.autoFocusSearch"
    @Published var compactMode: Bool { didSet { defaults.set(compactMode, forKey: compactModeKey) } }
    /// Applies when the full panel appears automatically; the shortcut always focuses.
    @Published var autoFocusSearch: Bool { didSet { defaults.set(autoFocusSearch, forKey: autoFocusSearchKey) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        compactMode = defaults.bool(forKey: compactModeKey)
        autoFocusSearch = defaults.bool(forKey: autoFocusSearchKey)
    }
}
