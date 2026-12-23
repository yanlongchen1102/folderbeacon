import Combine
import Foundation

@MainActor
final class PanelDisplaySettings: ObservableObject {
    private let defaults: UserDefaults
    private let miniModeKey = "FolderBeacon.panel.miniMode"
    @Published var miniMode: Bool { didSet { defaults.set(miniMode, forKey: miniModeKey) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        miniMode = defaults.bool(forKey: miniModeKey)
    }
}
