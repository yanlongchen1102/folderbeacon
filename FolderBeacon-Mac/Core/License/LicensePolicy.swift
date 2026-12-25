import Foundation

enum LicenseState: Equatable {
    case legacy
    case trial(endsAt: Date)
    case trialExpired
    case licensed(maskedKey: String)
    case verificationRequired

    var isUnlocked: Bool {
        switch self {
        case .legacy, .trial, .licensed: return true
        case .trialExpired, .verificationRequired: return false
        }
    }

    /// Fixed label for analytics; never includes the license key.
    var analyticsLabel: String {
        switch self {
        case .legacy: return "legacy"
        case .trial: return "trial"
        case .trialExpired: return "trial_expired"
        case .licensed: return "licensed"
        case .verificationRequired: return "verification_required"
        }
    }

    func trialDaysLeft(relativeTo now: Date = .now) -> Int? {
        guard case .trial(let endsAt) = self else { return nil }
        return max(0, Int(ceil(endsAt.timeIntervalSince(now) / 86_400)))
    }
}

enum LicensePolicy {
    static let trialLength: TimeInterval = 14 * 86_400

    static func trialEnds(at startedAt: Date) -> Date {
        startedAt.addingTimeInterval(trialLength)
    }

    static func evaluate(
        now: Date,
        trialStartedAt: Date?,
        isLegacy: Bool,
        hasValidToken: Bool,
        hasStoredLicenseWithExpiredToken: Bool,
        maskedKey: String?
    ) -> LicenseState {
        if hasValidToken, let maskedKey { return .licensed(maskedKey: maskedKey) }
        if isLegacy { return .legacy }
        if hasStoredLicenseWithExpiredToken { return .verificationRequired }
        if let trialStartedAt, now < trialEnds(at: trialStartedAt) {
            return .trial(endsAt: trialEnds(at: trialStartedAt))
        }
        return .trialExpired
    }

    static func maskedKey(_ key: String) -> String {
        let cleaned = key.uppercased().filter { $0.isLetter || $0.isNumber }
        guard cleaned.count >= 10 else { return key }
        let first = String(cleaned.prefix(7)) // "FB" + first 5
        let last = String(cleaned.suffix(5))
        return "\(first)-•••••-•••••-\(last)"
    }
}
