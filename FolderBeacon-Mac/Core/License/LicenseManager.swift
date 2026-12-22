import Combine

import Foundation

enum LicenseActivationError: Error, Equatable {
    case notConfigured
    case emptyKey
    case invalidToken
}

@MainActor
final class LicenseManager: ObservableObject {
    @Published private(set) var state: LicenseState

    private let keychain = LicenseKeychain.shared
    private let deviceHash = DeviceIdentity.deviceHash
    private var revalidationTimer: Timer?

    init() {
        // First launch of the licensing build: an existing 1.0.x user is
        // grandfathered forever; a brand-new user starts the 14-day trial.
        // Runs before AppDelegate writes the onboarding marker.
        if !keychain.hasLicensingMarker {
            if UserDefaults.standard.bool(forKey: "FolderBeacon.didShowGettingStarted.v1") {
                keychain.saveLegacy(true)
            } else {
                keychain.saveTrialStartedAt(.now)
            }
        }
        state = Self.computeState(keychain: keychain, deviceHash: deviceHash)
    }

    func start() {
        revalidateIfNeeded()
        revalidationTimer = Timer.scheduledTimer(withTimeInterval: 24 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.revalidateIfNeeded()
                self?.recomputeState()
            }
        }
        // Also recompute periodically so an expiring trial locks while running.
        Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.recomputeState() }
        }
    }

    private func recomputeState() {
        state = Self.computeState(keychain: keychain, deviceHash: deviceHash)
    }

    private static func computeState(keychain: LicenseKeychain, deviceHash: String) -> LicenseState {
#if DEBUG
        if let simulated = debugSimulatedState() { return simulated }
#endif
        var hasValidToken = false
        var hasExpiredLicense = false
        var masked: String?
        if let stored = keychain.storedLicense {
            masked = LicensePolicy.maskedKey(stored.licenseKey)
            if !LicenseConfiguration.isConfigured {
                hasExpiredLicense = true
            } else {
                switch LicenseToken.verify(
                    stored.token,
                    publicKeyBase64: LicenseConfiguration.publicKeyBase64,
                    deviceHash: deviceHash,
                    expectedMode: LicenseConfiguration.mode
                ) {
                case .success: hasValidToken = true
                case .failure: hasExpiredLicense = true
                }
            }
        }
        return LicensePolicy.evaluate(
            now: .now,
            trialStartedAt: keychain.trialStartedAt,
            isLegacy: keychain.isLegacy,
            hasValidToken: hasValidToken,
            hasStoredLicenseWithExpiredToken: hasExpiredLicense,
            maskedKey: masked
        )
    }

#if DEBUG
    /// `defaults write com.yanlongchen.folderbeacon FolderBeacon.license.debugSimulate <value>`
    /// forces a license state without touching Keychain markers. Values:
    /// `trialExpired`, `trial`, `trialLastDay`, `verificationRequired`, `licensed`, `legacy`.
    private static func debugSimulatedState() -> LicenseState? {
        switch UserDefaults.standard.string(forKey: "FolderBeacon.license.debugSimulate") {
        case "trialExpired": return .trialExpired
        case "trial": return .trial(endsAt: .now.addingTimeInterval(LicensePolicy.trialLength))
        case "trialLastDay": return .trial(endsAt: .now.addingTimeInterval(3600))
        case "verificationRequired": return .verificationRequired
        case "licensed": return .licensed(maskedKey: "FBABCDE-•••••-•••••-VWXYZ")
        case "legacy": return .legacy
        default: return nil
        }
    }
#endif

    func activate(key rawKey: String) async throws {
        guard LicenseConfiguration.isConfigured, let baseURL = LicenseConfiguration.apiBaseURL else {
            throw LicenseActivationError.notConfigured
        }
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw LicenseActivationError.emptyKey }
        let client = LicenseClient(baseURL: baseURL)
        let token = try await client.activate(
            licenseKey: key,
            deviceHash: deviceHash,
            deviceName: DeviceIdentity.deviceName,
            appVersion: DeviceIdentity.appVersion
        )
        keychain.save(license: StoredLicense(licenseKey: key, token: token, lastValidatedAt: .now))
        recomputeState()
        guard state.isUnlocked else { throw LicenseActivationError.invalidToken }
    }

    func deactivateThisMac() async throws {
        guard let stored = keychain.storedLicense else { return }
        if let baseURL = LicenseConfiguration.apiBaseURL {
            do {
                try await LicenseClient(baseURL: baseURL).deactivate(licenseKey: stored.licenseKey, deviceHash: deviceHash)
            } catch LicenseClientError.invalidLicense {
                // Already unknown to the server — fall through and clear locally.
            } catch {
                recomputeState()
                throw error
            }
        }
        keychain.clearLicense()
        recomputeState()
    }

    /// Called on launch and on a 24h timer. Revalidates with the server when
    /// the last check is stale or the token is close to expiring. Offline keeps
    /// working until the token itself expires.
    func revalidateIfNeeded() {
        guard let stored = keychain.storedLicense else { return }
        let stale = Date.now.timeIntervalSince(stored.lastValidatedAt) > 3 * 86_400
        var expiringSoon = false
        if LicenseConfiguration.isConfigured,
           case .success(let payload) = LicenseToken.verify(
               stored.token,
               publicKeyBase64: LicenseConfiguration.publicKeyBase64,
               deviceHash: deviceHash,
               expectedMode: LicenseConfiguration.mode
           ) {
            expiringSoon = payload.expiresAt.timeIntervalSinceNow < 7 * 86_400
        } else {
            expiringSoon = true // unverifiable or already expired — try to refresh
        }
        guard stale || expiringSoon, let baseURL = LicenseConfiguration.apiBaseURL else { return }
        Task {
            do {
                let token = try await LicenseClient(baseURL: baseURL).validate(licenseKey: stored.licenseKey, deviceHash: deviceHash)
                keychain.save(license: StoredLicense(licenseKey: stored.licenseKey, token: token, lastValidatedAt: .now))
            } catch LicenseClientError.licenseRevoked, LicenseClientError.licenseSuspended,
                    LicenseClientError.deviceNotActivated, LicenseClientError.invalidLicense {
                keychain.clearLicense()
            } catch {
                // Offline or transient: keep the current token until it expires.
            }
            recomputeState()
        }
    }
}
