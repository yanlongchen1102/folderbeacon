import Foundation
import OSLog

/// Counts only allowlisted actions. Feedback content is sent only after an explicit submission.
@MainActor
enum UsageAnalytics {
    enum Event: String {
        // Lifecycle
        case appLaunched = "mac_app_launched"
        // Activation milestones, sent once per installation
        case firstLaunch = "mac_first_launch"
        case firstPermissionGranted = "mac_first_permission_granted"
        case firstPanelShown = "mac_first_panel_shown"
        case firstEffectiveUse = "mac_first_effective_use"
        // Panel
        case panelOpened = "mac_panel_opened"
        case panelClosed = "mac_panel_closed"
        // Status bar menu
        case menuOpened = "mac_menu_opened"
        case menuSearch = "mac_menu_search_clicked"
        case menuSettings = "mac_menu_settings_clicked"
        case menuGettingStarted = "mac_menu_getting_started_clicked"
        case menuUpdates = "mac_menu_updates_clicked"
        case menuEnablePopup = "mac_menu_enable_popup_clicked"
        case contactSupport = "mac_contact_support_clicked"
        // Panel usage
        case searchUsed = "mac_search_used"
        case searchNoResults = "mac_search_no_results"
        case folderSelected = "mac_folder_selected"
        case navigationSucceeded = "mac_navigation_succeeded"
        case navigationFailed = "mac_navigation_failed"
        case openInFinder = "mac_open_in_finder_clicked"
        case copyPath = "mac_copy_path_clicked"
        // Permissions
        case accessibilityGranted = "mac_permission_accessibility_granted"
        case accessibilityRevoked = "mac_permission_accessibility_revoked"
        case finderGranted = "mac_permission_finder_granted"
        case permissionSettingsOpened = "mac_permission_settings_opened"
        // Auto show
        case autoShowSuppressed = "mac_auto_show_suppressed"
        case autoShowToggled = "mac_auto_show_toggled"
        case appExcluded = "mac_app_excluded"
        case exclusionRemoved = "mac_exclusion_removed"
        // Configuration
        case searchRootAdded = "mac_search_root_added"
        case searchRootRemoved = "mac_search_root_removed"
        case favoriteAdded = "mac_favorite_added"
        case favoriteRemoved = "mac_favorite_removed"
        case shortcutChanged = "mac_shortcut_changed"
        // License
        case buyClicked = "mac_buy_clicked"
        case licenseActivationSucceeded = "mac_license_activation_succeeded"
        case licenseActivationFailed = "mac_license_activation_failed"
        // Feedback
        case feedbackOpened = "mac_feedback_opened"
    }

    /// How the quick panel was brought on screen, attached to `mac_panel_opened`.
    enum PanelTrigger: String {
        case autoDialog = "auto_dialog"
        case hotkey
        case menu
        case manual
    }

    /// One-time activation steps. The matching event is sent once per
    /// installation; the sent flag is only recorded after PostHog accepts the
    /// event, so a failed send is retried on the next occurrence.
    enum Milestone: String {
        case launch
        case permissionAccessibility
        case permissionFinder
        case panelShown
        case effectiveUse

        var event: Event {
            switch self {
            case .launch: return .firstLaunch
            case .permissionAccessibility, .permissionFinder: return .firstPermissionGranted
            case .panelShown: return .firstPanelShown
            case .effectiveUse: return .firstEffectiveUse
            }
        }
    }

    // Public project ingestion key, not a personal/admin API key.
    private static let projectKey = "phc_tSzQveQy6AmVWbzopXZ7y6zuttDc5sxxgrnW9M4yNNqW"
    private static let endpoint = URL(string: "https://us.i.posthog.com/i/v0/e/")!
    private static let distinctID = anonymousID(defaults: .standard)
    /// Groups all events produced by one app run without a person profile.
    private static let sessionID = UUID().uuidString

    private enum Keys {
        static let anonymousID = "FolderBeacon.analytics.anonymousID.v1"
        static let installDate = "FolderBeacon.analytics.installDate.v1"
        static let launchCount = "FolderBeacon.analytics.launchCount.v1"
        static func occurred(_ milestone: Milestone) -> String { "FolderBeacon.analytics.occurred.\(milestone.rawValue).v1" }
        static func sent(_ milestone: Milestone) -> String { "FolderBeacon.analytics.sent.\(milestone.rawValue).v1" }
    }

    /// A random installation ID survives app launches and updates without fingerprinting.
    static func anonymousID(defaults: UserDefaults) -> String {
        if let stored = defaults.string(forKey: Keys.anonymousID), UUID(uuidString: stored) != nil {
            return "mac_" + stored
        }
        let generated = UUID().uuidString
        defaults.set(generated, forKey: Keys.anonymousID)
        return "mac_" + generated
    }

    private static let logger = Logger(subsystem: "com.yanlongchen.folderbeacon", category: "Analytics")
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 5
        return URLSession(configuration: configuration)
    }()

    /// Properties shared by every event. Do not set `$ip` or `$geoip_disable` here:
    /// PostHog uses the request IP to enrich newly received events with country/region.
    private static var standardProperties: [String: Any] {
        let defaults = UserDefaults.standard
        var properties: [String: Any] = [
            "distinct_id": distinctID,
            "$process_person_profile": false,
            "app_version": Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown",
            "macos_version": ProcessInfo.processInfo.operatingSystemVersionString,
            "session_id": sessionID,
            "launch_count": defaults.integer(forKey: Keys.launchCount)
        ]
        if let installedAt = defaults.object(forKey: Keys.installDate) as? TimeInterval {
            properties["days_since_install"] = max(0, Int((Date().timeIntervalSince1970 - installedAt) / 86_400))
        }
        return properties
    }

    /// Use bundle identifiers rather than user-editable app/window names.
    static func appLabel(bundleIdentifier: String?) -> String {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else { return "unknown" }
        switch bundleIdentifier {
        case "com.google.Chrome": return "chrome"
        case "com.apple.Safari": return "safari"
        case "org.mozilla.firefox": return "firefox"
        case "com.microsoft.edgemac": return "edge"
        case "com.apple.finder": return "finder"
        case "com.apple.dt.Xcode": return "xcode"
        case "com.microsoft.VSCode": return "vscode"
        default: return bundleIdentifier.lowercased()
        }
    }

    /// Counts an app launch, stamps the install date on first run and reports
    /// the daily activity event that anchors retention and the activation funnel.
    static func recordAppLaunched(accessibilityTrusted: Bool) {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Keys.installDate) == nil {
            defaults.set(Date().timeIntervalSince1970, forKey: Keys.installDate)
        }
        let launchCount = defaults.integer(forKey: Keys.launchCount) + 1
        defaults.set(launchCount, forKey: Keys.launchCount)
        let isFirst = recordMilestone(.launch)
        capture(.appLaunched, properties: [
            "is_first_launch": isFirst,
            "accessibility_trusted": accessibilityTrusted
        ])
    }

    /// Reports a one-time activation milestone. Returns whether this call marks
    /// the first occurrence, so callers can mirror it as an `is_first` property
    /// on the matching recurring event. If the send fails, the milestone is
    /// attempted again the next time the same step is observed.
    @discardableResult
    static func recordMilestone(_ milestone: Milestone, useApp: String? = nil, properties extra: [String: Any] = [:]) -> Bool {
        let defaults = UserDefaults.standard
        let isFirst = !defaults.bool(forKey: Keys.occurred(milestone))
        if isFirst { defaults.set(true, forKey: Keys.occurred(milestone)) }
        guard isFirst || !defaults.bool(forKey: Keys.sent(milestone)) else { return isFirst }
        send(event: milestone.event.rawValue, properties: eventProperties(useApp: useApp, extra: extra)) { accepted in
            if accepted { UserDefaults.standard.set(true, forKey: Keys.sent(milestone)) }
        }
        return isFirst
    }

    static func capture(_ event: Event, useApp: String? = nil, properties extra: [String: Any] = [:]) {
        send(event: event.rawValue, properties: eventProperties(useApp: useApp, extra: extra))
    }

    private static func eventProperties(useApp: String?, extra: [String: Any]) -> [String: Any] {
        var properties = standardProperties
        if let useApp { properties["use_app"] = useApp }
        extra.forEach { properties[$0.key] = $0.value }
#if DEBUG
        properties["debug"] = true
#endif
        return properties
    }

    private static func send(event: String, properties: [String: Any], completion: ((Bool) -> Void)? = nil) {
        let payload: [String: Any] = [
            "api_key": projectKey,
            "event": event,
            "properties": properties
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            completion?(false)
            return
        }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        // Best effort; analytics never blocks UI or writes events to disk.
        let logger = logger
        logger.info("Sending PostHog event: \(event, privacy: .public)")
        session.dataTask(with: request) { _, response, error in
            // Log only fixed event names, HTTP status and numeric transport errors.
            // Never print the payload, key, server body or URL from an error.
            if let error {
                let code = (error as NSError).code
                logger.error("PostHog transport failed: \(event, privacy: .public), code=\(code)")
                completion?(false)
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) {
                logger.info("PostHog accepted: \(event, privacy: .public), HTTP \(status)")
                completion?(true)
            } else {
                logger.error("PostHog rejected: \(event, privacy: .public), HTTP \(status)")
                completion?(false)
            }
        }.resume()
    }

    /// Sends feedback only after an explicit user submission. Content is intentionally
    /// not logged locally and is capped to keep a single event reasonably sized.
    static func captureFeedback(kind: String, incompatibleApp: String?, message: String) {
        let trimmedMessage = String(message.trimmingCharacters(in: .whitespacesAndNewlines).prefix(4_000))
        guard !trimmedMessage.isEmpty else { return }

        var properties = standardProperties
        properties.merge([
            "feedback_type": kind,
            "feedback_message": trimmedMessage
        ], uniquingKeysWith: { _, new in new })
        if let incompatibleApp {
            let trimmedApp = String(incompatibleApp.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
            if !trimmedApp.isEmpty { properties["incompatible_app"] = trimmedApp }
        }
#if DEBUG
        properties["debug"] = true
#endif
        let payload: [String: Any] = [
            "api_key": projectKey,
            "event": "mac_feedback_submitted",
            "properties": properties
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let logger = logger
        session.dataTask(with: request) { _, response, error in
            // User-provided feedback must never appear in device logs.
            if let error {
                logger.error("PostHog feedback transport failed, code=\((error as NSError).code)")
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if !(200..<300).contains(status) {
                logger.error("PostHog feedback rejected, HTTP \(status)")
            }
        }.resume()
    }
}
