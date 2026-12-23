import AppKit
import SwiftUI

private final class FocusablePanel: NSPanel {
    // The mini button must not take typing away from the file dialog.
    var acceptsKeyboardFocus = true
    override var canBecomeKey: Bool { acceptsKeyboardFocus }
    override var canBecomeMain: Bool { false }
}

private final class HoverTrackingView: NSView {
    var onHover: ((Bool) -> Void)?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard trackingAreas.isEmpty else { return }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

@MainActor
final class QuickPanelController: NSObject, NSWindowDelegate {
    private weak var state: AppState?
    private let panel: FocusablePanel
    private let container = HoverTrackingView(frame: NSRect(origin: .zero, size: QuickPanelLayout.fullSize))
    private let miniView = MiniPanelView(frame: NSRect(origin: .zero, size: QuickPanelLayout.miniSize))
    private var fullView = NSView()
    private var expansion = PanelExpansionState()
    private var miniFrame: NSRect?
    private var trackedOrigin = NSPoint.zero
    private var isApplyingFrame = false
    private var hoverTimer: Timer?
    // A button that appears under a resting pointer must not open by itself.
    private var restingPointer = NSPoint.zero
    private var outsideClickMonitor: Any?
    private var escapeMonitor: Any?
    private var dragOrigin: NSPoint?
    private(set) var isVisible = false
    var isKey: Bool { isVisible && panel.isKeyWindow }
    var isCollapsed: Bool { expansion.isCollapsed }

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
        let host = NSHostingView(rootView: QuickPanelView(state: state, projects: state.projectStore, display: state.panelDisplay, movePanel: { [weak self] translation in
            self?.move(by: translation)
        }))
        // The controller owns the window size; it changes with the expansion.
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: QuickPanelLayout.fullSize)
        fullView = host
        panel.contentView = container
        container.addSubview(fullView)
        container.addSubview(miniView)
        container.wantsLayer = true
        container.layer?.masksToBounds = true
        container.onHover = { [weak self] inside in self?.hoverChanged(inside: inside) }
        miniView.onMouseDown = { [weak self] in self?.hoverTimer?.invalidate() }
        miniView.onPress = { [weak self] in self?.focus() }
    }

    func show() {
        miniFrame = nil
        expansion.present(collapsed: false)
        let screen = NSScreen.main ?? NSScreen.screens.first
        let size = QuickPanelLayout.fullSize
        let origin = screen.map { NSPoint(x: $0.visibleFrame.midX - size.width / 2, y: $0.visibleFrame.midY - size.height / 2 + 70) }
        apply(frame: NSRect(origin: origin ?? panel.frame.origin, size: size))
        present()
    }

    /// `collapsed` shows only the mini button and leaves the keyboard with the dialog.
    func show(attachedTo accessibilityFrame: CGRect, collapsed: Bool = false) {
        let dialog = cocoaFrame(fromAccessibilityFrame: accessibilityFrame)
        let visible = visibleFrame(containing: dialog)
        let mini = QuickPanelLayout.miniFrame(for: dialog, in: visible)
        miniFrame = mini
        expansion.present(collapsed: collapsed)
        apply(frame: collapsed ? mini : QuickPanelLayout.fullFrame(below: dialog, in: visible))
        present(activating: !collapsed)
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
                if !self.returnToMiniMode() { self.releaseKeyboardFocus() }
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
        hoverTimer?.invalidate()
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
        keepExpanded()
        panel.makeKeyAndOrderFront(nil)
        state?.setQuickPanelSearchFocus(true)
    }

    /// Opens the full panel until the user is done, without taking keyboard focus.
    func keepExpanded() {
        hoverTimer?.invalidate()
        if expansion.engage() { applyExpansion() }
    }

    /// Shrinks to the mini button when mini mode is on. Returns false when the
    /// panel is not in mini mode and the caller should use its normal behaviour.
    @discardableResult
    func returnToMiniMode() -> Bool {
        guard isVisible, state?.usesMiniMode == true else { return false }
        // A panel opened before the dialog appeared shrinks in place.
        miniFrame = miniFrame ?? QuickPanelLayout.miniFrame(collapsing: panel.frame)
        hoverTimer?.invalidate()
        if expansion.collapse() {
            applyExpansion()
            releaseKeyboardFocus()
        }
        return true
    }

    private func hoverChanged(inside: Bool) {
        hoverTimer?.invalidate()
        guard isVisible, inside ? expansion.isCollapsed : expansion.expansion == .peeking else { return }
        // The default run-loop mode keeps a peek open while one of its menus is tracking.
        hoverTimer = Timer.scheduledTimer(withTimeInterval: inside ? 0.25 : 0.35, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isVisible, self.panel.frame.contains(NSEvent.mouseLocation) == inside else { return }
                let pointer = NSEvent.mouseLocation
                if inside, hypot(pointer.x - self.restingPointer.x, pointer.y - self.restingPointer.y) < 4 { return }
                if inside ? self.expansion.hoverBegan() : self.expansion.hoverEnded() { self.applyExpansion() }
            }
        }
    }

    private func applyExpansion() {
        guard let miniFrame else { return }
        let visible = visibleFrame(containing: miniFrame)
        let mini = QuickPanelLayout.clamp(miniFrame, to: visible)
        self.miniFrame = mini
        apply(frame: isCollapsed ? mini : QuickPanelLayout.fullFrame(around: mini, in: visible))
    }

    private func apply(frame: NSRect) {
        isApplyingFrame = true
        defer { isApplyingFrame = false }
        panel.acceptsKeyboardFocus = !isCollapsed
        fullView.isHidden = isCollapsed
        miniView.isHidden = !isCollapsed
        miniView.toolTip = L10n.string("Open FolderBeacon Panel")
        container.layer?.cornerRadius = isCollapsed ? QuickPanelLayout.miniSize.height / 2 : 18
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
        trackedOrigin = panel.frame.origin
        restingPointer = NSEvent.mouseLocation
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
        // The mini button follows wherever the user drags either form of the panel.
        let origin = panel.frame.origin
        miniFrame = miniFrame?.offsetBy(dx: origin.x - trackedOrigin.x, dy: origin.y - trackedOrigin.y)
        trackedOrigin = origin
    }

    func windowDidBecomeKey(_ notification: Notification) { keepExpanded() }

    func windowWillClose(_ notification: Notification) { hide() }
}
