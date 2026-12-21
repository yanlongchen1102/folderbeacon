import Foundation
import Security

struct StoredLicense: Codable, Equatable {
    var licenseKey: String
    var token: String
    var lastValidatedAt: Date
}

/// Generic-password Keychain items so the license and trial markers survive an
/// app reinstall. Every write also mirrors to UserDefaults as a fallback.
final class LicenseKeychain {
    static let shared = LicenseKeychain()
    private let service = "com.yanlongchen.folderbeacon.license"
    private let defaults = UserDefaults.standard

    private enum Account: String {
        case license, trialStartedAt, legacy
        var defaultsKey: String { "FolderBeacon.license.keychain.\(rawValue)" }
    }

    // MARK: - Stored license

    var storedLicense: StoredLicense? {
        if let data = read(.license), let license = try? JSONDecoder().decode(StoredLicense.self, from: data) {
            return license
        }
        if let data = defaults.data(forKey: Account.license.defaultsKey),
           let license = try? JSONDecoder().decode(StoredLicense.self, from: data) {
            return license
        }
        return nil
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
        if let data = read(.trialStartedAt), let value = try? JSONDecoder().decode(Date.self, from: data) { return value }
        return defaults.object(forKey: Account.trialStartedAt.defaultsKey) as? Date
    }

    func saveTrialStartedAt(_ date: Date) {
        guard let data = try? JSONEncoder().encode(date) else { return }
        write(data, account: .trialStartedAt)
        defaults.set(date, forKey: Account.trialStartedAt.defaultsKey)
    }

    // MARK: - Legacy marker

    var isLegacy: Bool {
        if let data = read(.legacy), let value = try? JSONDecoder().decode(Bool.self, from: data) { return value }
        return defaults.bool(forKey: Account.legacy.defaultsKey)
    }

    func saveLegacy(_ value: Bool) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        write(data, account: .legacy)
        defaults.set(value, forKey: Account.legacy.defaultsKey)
    }

    /// True once any licensing marker (trial start or legacy flag) exists — the
    /// legacy-vs-trial decision is only made the first time this runs.
    var hasLicensingMarker: Bool {
        read(.trialStartedAt) != nil || read(.legacy) != nil
            || defaults.object(forKey: Account.trialStartedAt.defaultsKey) != nil
            || defaults.object(forKey: Account.legacy.defaultsKey) != nil
    }

    // MARK: - Keychain primitives

    private func query(_ account: Account) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account.rawValue,
        ]
    }

    private func read(_ account: Account) -> Data? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess else { return nil }
        return item as? Data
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
