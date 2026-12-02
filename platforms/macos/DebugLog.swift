import Foundation

/// Debug log of key handling. It contains keystrokes, so:
/// - it can only be turned on from this process (Settings), for the current session
/// - the file is freshly created, owner-only, in ~/Library/Logs, and deleted when turned off
final class DebugLog {
    static let shared = DebugLog(
        directory: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/CustomTelex")
    )

    let fileURL: URL
    private let directory: URL
    private let lock = NSLock()
    private var descriptor: Int32 = -1

    init(directory: URL) {
        self.directory = directory
        fileURL = directory.appendingPathComponent("debug.log")
    }

    var isEnabled: Bool {
        lock.withLock { descriptor >= 0 }
    }

    func enable() throws {
        try lock.withLock {
            guard descriptor < 0 else { return }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)

            // Never reuse an existing file: it could be a link or readable by others
            unlink(fileURL.path)
            let flags = O_WRONLY | O_APPEND | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC
            let opened = open(fileURL.path, flags, 0o600)
            guard opened >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            descriptor = opened
        }
    }

    func disable() {
        lock.withLock {
            guard descriptor >= 0 else { return }
            close(descriptor)
            descriptor = -1
            unlink(fileURL.path)
        }
    }

    func clear() {
        lock.withLock {
            guard descriptor >= 0 else { return }
            ftruncate(descriptor, 0)
        }
    }

    func write(_ line: String) {
        lock.withLock {
            guard descriptor >= 0 else { return }
            Data((line + "\n").utf8).withUnsafeBytes {
                _ = Darwin.write(descriptor, $0.baseAddress, $0.count)
            }
        }
    }

    /// Delete a log left behind by a crash, when logging is off
    func removeLeftover() {
        lock.withLock {
            guard descriptor < 0 else { return }
            unlink(fileURL.path)
        }
    }
}
