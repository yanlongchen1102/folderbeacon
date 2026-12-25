import AppKit
import SwiftUI

private final class FocusablePanel: NSPanel {
    // The compact row must not take typing away from the file dialog.
    var acceptsKeyboardFocus = true
    override var canBecomeKey: Bool { acceptsKeyboardFocus }
    override var canBecomeMain: Bool { false }
}

/// The panel usually appears without keyboard focus. Its first click must reach
/// the content, or a double-click would need a third click.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class QuickPanelController: NSObject, NSWindowDelegate {
    private weak var state: AppState?
    private let panel: FocusablePanel
    private let container = NSView(frame: NSRect(origin: .zero, size: QuickPanelLayout.fullSize))
    private let compactView = CompactPanelView(frame: NSRect(origin: .zero, size: QuickPanelLayout.compactSize))
    private var fullView = NSView()
    private var compactFrame: NSRect?
    private var trackedOrigin = NSPoint.zero
    private var isApplyingFrame = false
    private var outsideClickMonitor: Any?
    private var escapeMonitor: Any?
    private var dragOrigin: NSPoint?
    private(set) var isVisible = false
    private(set) var isCollapsed = false
    var isKey: Bool { isVisible && panel.isKeyWindow }

    init(state: AppState) {
        self.state = state
        panel = FocusablePanel(contentRect: NSRect(origin: .zero, size: QuickPanelLayout.fullSize), styleMask: [.nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isMovableByWindowBackground = true
        panel.isFloatingPanel = true
        // Standard file panels use a modal level, which is above .floating.
        // popUpMenu keeps our non-activating picker visible above that panel.
        panel.level = .popUpMenu
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        let host = FirstMouseHostingView(rootView: QuickPanelView(state: state, projects: state.projectStore, display: state.panelDisplay, movePanel: { [weak self] translation in
            self?.move(by: translation)
        }))
        // The controller owns the window size; it changes with the expansion.
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: QuickPanelLayout.fullSize)
        fullView = host
        panel.contentView = container
        container.addSubview(fullView)
        container.addSubview(compactView)
        container.wantsLayer = true
        container.layer?.cornerRadius = 18
        container.layer?.masksToBounds = true
        compactView.onPress = { [weak self] in self?.focus() }
    }

    func show() {
        compactFrame = nil
        isCollapsed = false
        let screen = NSScreen.main ?? NSScreen.screens.first
        let size = QuickPanelLayout.fullSize
        let origin = screen.map { NSPoint(x: $0.visibleFrame.midX - size.width / 2, y: $0.visibleFrame.midY - size.height / 2 + 70) }
        apply(frame: NSRect(origin: origin ?? panel.frame.origin, size: size))
        present()
    }

    /// `collapsed` shows only the search row. It never takes the keyboard from the
    /// dialog; the full panel does so only when `activating` is true.
    func show(attachedTo accessibilityFrame: CGRect, collapsed: Bool = false, activating: Bool = true) {
        let dialog = cocoaFrame(fromAccessibilityFrame: accessibilityFrame)
        let visible = visibleFrame(containing: dialog)
        let compact = QuickPanelLayout.compactFrame(for: dialog, in: visible)
        compactFrame = compact
        isCollapsed = collapsed
        apply(frame: collapsed ? compact : QuickPanelLayout.fullFrame(below: dialog, in: visible))
        present(activating: activating && !collapsed)
    }

    private func present(activating: Bool = true) {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        if activating { panel.makeKeyAndOrderFront(nil) }
        else { panel.orderFrontRegardless() }
        state?.setQuickPanelSearchFocus(activating)
        if !isVisible { state?.capturePanelOpened(collapsed: isCollapsed) }
        isVisible = true
        // A panel attached to an Open/Save sheet is persistent for the sheet's
        // lifetime. In Finder mode it keeps the usual transient behaviour.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            // Global-monitor events retain the source app's window coordinates.
            // Compare in screen coordinates so clicks in our panel are not
            // mistaken for outside clicks.
            guard let self, !self.panel.frame.contains(NSEvent.mouseLocation) else { return }
            if self.state?.isFileDialogActive == true {
                if !self.returnToCompactMode() { self.releaseKeyboardFocus() }
            } else { self.hide() }
        }
        guard state?.isFileDialogActive != true else { return }
        escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { self?.hide() }
        }
    }

    func hide() {
        if isVisible { state?.capturePanelClosed() }
        state?.resetSearchUsage()
        panel.orderOut(nil)
        state?.setQuickPanelSearchFocus(false)
        isVisible = false
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        outsideClickMonitor = nil
        escapeMonitor = nil
    }

    func dismiss() { hide() }

    func releaseKeyboardFocus() {
        let wasKey = panel.isKeyWindow
        state?.setQuickPanelSearchFocus(false)
        panel.makeFirstResponder(nil)
        guard wasKey, isVisible else { return }
        // Release the nonactivating panel's key focus while keeping the visible
        // result atomic. Never leave it ordered out across a run-loop turn.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    func focus() {
        expand()
        panel.makeKeyAndOrderFront(nil)
        state?.setQuickPanelSearchFocus(true)
    }

    /// Opens the full panel without taking keyboard focus.
    func expand() {
        guard isCollapsed else { return }
        isCollapsed = false
        applyExpansion()
    }

    /// Shrinks to the search row when compact mode is on. Returns false when the
    /// panel is not in compact mode and the caller should use its normal behaviour.
    @discardableResult
    func returnToCompactMode() -> Bool {
        guard isVisible, state?.usesCompactMode == true else { return false }
        // A panel opened before the dialog appeared shrinks in place.
        compactFrame = compactFrame ?? QuickPanelLayout.compactFrame(collapsing: panel.frame)
        if !isCollapsed {
            isCollapsed = true
            applyExpansion()
            releaseKeyboardFocus()
        }
        return true
    }

    private func applyExpansion() {
        guard let compactFrame else { return }
        let visible = visibleFrame(containing: compactFrame)
        let compact = QuickPanelLayout.clamp(compactFrame, to: visible)
        self.compactFrame = compact
        apply(frame: isCollapsed ? compact : QuickPanelLayout.fullFrame(from: compact, in: visible))
    }

    private func apply(frame: NSRect) {
        isApplyingFrame = true
        defer { isApplyingFrame = false }
        panel.acceptsKeyboardFocus = !isCollapsed
        fullView.isHidden = isCollapsed
        compactView.isHidden = !isCollapsed
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
        trackedOrigin = panel.frame.origin
    }

    private func cocoaFrame(fromAccessibilityFrame frame: CGRect) -> CGRect {
        guard let primary = NSScreen.screens.first else { return frame }
        return CGRect(x: frame.minX, y: primary.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
    }

    private func visibleFrame(containing frame: CGRect) -> CGRect {
        let screen = NSScreen.screens.max { lhs, rhs in
            lhs.frame.intersection(frame).width * lhs.frame.intersection(frame).height
                < rhs.frame.intersection(frame).width * rhs.frame.intersection(frame).height
        } ?? NSScreen.main
        return screen?.visibleFrame ?? frame
    }

    private func move(by translation: CGSize) {
        if dragOrigin == nil { dragOrigin = panel.frame.origin }
        guard let dragOrigin else { return }
        panel.setFrameOrigin(NSPoint(x: dragOrigin.x + translation.width, y: dragOrigin.y - translation.height))
    }

    func finishDraggingPanel() { dragOrigin = nil }

    func windowDidMove(_ notification: Notification) {
        guard !isApplyingFrame else { return }
        // The search row follows wherever the user drags either form of the panel.
        let origin = panel.frame.origin
        compactFrame = compactFrame?.offsetBy(dx: origin.x - trackedOrigin.x, dy: origin.y - trackedOrigin.y)
        trackedOrigin = origin
    }

    func windowWillClose(_ notification: Notification) { hide() }
}
