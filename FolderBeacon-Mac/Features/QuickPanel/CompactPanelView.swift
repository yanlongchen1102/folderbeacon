import AppKit
import SwiftUI

/// The collapsed quick panel, one search row: click to open, drag to move it.
final class CompactPanelView: NSView {
    var onPress: (() -> Void)?
    private var dragStart: (mouse: NSPoint, origin: NSPoint)?
    private var didDrag = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        let host = NSHostingView(rootView: CompactSearchRow())
        host.sizingOptions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .iBeam) }
    override func accessibilityLabel() -> String? { L10n.string("Search folders or paths…") }
    override func accessibilityPerformPress() -> Bool { onPress?(); return true }

    override func mouseDown(with event: NSEvent) {
        didDrag = false
        dragStart = window.map { (NSEvent.mouseLocation, $0.frame.origin) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart else { return }
        let mouse = NSEvent.mouseLocation
        let offset = CGSize(width: mouse.x - dragStart.mouse.x, height: mouse.y - dragStart.mouse.y)
        guard didDrag || hypot(offset.width, offset.height) > 3 else { return }
        didDrag = true
        window?.setFrameOrigin(NSPoint(x: dragStart.origin.x + offset.width, y: dragStart.origin.y + offset.height))
    }

    override func mouseUp(with event: NSEvent) {
        dragStart = nil
        if !didDrag { onPress?() }
    }
}

private struct CompactSearchRow: View {
    @ObservedObject private var language = AppLanguage.shared

    var body: some View {
        HStack(spacing: 8) {
            QuickPanelSearchIcon()
            Text(L10n.string("Search folders or paths…")).font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
            Spacer()
        }
        .frame(height: 22)
        .quickPanelSearchField()
        .padding(.top, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .quickPanelBackground()
    }
}
