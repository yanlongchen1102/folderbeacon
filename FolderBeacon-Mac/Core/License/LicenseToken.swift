import CryptoKit
import Foundation

struct LicenseTokenPayload: Equatable {
    var licenseID: String
    var deviceHash: String
    var mode: String
    var issuedAt: Date
    var expiresAt: Date
}

enum LicenseTokenError: Error, Equatable {
    case malformed
    case invalidSignature
    case badPayload
    case wrongDevice
    case wrongMode
    case expired
}

enum LicenseToken {
    /// `base64url(payload).base64url(ed25519-signature)`; the signature covers
    /// the ASCII bytes of the first segment. Verified offline with the public
    /// key embedded in the app (raw 32-byte base64).
    static func verify(
        _ token: String,
        publicKeyBase64: String,
        deviceHash: String,
        expectedMode: String,
        now: Date = .now
    ) -> Result<LicenseTokenPayload, LicenseTokenError> {
        guard let dot = token.firstIndex(of: "."),
              dot != token.startIndex,
              dot < token.index(before: token.endIndex) else { return .failure(.malformed) }
        let segment = String(token[..<dot])
        let signatureSegment = String(token[token.index(after: dot)...])
        guard let payloadData = base64urlDecode(segment),
              let signature = base64urlDecode(signatureSegment),
              let keyData = Data(base64Encoded: publicKeyBase64) else { return .failure(.malformed) }
        do {
            let key = try Curve25519.Signing.PublicKey(rawRepresentation: keyData)
            guard key.isValidSignature(signature, for: Data(segment.utf8)) else { return .failure(.invalidSignature) }
        } catch { return .failure(.invalidSignature) }
        struct Payload: Decodable { var v: Int; var lid: String; var dev: String; var mode: String; var iat: Double; var exp: Double }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: payloadData), payload.v == 1 else { return .failure(.badPayload) }
        guard payload.dev == deviceHash else { return .failure(.wrongDevice) }
        guard payload.mode == expectedMode else { return .failure(.wrongMode) }
        let expiresAt = Date(timeIntervalSince1970: payload.exp)
        guard expiresAt > now else { return .failure(.expired) }
        return .success(LicenseTokenPayload(
            licenseID: payload.lid,
            deviceHash: payload.dev,
            mode: payload.mode,
            issuedAt: Date(timeIntervalSince1970: payload.iat),
            expiresAt: expiresAt
        ))
    }

    private static func base64urlDecode(_ string: String) -> Data? {
        var base64 = string.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder != 0 { base64 += String(repeating: "=", count: 4 - remainder) }
        return Data(base64Encoded: base64)
    }
}
