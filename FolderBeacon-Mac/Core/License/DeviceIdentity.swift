import CryptoKit
import Foundation
import IOKit

enum DeviceIdentity {
    /// Lowercase hex SHA-256 of a namespaced IOPlatformUUID — matches the
    /// server-side `^[0-9a-f]{64}$` device identifier.
    static var deviceHash: String {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        defer { IOObjectRelease(service) }
        let uuid = IORegistryEntryCreateCFProperty(service, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String ?? "unknown"
        let digest = SHA256.hash(data: Data("FolderBeacon.device.v1:\(uuid)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static var deviceName: String {
        let name = Host.current().localizedName ?? "Mac"
        return String(name.prefix(100))
    }

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }
}
