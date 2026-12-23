import CoreGraphics

/// Frames for the quick panel in Cocoa screen coordinates (origin bottom-left).
enum QuickPanelLayout {
    static let fullSize = CGSize(width: 460, height: 270)
    static let compactSize = CGSize(width: 460, height: 60)
    private static let gap: CGFloat = 12

    static func fullFrame(below dialog: CGRect, in visible: CGRect) -> CGRect {
        clamp(CGRect(x: dialog.midX - fullSize.width / 2, y: dialog.minY - gap - fullSize.height, width: fullSize.width, height: fullSize.height), to: visible)
    }

    /// Opens downwards from the search row, moving up when there is no room below.
    static func fullFrame(from compact: CGRect, in visible: CGRect) -> CGRect {
        clamp(CGRect(x: compact.midX - fullSize.width / 2, y: compact.maxY - fullSize.height, width: fullSize.width, height: fullSize.height), to: visible)
    }

    /// Prefers a spot outside the dialog. If the dialog leaves no room, the bottom
    /// center is the least used area between its leading and trailing buttons.
    static func compactFrame(for dialog: CGRect, in visible: CGRect) -> CGRect {
        let x = dialog.midX - compactSize.width / 2
        let below = clamp(CGRect(origin: CGPoint(x: x, y: dialog.minY - gap - compactSize.height), size: compactSize), to: visible)
        let above = clamp(CGRect(origin: CGPoint(x: x, y: dialog.maxY + gap), size: compactSize), to: visible)
        return [below, above].first { !$0.intersects(dialog) } ?? below
    }

    static func compactFrame(collapsing full: CGRect) -> CGRect {
        CGRect(x: full.midX - compactSize.width / 2, y: full.maxY - compactSize.height, width: compactSize.width, height: compactSize.height)
    }

    static func clamp(_ frame: CGRect, to visible: CGRect) -> CGRect {
        CGRect(
            x: max(visible.minX, min(frame.minX, visible.maxX - frame.width)),
            y: min(max(visible.minY, frame.minY), visible.maxY - frame.height),
            width: frame.width,
            height: frame.height
        )
    }
}
