import Foundation

enum UpdateInstallError: LocalizedError {
    case diskImage
    case appMissing

    var errorDescription: String? {
        switch self {
        case .diskImage: "Không thể mở tệp cập nhật"
        case .appMissing: "Tệp cập nhật không chứa ứng dụng"
        }
    }
}

/// Installs an update from a DMG. The app is copied to a private staging folder and
/// verified there, so what is checked is exactly what gets installed.
enum UpdateInstaller {
    private static let appName = "CustomTelex.app"

    static func install(dmg: URL, replacing destination: URL, verifier: UpdateVerifier) throws {
        let fileManager = FileManager.default
        // Same volume as the destination, so the final replacement is atomic
        let staging = try fileManager.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: destination, create: true
        )
        defer { try? fileManager.removeItem(at: staging) }
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: staging.path)

        let staged = staging.appendingPathComponent(appName)
        try copyApp(from: dmg, to: staged, mountPoint: staging.appendingPathComponent("mount"))
        try verifier.verify(appAt: staged)
        // Don't carry the old app's extended attributes over to the new one
        _ = try fileManager.replaceItemAt(destination, withItemAt: staged, options: .usingNewMetadataOnly)
    }

    /// Reopen the app once the current process has exited.
    /// Values are passed as positional arguments, never interpolated into the script.
    static func relaunchAfterExit(_ app: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open \"$2\"",
            "sh", String(ProcessInfo.processInfo.processIdentifier), app.path,
        ]
        try process.run()
    }

    private static func copyApp(from dmg: URL, to staged: URL, mountPoint: URL) throws {
        try FileManager.default.createDirectory(at: mountPoint, withIntermediateDirectories: false)
        guard hdiutil([
            "attach", dmg.path, "-nobrowse", "-noautoopen", "-readonly", "-quiet", "-mountpoint", mountPoint.path,
        ]) else { throw UpdateInstallError.diskImage }
        defer {
            if !hdiutil(["detach", mountPoint.path, "-quiet"]) {
                _ = hdiutil(["detach", mountPoint.path, "-force", "-quiet"])
            }
        }

        let source = mountPoint.appendingPathComponent(appName)
        let type = try? FileManager.default.attributesOfItem(atPath: source.path)[.type] as? FileAttributeType
        guard type == .typeDirectory else { throw UpdateInstallError.appMissing }
        try FileManager.default.copyItem(at: source, to: staged)
    }

    private static func hdiutil(_ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
