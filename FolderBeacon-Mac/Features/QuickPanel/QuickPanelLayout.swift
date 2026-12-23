import CoreGraphics

/// Frames for the quick panel in Cocoa screen coordinates (origin bottom-left).
enum QuickPanelLayout {
    static let fullSize = CGSize(width: 460, height: 270)
    static let miniSize = CGSize(width: 40, height: 40)
    private static let gap: CGFloat = 12

    static func fullFrame(below dialog: CGRect, in visible: CGRect) -> CGRect {
        clamp(CGRect(x: dialog.midX - fullSize.width / 2, y: dialog.minY - gap - fullSize.height, width: fullSize.width, height: fullSize.height), to: visible)
    }

    /// Grows from the mini button. The result always contains the button, so the
    /// pointer that opened a peek is still inside the panel afterwards.
    static func fullFrame(around mini: CGRect, in visible: CGRect) -> CGRect {
        clamp(CGRect(x: mini.midX - fullSize.width / 2, y: mini.maxY - fullSize.height, width: fullSize.width, height: fullSize.height), to: visible)
    }

    /// Prefers a spot outside the dialog. If the dialog fills the screen, the
    /// bottom center is the least used area between its leading and trailing buttons.
    static func miniFrame(for dialog: CGRect, in visible: CGRect) -> CGRect {
        let below = CGPoint(x: dialog.midX - miniSize.width / 2, y: dialog.minY - gap - miniSize.height)
        let candidates = [
            below,
            CGPoint(x: dialog.maxX + gap, y: dialog.minY),
            CGPoint(x: dialog.minX - gap - miniSize.width, y: dialog.minY),
            CGPoint(x: below.x, y: dialog.maxY + gap)
        ].map { CGRect(origin: $0, size: miniSize) }
        return candidates.first(where: visible.contains) ?? clamp(candidates[0], to: visible)
    }

    static func miniFrame(collapsing full: CGRect) -> CGRect {
        CGRect(x: full.midX - miniSize.width / 2, y: full.maxY - miniSize.height, width: miniSize.width, height: miniSize.height)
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
