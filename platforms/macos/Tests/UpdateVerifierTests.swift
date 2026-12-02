@testable import CustomTelex
import XCTest

final class UpdateVerifierTests: XCTestCase {
    private let finder = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
    private var tempDir: URL!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: tempDir)
    }

    // MARK: - Requirement

    func testRequirementPinsBundleAndTeam() throws {
        let text = try UpdateVerifier.requirementText(bundleID: "io.github.sonnyphamcodelink.CustomTelex", teamID: "ABCDE12345")

        XCTAssertTrue(text.contains("anchor apple generic"))
        XCTAssertTrue(text.contains("identifier \"io.github.sonnyphamcodelink.CustomTelex\""))
        XCTAssertTrue(text.contains("certificate leaf[subject.OU] = \"ABCDE12345\""))
    }

    func testRequirementRejectsInjection() {
        XCTAssertThrowsError(try UpdateVerifier.requirementText(bundleID: "a\" or true", teamID: "ABCDE12345"))
        XCTAssertThrowsError(try UpdateVerifier.requirementText(bundleID: "org.x", teamID: "A\" or always"))
        XCTAssertThrowsError(try UpdateVerifier.requirementText(bundleID: "org.x", teamID: ""))
    }

    // MARK: - Verification

    func testRejectsValidAppFromAnotherPublisher() {
        let verifier = UpdateVerifier(bundleID: "com.apple.finder", teamID: "ABCDE12345", currentVersion: "0.0.1")

        assertInvalidSignature(try verifier.verify(appAt: finder))
    }

    func testRejectsUnsignedApp() throws {
        let app = tempDir.appendingPathComponent("CustomTelex.app")
        try FileManager.default.createDirectory(
            at: app.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true
        )
        let verifier = UpdateVerifier(bundleID: "io.github.sonnyphamcodelink.CustomTelex", teamID: "ABCDE12345", currentVersion: "0.0.1")

        assertInvalidSignature(try verifier.verify(appAt: app))
    }

    func testRejectsAdHocSignedCopyOfThisApp() {
        // The test host is ad-hoc signed and must never satisfy a team requirement
        let verifier = UpdateVerifier(
            bundleID: Bundle.main.bundleIdentifier ?? "", teamID: "ABCDE12345", currentVersion: "0.0.1"
        )

        assertInvalidSignature(try verifier.verify(appAt: Bundle.main.bundleURL))
    }

    func testAdHocHostCannotCreateVerifier() {
        XCTAssertThrowsError(try UpdateVerifier.forRunningApp()) {
            XCTAssertEqual($0 as? UpdateVerificationError, .hostNotTeamSigned)
        }
    }

    // MARK: - Version

    func testRejectsDowngradeAndSameVersion() {
        XCTAssertFalse(UpdateVerifier.isNewer("1.0.0", than: "1.0.1"))
        XCTAssertFalse(UpdateVerifier.isNewer("1.0.1", than: "1.0.1"))
        XCTAssertFalse(UpdateVerifier.isNewer("garbage", than: "1.0.1"))
        XCTAssertTrue(UpdateVerifier.isNewer("1.0.2", than: "1.0.1"))
    }

    // MARK: - Download URL

    func testOnlyTrustsReleaseAssetsOfTheRepository() throws {
        let good = "https://github.com/sonnyphamcodelink/custom-telex/releases/download/v1.0.0/CustomTelex.dmg"
        let bad = [
            "http://github.com/sonnyphamcodelink/custom-telex/releases/download/v1/CustomTelex.dmg",
            "https://github.com.evil.example/sonnyphamcodelink/custom-telex/releases/download/v1/a.dmg",
            "https://evil.example/sonnyphamcodelink/custom-telex/releases/download/v1/a.dmg",
            "https://github.com/evil/custom-telex/releases/download/v1/a.dmg",
            "https://github.com/sonnyphamcodelink/custom-telex/releases/download/../../../../evil/a.dmg",
            "https://user@github.com/sonnyphamcodelink/custom-telex/releases/download/v1/a.dmg",
            "file:///sonnyphamcodelink/custom-telex/releases/download/v1/a.dmg",
        ]

        XCTAssertTrue(try UpdateChecker.isTrustedDownloadURL(XCTUnwrap(URL(string: good))))
        for url in bad {
            XCTAssertFalse(try UpdateChecker.isTrustedDownloadURL(XCTUnwrap(URL(string: url))), url)
        }
    }

    private func assertInvalidSignature(_ expression: @autoclosure () throws -> Void, line: UInt = #line) {
        XCTAssertThrowsError(try expression(), line: line) {
            guard case .invalidSignature = $0 as? UpdateVerificationError else {
                return XCTFail("Unexpected error: \($0)", line: line)
            }
        }
    }
}
