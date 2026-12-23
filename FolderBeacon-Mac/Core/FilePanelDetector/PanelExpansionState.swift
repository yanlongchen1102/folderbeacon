/// How much of the quick panel is on screen while a file dialog is open.
/// Hovering the mini button only peeks; a click, the shortcut or keyboard focus
/// keeps the full panel open until the user is done with it.
struct PanelExpansionState {
    enum Expansion { case collapsed, peeking, expanded }
    private(set) var expansion: Expansion = .expanded
    var isCollapsed: Bool { expansion == .collapsed }

    mutating func present(collapsed: Bool) { expansion = collapsed ? .collapsed : .expanded }
    mutating func hoverBegan() -> Bool {
        guard expansion == .collapsed else { return false }
        expansion = .peeking
        return true
    }
    mutating func hoverEnded() -> Bool {
        guard expansion == .peeking else { return false }
        expansion = .collapsed
        return true
    }
    /// Returns whether the panel was collapsed and has to grow.
    mutating func engage() -> Bool {
        defer { expansion = .expanded }
        return expansion == .collapsed
    }
    mutating func collapse() -> Bool {
        guard expansion != .collapsed else { return false }
        expansion = .collapsed
        return true
    }
}
