import CoreGraphics
import Foundation

@main
struct QuickPanelMiniModeTests {
    @MainActor static func main() {
        // Hover only peeks; leaving returns to the mini button.
        var state = PanelExpansionState()
        state.present(collapsed: true)
        precondition(state.isCollapsed && !state.hoverEnded())
        precondition(state.hoverBegan() && state.expansion == .peeking)
        precondition(state.hoverEnded() && state.isCollapsed)
        // Engaging a peek keeps it open, and a full panel ignores hover.
        precondition(state.hoverBegan() && !state.engage() && state.expansion == .expanded)
        precondition(!state.hoverEnded() && !state.hoverBegan() && state.expansion == .expanded)
        precondition(state.collapse() && !state.collapse())
        precondition(state.engage() && state.expansion == .expanded)

        let screen = CGRect(x: 0, y: 80, width: 1440, height: 795)
        let dialogs = [
            CGRect(x: 320, y: 400, width: 800, height: 400), // room below
            CGRect(x: 320, y: 90, width: 800, height: 700), // reaches the bottom
            CGRect(x: 700, y: 90, width: 740, height: 700), // bottom right corner
            CGRect(x: 0, y: 80, width: 1440, height: 760), // full width, room above missing
            CGRect(x: -200, y: 300, width: 500, height: 400) // partly off screen
        ]
        for (index, dialog) in dialogs.enumerated() {
            let mini = QuickPanelLayout.miniFrame(for: dialog, in: screen)
            let full = QuickPanelLayout.fullFrame(around: mini, in: screen)
            precondition(screen.contains(mini) && screen.contains(full))
            precondition(full.contains(mini), "A peek must stay under the pointer")
            if index != 3 { precondition(!mini.intersects(dialog), "The button must not cover the dialog") }
        }
        let open = CGRect(x: 490, y: 300, width: 460, height: 270)
        precondition(QuickPanelLayout.fullFrame(around: QuickPanelLayout.miniFrame(collapsing: open), in: screen) == open)
        // Opening the button lands where the full panel appears without mini mode.
        precondition(QuickPanelLayout.fullFrame(around: QuickPanelLayout.miniFrame(for: dialogs[0], in: screen), in: screen)
            == QuickPanelLayout.fullFrame(below: dialogs[0], in: screen))

        let suite = "FolderBeacon.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        precondition(!PanelDisplaySettings(defaults: defaults).miniMode)
        PanelDisplaySettings(defaults: defaults).miniMode = true
        precondition(PanelDisplaySettings(defaults: defaults).miniMode)
        print("PASS: mini mode hover, engagement, placement, and persistence")
    }
}
