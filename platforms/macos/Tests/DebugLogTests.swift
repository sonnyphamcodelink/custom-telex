@testable import CustomTelex
import XCTest

final class DebugLogTests: XCTestCase {
    private var dir: URL!
    private var log: DebugLog!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        log = DebugLog(directory: dir)
    }

    override func tearDown() {
        log.disable()
        try? FileManager.default.removeItem(at: dir)
    }

    func testIsDisabledByDefaultAndWritesNothing() {
        log.write("secret")

        XCTAssertFalse(log.isEnabled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: log.fileURL.path))
    }

    func testCreatingTheFileExternallyDoesNotEnableLogging() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data().write(to: log.fileURL)

        log.write("secret")

        XCTAssertFalse(log.isEnabled)
        XCTAssertEqual(try Data(contentsOf: log.fileURL).count, 0)
    }

    func testDefaultLocationIsNotInTmp() {
        XCTAssertTrue(DebugLog.shared.fileURL.path.hasPrefix(NSHomeDirectory() + "/Library/Logs/"))
    }

    func testFileAndDirectoryAreOwnerOnly() throws {
        try log.enable()

        XCTAssertEqual(try mode(log.fileURL), 0o600)
        XCTAssertEqual(try mode(dir), 0o700)
    }

    func testTightensLooseExistingPermissions() throws {
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o755]
        )
        FileManager.default.createFile(
            atPath: log.fileURL.path, contents: nil, attributes: [.posixPermissions: 0o644]
        )

        try log.enable()

        XCTAssertEqual(try mode(log.fileURL), 0o600)
        XCTAssertEqual(try mode(dir), 0o700)
    }

    func testRefusesSymlinkedFile() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let target = dir.appendingPathComponent("target")
        try Data().write(to: target)
        try FileManager.default.createSymbolicLink(at: log.fileURL, withDestinationURL: target)

        try log.enable()
        log.write("secret")

        XCTAssertEqual(try Data(contentsOf: target).count, 0)
    }

    func testWriteClearAndDisable() throws {
        try log.enable()
        log.write("a")
        log.write("b")
        XCTAssertEqual(try String(contentsOf: log.fileURL, encoding: .utf8), "a\nb\n")

        log.clear()
        log.write("c")
        XCTAssertEqual(try String(contentsOf: log.fileURL, encoding: .utf8), "c\n")

        log.disable()
        XCTAssertFalse(log.isEnabled)
        XCTAssertFalse(FileManager.default.fileExists(atPath: log.fileURL.path))
    }

    func testRemoveLeftoverDeletesLogFromPreviousRun() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: log.fileURL)

        log.removeLeftover()

        XCTAssertFalse(FileManager.default.fileExists(atPath: log.fileURL.path))
    }

    private func mode(_ url: URL) throws -> Int {
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        return try XCTUnwrap(attrs[.posixPermissions] as? Int)
    }
}
