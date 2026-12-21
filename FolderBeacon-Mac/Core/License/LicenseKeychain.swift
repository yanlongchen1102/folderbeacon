import Foundation
import Security

struct StoredLicense: Codable, Equatable {
    var licenseKey: String
    var token: String
    var lastValidatedAt: Date
}

enum KeychainReadResult {
    case found(Data)
    case notFound
    case failed(OSStatus)
}

/// Generic-password Keychain items so the license and trial markers survive an
/// app reinstall. The UserDefaults mirror is only consulted when the Keychain
/// itself fails — a missing item must never fall back, otherwise a user could
/// plant mirror values with `defaults write` to spoof the legacy marker.
final class LicenseKeychain {
    static let shared = LicenseKeychain()
    private let service = "com.yanlongchen.folderbeacon.license"
    private let defaults = UserDefaults.standard

    private enum Account: String {
        case license, trialStartedAt, legacy
        var defaultsKey: String { "FolderBeacon.license.keychain.\(rawValue)" }
    }

    /// Fallback decision shared by every getter: only a real Keychain failure
    /// uses the mirror; `.notFound` always wins over the mirror.
    static func resolve<T>(_ read: KeychainReadResult, mirror: () -> T?, decode: (Data) -> T?) -> T? {
        switch read {
        case .found(let data): return decode(data)
        case .failed: return mirror()
        case .notFound: return nil
        }
    }

    // MARK: - Stored license

    var storedLicense: StoredLicense? {
        let decode = { try? JSONDecoder().decode(StoredLicense.self, from: $0) }
        return Self.resolve(read(.license), mirror: {
            defaults.data(forKey: Account.license.defaultsKey).flatMap(decode)
        }, decode: decode)
    }

    func save(license: StoredLicense) {
        guard let data = try? JSONEncoder().encode(license) else { return }
        write(data, account: .license)
        defaults.set(data, forKey: Account.license.defaultsKey)
    }

    func clearLicense() {
        delete(.license)
        defaults.removeObject(forKey: Account.license.defaultsKey)
    }

    // MARK: - Trial start

    var trialStartedAt: Date? {
        Self.resolve(read(.trialStartedAt), mirror: {
            defaults.object(forKey: Account.trialStartedAt.defaultsKey) as? Date
        }, decode: {
            try? JSONDecoder().decode(Date.self, from: $0)
        })
    }

    func saveTrialStartedAt(_ date: Date) {
        guard let data = try? JSONEncoder().encode(date) else { return }
        write(data, account: .trialStartedAt)
        defaults.set(date, forKey: Account.trialStartedAt.defaultsKey)
    }

    // MARK: - Legacy marker

    static func isLegacy(trial: KeychainReadResult, legacy: KeychainReadResult, mirror: () -> Bool) -> Bool {
        // A real Keychain trial marker always wins: legacy and trial are
        // mutually exclusive and only one is ever written.
        if case .found = trial { return false }
        return resolve(legacy, mirror: mirror, decode: {
            (try? JSONDecoder().decode(Bool.self, from: $0)) ?? false
        }) ?? false
    }

    var isLegacy: Bool {
        Self.isLegacy(trial: read(.trialStartedAt), legacy: read(.legacy), mirror: {
            defaults.bool(forKey: Account.legacy.defaultsKey)
        })
    }

    func saveLegacy(_ value: Bool) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        write(data, account: .legacy)
        defaults.set(value, forKey: Account.legacy.defaultsKey)
    }

    /// True once any licensing marker (trial start or legacy flag) exists — the
    /// legacy-vs-trial decision is only made the first time this runs.
    var hasLicensingMarker: Bool {
        let trial = read(.trialStartedAt)
        let legacy = read(.legacy)
        if case .found = trial { return true }
        if case .found = legacy { return true }
        if case .failed = trial, defaults.object(forKey: Account.trialStartedAt.defaultsKey) != nil { return true }
        if case .failed = legacy, defaults.object(forKey: Account.legacy.defaultsKey) != nil { return true }
        return false
    }

    // MARK: - Keychain primitives

    private func query(_ account: Account) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account.rawValue,
        ]
    }

    private func read(_ account: Account) -> KeychainReadResult {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        switch SecItemCopyMatching(q as CFDictionary, &item) {
        case errSecSuccess:
            if let data = item as? Data { return .found(data) }
            return .failed(errSecInternalError)
        case errSecItemNotFound:
            return .notFound
        case let status:
            return .failed(status)
        }
    }

    private func write(_ data: Data, account: Account) {
        var q = query(account)
        SecItemDelete(q as CFDictionary)
        q[kSecValueData as String] = data
        SecItemAdd(q as CFDictionary, nil)
    }

    private func delete(_ account: Account) {
        SecItemDelete(query(account) as CFDictionary)
    }
}
