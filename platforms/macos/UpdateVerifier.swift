import Foundation
import Security

// MARK: - Errors

enum UpdateVerificationError: LocalizedError, Equatable {
    /// The running app has no Team ID (ad-hoc build), so there is nothing to pin updates to
    case hostNotTeamSigned
    case malformedIdentity
    case invalidSignature(OSStatus)
    case notNewer(String)

    var errorDescription: String? {
        switch self {
        case .hostNotTeamSigned:
            "Bản này không được ký bằng Developer ID nên không thể tự cập nhật"
        case .malformedIdentity:
            "Thông tin chữ ký của ứng dụng không hợp lệ"
        case let .invalidSignature(status):
            "Chữ ký của bản cập nhật không hợp lệ (mã \(status))"
        case let .notNewer(version):
            "Bản cập nhật (\(version)) không mới hơn bản đang dùng"
        }
    }
}

// MARK: - Update Verifier

/// Accepts an update only if it is a newer version of the same app,
/// signed with a Developer ID certificate of the same team as the running app.
struct UpdateVerifier {
    let bundleID: String
    let teamID: String
    let currentVersion: String

    /// Build a verifier pinned to the identity of the running app
    static func forRunningApp() throws -> UpdateVerifier {
        guard let bundleID = Bundle.main.bundleIdentifier, let teamID = runningTeamID() else {
            throw UpdateVerificationError.hostNotTeamSigned
        }
        return UpdateVerifier(bundleID: bundleID, teamID: teamID, currentVersion: AppMetadata.version)
    }

    func verify(appAt url: URL) throws {
        let text = try Self.requirementText(bundleID: bundleID, teamID: teamID)
        var requirement: SecRequirement?
        try Self.check(SecRequirementCreateWithString(text as CFString, [], &requirement))

        var code: SecStaticCode?
        try Self.check(SecStaticCodeCreateWithPath(url as CFURL, [], &code))
        guard let code, let requirement else {
            throw UpdateVerificationError.invalidSignature(errSecInternalError)
        }

        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        try Self.check(SecStaticCodeCheckValidity(code, flags, requirement))

        // Info.plist is sealed by the signature checked above
        let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist"))
        let version = info?["CFBundleShortVersionString"] as? String ?? ""
        guard Self.isNewer(version, than: currentVersion) else {
            throw UpdateVerificationError.notNewer(version)
        }
    }

    /// Designated requirement: Developer ID Application certificate, same team, same bundle ID.
    /// Inputs are restricted to identifier characters so they cannot alter the expression.
    static func requirementText(bundleID: String, teamID: String) throws -> String {
        guard bundleID.range(of: "^[A-Za-z0-9.-]+$", options: .regularExpression) != nil,
              teamID.range(of: "^[A-Z0-9]{10}$", options: .regularExpression) != nil
        else {
            throw UpdateVerificationError.malformedIdentity
        }
        return [
            "anchor apple generic",
            "identifier \"\(bundleID)\"",
            "certificate 1[field.1.2.840.113635.100.6.2.6] exists",
            "certificate leaf[field.1.2.840.113635.100.6.1.13] exists",
            "certificate leaf[subject.OU] = \"\(teamID)\"",
        ].joined(separator: " and ")
    }

    static func isNewer(_ version: String, than current: String) -> Bool {
        current.withCString { currentPtr in
            version.withCString { version_has_update(currentPtr, $0) == 1 }
        }
    }

    private static func runningTeamID() -> String? {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(
                  staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info
              ) == errSecSuccess
        else { return nil }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }

    private static func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw UpdateVerificationError.invalidSignature(status) }
    }
}
