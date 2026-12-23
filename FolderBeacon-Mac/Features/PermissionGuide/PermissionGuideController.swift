import AppKit
import Combine
import SwiftUI

/// Docks a drag strip to the System Settings window while the user grants
/// Accessibility access. Only lists that accept dropped apps can use it; the
/// Automation list does not.
@MainActor
final class PermissionGuideController: ObservableObject {
    enum Phase { case drag, confirm, granted }
    @Published private(set) var phase: Phase = .drag

    var onGranted: (() -> Void)?
    private let settingsBundleID = "com.apple.systempreferences"
    private var panel: NSPanel?
    private var timer: Timer?
    private var startedAt = Date.distantPast
    private var hasSeenSettings = false
    private var isDragging = false

    func start() {
        phase = .drag
        startedAt = .now
        hasSeenSettings = false
        isDragging = false
        if panel == nil { panel = makePanel() }
        timer?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
    }

    func returnToApp() {
        stop()
        NSApp.activate(ignoringOtherApps: true)
    }

    func dragBegan() {
        isDragging = true
        // The strip overlaps the list, so let the drop reach the window below it.
        panel?.ignoresMouseEvents = true
        panel?.animator().alphaValue = 0.4
    }

    func dragEnded(accepted: Bool) {
        isDragging = false
        panel?.ignoresMouseEvents = false
        panel?.animator().alphaValue = 1
        if accepted, phase == .drag { phase = .confirm }
    }

    private func update() {
        guard !isDragging, phase != .granted else { return }
        if AccessibilityPermissionManager.isTrusted {
            phase = .granted
            onGranted?()
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1.2))
                guard let self, self.phase == .granted else { return }
                self.returnToApp()
            }
            return
        }
        guard let settings = NSRunningApplication.runningApplications(withBundleIdentifier: settingsBundleID).first,
              let frame = windowFrame(of: settings.processIdentifier) else {
            panel?.orderOut(nil)
            let isRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: settingsBundleID).isEmpty
            if hasSeenSettings ? !isRunning : Date.now.timeIntervalSince(startedAt) > 30 { stop() }
            return
        }
        hasSeenSettings = true
        // Authentication prompts are not regular apps and must not hide the strip.
        let frontmost = NSWorkspace.shared.frontmostApplication
        guard frontmost?.activationPolicy != .regular || frontmost == settings else {
            panel?.orderOut(nil)
            return
        }
        dock(to: frame)
    }

    private func dock(to settings: CGRect) {
        guard let panel else { return }
        let size = NSSize(width: min(420, settings.width - 24), height: PermissionGuideView.height)
        let frame = NSRect(x: settings.maxX - size.width - 12, y: settings.minY + 12, width: size.width, height: size.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// Window bounds and owners are readable without Screen Recording access.
    private func windowFrame(of pid: pid_t) -> CGRect? {
        guard let primary = NSScreen.screens.first,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        return windows.compactMap { window -> CGRect? in
            guard window[kCGWindowOwnerPID as String] as? pid_t == pid, window[kCGWindowLayer as String] as? Int == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds), frame.width > 400, frame.height > 300 else { return nil }
            return CGRect(x: frame.minX, y: primary.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
        }.first
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: PermissionGuideView.height), styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: PermissionGuideView(guide: self))
        host.sizingOptions = []
        panel.contentView = host
        return panel
    }
}
