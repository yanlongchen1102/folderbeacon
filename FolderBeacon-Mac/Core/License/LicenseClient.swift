import Foundation

enum LicenseClientError: Error, Equatable {
    case invalidLicense
    case licenseRevoked
    case licenseSuspended
    case deviceLimitReached
    case deviceNotActivated
    case rateLimited
    case network
    case serverError(String)

    init(code: String) {
        switch code {
        case "invalid_license": self = .invalidLicense
        case "license_revoked": self = .licenseRevoked
        case "license_suspended": self = .licenseSuspended
        case "device_limit_reached": self = .deviceLimitReached
        case "device_not_activated": self = .deviceNotActivated
        case "rate_limited": self = .rateLimited
        default: self = .serverError(code)
        }
    }

    /// Fixed label for analytics; server-provided text is never included.
    var analyticsReason: String {
        switch self {
        case .invalidLicense: return "invalid_license"
        case .licenseRevoked: return "license_revoked"
        case .licenseSuspended: return "license_suspended"
        case .deviceLimitReached: return "device_limit_reached"
        case .deviceNotActivated: return "device_not_activated"
        case .rateLimited: return "rate_limited"
        case .network: return "network"
        case .serverError: return "server_error"
        }
    }

    @MainActor var localizedMessage: String {
        switch self {
        case .invalidLicense: return L10n.string("This license key is not valid.")
        case .licenseRevoked: return L10n.string("This license has been refunded or revoked.")
        case .licenseSuspended: return L10n.string("This license is suspended. Contact support.")
        case .deviceLimitReached: return L10n.string("This license is already active on the maximum number of Macs. Deactivate it on another Mac first.")
        case .deviceNotActivated: return L10n.string("This Mac is not activated on this license.")
        case .rateLimited: return L10n.string("Too many attempts. Please try again in a minute.")
        case .network: return L10n.string("Could not reach the license server. Check your internet connection.")
        case .serverError: return L10n.string("The license server returned an unexpected error.")
        }
    }
}

struct LicenseClient {
    var baseURL: URL
    private let session: URLSession

    init(baseURL: URL) {
        self.baseURL = baseURL
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        self.session = URLSession(configuration: config)
    }

    private func post(_ path: String, body: [String: String]) async throws -> [String: Any] {
        var request = URLRequest(url: baseURL.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch { throw LicenseClientError.network }
        guard let http = response as? HTTPURLResponse else { throw LicenseClientError.network }
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard (200..<300).contains(http.statusCode) else {
            if let code = json?["error"] as? String { throw LicenseClientError(code: code) }
            throw LicenseClientError.serverError("HTTP \(http.statusCode)")
        }
        return json ?? [:]
    }

    /// Returns the issued activation token on success.
    func activate(licenseKey: String, deviceHash: String, deviceName: String, appVersion: String) async throws -> String {
        let json = try await post("/v1/licenses/activate", body: [
            "licenseKey": licenseKey,
            "deviceId": deviceHash,
            "deviceName": deviceName,
            "appVersion": appVersion,
        ])
        guard let token = json["token"] as? String else { throw LicenseClientError.serverError("missing token") }
        return token
    }

    func validate(licenseKey: String, deviceHash: String) async throws -> String {
        let json = try await post("/v1/licenses/validate", body: [
            "licenseKey": licenseKey,
            "deviceId": deviceHash,
        ])
        guard let token = json["token"] as? String else { throw LicenseClientError.serverError("missing token") }
        return token
    }

    func deactivate(licenseKey: String, deviceHash: String) async throws {
        _ = try await post("/v1/licenses/deactivate", body: [
            "licenseKey": licenseKey,
            "deviceId": deviceHash,
        ])
    }
}
