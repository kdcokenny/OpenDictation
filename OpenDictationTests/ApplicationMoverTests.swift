import XCTest
@testable import OpenDictation

final class ApplicationMoverTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("ApplicationMoverTests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testFailedCopyKeepsTheInstalledApp() throws {
        let installed = try makeApp("Installed.app", contents: "installed")

        let unreadable = try makeApp("Unreadable.app", contents: "new")
        let executable = unreadable.appendingPathComponent("executable")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: executable.path)
        let stagingBefore = try stagingDirectories(nextTo: installed)

        XCTAssertThrowsError(try ApplicationMover.installAppBundle(from: unreadable, to: installed))

        XCTAssertEqual(try contents(of: installed), "installed")
        XCTAssertEqual(try stagingDirectories(nextTo: installed), stagingBefore)
    }

    func testInstallReplacesTheExistingApp() throws {
        let installed = try makeApp("Installed.app", contents: "old")
        let source = try makeApp("New.app", contents: "new")

        try ApplicationMover.installAppBundle(from: source, to: installed)

        XCTAssertEqual(try contents(of: installed), "new")
        XCTAssertEqual(try contents(of: source), "new")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 2)
    }

    func testInstallWorksWithoutAnExistingApp() throws {
        let source = try makeApp("New.app", contents: "new")
        let destination = directory.appendingPathComponent("Installed.app")

        try ApplicationMover.installAppBundle(from: source, to: destination)

        XCTAssertEqual(try contents(of: destination), "new")
    }

    /// The system keeps staging directories together, so list the siblings of a fresh one.
    private func stagingDirectories(nextTo destination: URL) throws -> Set<String> {
        let probe = try FileManager.default.url(
            for: .itemReplacementDirectory,
            in: .userDomainMask,
            appropriateFor: destination.deletingLastPathComponent(),
            create: true
        )
        try FileManager.default.removeItem(at: probe)
        return Set(try FileManager.default.contentsOfDirectory(atPath: probe.deletingLastPathComponent().path))
    }

    private func makeApp(_ name: String, contents: String) throws -> URL {
        let app = directory.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: app.appendingPathComponent("executable"))
        return app
    }

    private func contents(of app: URL) throws -> String {
        try String(contentsOf: app.appendingPathComponent("executable"), encoding: .utf8)
    }
}
