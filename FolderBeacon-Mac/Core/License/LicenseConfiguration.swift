import Foundation

/// Server configuration: Info.plist values, overridable in DEBUG builds via
/// UserDefaults (`FolderBeacon.license.apiBaseURL`, `.publicKey`, `.mode`) so a
/// debug build can point at https://api-test.folderbeacon.com.
enum LicenseConfiguration {
    static var apiBaseURL: URL? {
#if DEBUG
        if let override = UserDefaults.standard.string(forKey: "FolderBeacon.license.apiBaseURL"),
           let url = URL(string: override), url.scheme == "https" { return url }
#endif
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "FBLicenseAPIBaseURL") as? String,
              let url = URL(string: raw), url.scheme == "https" else { return nil }
        return url
    }

    static var mode: String {
#if DEBUG
        if let override = UserDefaults.standard.string(forKey: "FolderBeacon.license.mode"), !override.isEmpty { return override }
#endif
        return Bundle.main.object(forInfoDictionaryKey: "FBLicenseMode") as? String ?? "prod"
    }

    static var publicKeyBase64: String {
#if DEBUG
        if let override = UserDefaults.standard.string(forKey: "FolderBeacon.license.publicKey"), !override.isEmpty { return override }
#endif
        return Bundle.main.object(forInfoDictionaryKey: "FBLicensePublicKey") as? String ?? ""
    }

    static var isConfigured: Bool {
        apiBaseURL != nil && !publicKeyBase64.isEmpty
    }
}
