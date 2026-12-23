import Combine
import Foundation

@MainActor
final class PanelDisplaySettings: ObservableObject {
    private let defaults: UserDefaults
    private let compactModeKey = "FolderBeacon.panel.compactMode"
    @Published var compactMode: Bool { didSet { defaults.set(compactMode, forKey: compactModeKey) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        compactMode = defaults.bool(forKey: compactModeKey)
    }
}
