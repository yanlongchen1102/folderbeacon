import AppKit
import SwiftUI

/// The running app as a row that can be dropped on a System Settings privacy list.
struct AppDragRow: View {
    var onDragBegan: () -> Void = {}
    var onDragEnded: (_ accepted: Bool) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundleURL.path))
                .resizable()
                .frame(width: 26, height: 26)
            Text("FolderBeacon").fontWeight(.medium)
            Spacer()
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        .overlay(AppDragSource(onDragBegan: onDragBegan, onDragEnded: onDragEnded))
        .help(L10n.string("Drag this app into System Settings"))
    }
}

private struct AppDragSource: NSViewRepresentable {
    var onDragBegan: () -> Void
    var onDragEnded: (Bool) -> Void

    func makeNSView(context: Context) -> AppDragSourceView { AppDragSourceView() }
    func updateNSView(_ view: AppDragSourceView, context: Context) {
        view.onDragBegan = onDragBegan
        view.onDragEnded = onDragEnded
    }
}

/// System Settings needs the URL of the installed bundle itself. A file promise
/// would hand it a copy, so the pasteboard carries a plain file URL.
final class AppDragSourceView: NSView, NSDraggingSource {
    var onDragBegan: () -> Void = {}
    var onDragEnded: (Bool) -> Void = { _ in }
    private var mouseDownEvent: NSEvent?

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) { mouseDownEvent = event }
    override func mouseUp(with event: NSEvent) { mouseDownEvent = nil }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownEvent else { return }
        mouseDownEvent = nil
        let url = Bundle.main.bundleURL
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let point = convert(start.locationInWindow, from: nil)
        item.setDraggingFrame(NSRect(x: point.x - 24, y: point.y - 24, width: 48, height: 48), contents: NSWorkspace.shared.icon(forFile: url.path))
        beginDraggingSession(with: [item], event: start, source: self).animatesToStartingPositionsOnCancelOrFail = true
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) { onDragBegan() }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) { onDragEnded(!operation.isEmpty) }
}
