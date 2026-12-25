import CoreGraphics
import Foundation

@main
struct QuickPanelCompactModeTests {
    @MainActor static func main() {
        let screen = CGRect(x: 0, y: 80, width: 1440, height: 795)
        let dialogs = [
            CGRect(x: 320, y: 400, width: 800, height: 400), // room below
            CGRect(x: 320, y: 90, width: 800, height: 700), // reaches the bottom
            CGRect(x: 700, y: 90, width: 740, height: 700), // bottom right corner
            CGRect(x: 0, y: 80, width: 1440, height: 795), // fills the screen, no room outside
            CGRect(x: -200, y: 300, width: 500, height: 400) // partly off screen
        ]
        for (index, dialog) in dialogs.enumerated() {
            let compact = QuickPanelLayout.compactFrame(for: dialog, in: screen)
            let full = QuickPanelLayout.fullFrame(from: compact, in: screen)
            precondition(screen.contains(compact) && screen.contains(full))
            precondition(full.contains(compact), "The search row must stay inside the panel it opens")
            if index != 3 { precondition(!compact.intersects(dialog), "The row must not cover the dialog") }
        }
        let open = CGRect(x: 490, y: 300, width: QuickPanelLayout.fullSize.width, height: QuickPanelLayout.fullSize.height)
        precondition(QuickPanelLayout.fullFrame(from: QuickPanelLayout.compactFrame(collapsing: open), in: screen) == open)
        // Opening the row lands where the full panel appears without compact mode.
        precondition(QuickPanelLayout.fullFrame(from: QuickPanelLayout.compactFrame(for: dialogs[0], in: screen), in: screen)
            == QuickPanelLayout.fullFrame(below: dialogs[0], in: screen))

        let suite = "FolderBeacon.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        precondition(!PanelDisplaySettings(defaults: defaults).compactMode)
        precondition(!PanelDisplaySettings(defaults: defaults).autoFocusSearch)
        PanelDisplaySettings(defaults: defaults).autoFocusSearch = true
        precondition(PanelDisplaySettings(defaults: defaults).autoFocusSearch)
        PanelDisplaySettings(defaults: defaults).compactMode = true
        precondition(PanelDisplaySettings(defaults: defaults).compactMode)
        print("PASS: compact mode placement and persistence")
    }
}
