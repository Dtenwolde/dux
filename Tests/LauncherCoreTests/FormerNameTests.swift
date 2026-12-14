// A copy that was installed as DuckDB.app, the bundle's name up to 0.1.13, becomes DUX.app
// (Sources/LauncherCore/InstallLocation.swift, "the name the bundle had before"): when the
// bundle is renamed, when it is left alone, and that the rename touches nothing in it.
import Foundation
import Testing
@testable import LauncherCore

private final class Home {
    let url: URL
    init() throws {
        // (The path as the code under test writes it: standardized.)
        let made = FileManager.default.temporaryDirectory.appendingPathComponent("former-name-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: made.appendingPathComponent("Applications"), withIntermediateDirectories: true)
        url = URL(fileURLWithPath: (made.path as NSString).standardizingPath, isDirectory: true)
    }
    deinit { try? FileManager.default.removeItem(at: url) }
    var applications: URL { url.appendingPathComponent("Applications", isDirectory: true) }

    /// A stand-in for the app's bundle: an Info.plist with the identifier, and one file to tell copies apart.
    @discardableResult
    func makeApp(_ name: String, in folder: URL? = nil, identifier: String = AppIdentity.bundleIdentifier, content: String = "one") throws -> URL {
        let app = (folder ?? applications).appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        try (["CFBundleIdentifier": identifier] as NSDictionary).write(to: app.appendingPathComponent("Contents/Info.plist"))
        try Data(content.utf8).write(to: app.appendingPathComponent("Contents/MacOS/DuckDB"))
        return app
    }

    func target(_ bundle: URL, translocated: Bool = false) -> Result<URL, InstallLocation.KeepsName> {
        InstallLocation.renameTarget(bundlePath: bundle.path, homeDirectory: url.path, isTranslocated: translocated)
    }
}

@Suite struct TheBundleTakesItsNewName {
    @Test func anInstalledDuckDBAppBecomesDUXAppBesideItself() throws {
        let home = try Home()
        let old = try home.makeApp("DuckDB.app")
        let target = try home.target(old).get()
        #expect(target.path == home.applications.appendingPathComponent("DUX.app").path)
        try InstallLocation.rename(bundle: old, to: target)
        // One bundle, under the new name, with what was in it.
        #expect(try FileManager.default.contentsOfDirectory(atPath: home.applications.path) == ["DUX.app"])
        #expect(try String(contentsOf: target.appendingPathComponent("Contents/MacOS/DuckDB"), encoding: .utf8) == "one")
        // And then there is nothing left to do.
        #expect(home.target(target) == .failure(.notTheFormerName))
    }

    @Test func onlyAnInstalledCopyUnderTheOldNameIsRenamed() throws {
        let home = try Home()
        // Under the new name already, or under a name somebody gave it.
        #expect(home.target(try home.makeApp("DUX.app")) == .failure(.notTheFormerName))
        #expect(home.target(try home.makeApp("DuckDB 2.app")) == .failure(.notTheFormerName))
        // In a build folder, on a disk image, translocated: left alone.
        let build = home.url.appendingPathComponent("build", isDirectory: true)
        #expect(home.target(try home.makeApp("DuckDB.app", in: build)) == .failure(.notInstalled))
        #expect(InstallLocation.renameTarget(bundlePath: "/Volumes/DuckDB 0.1.13/DuckDB.app", homeDirectory: home.url.path, isTranslocated: false) == .failure(.notInstalled))
        #expect(InstallLocation.renameTarget(bundlePath: "/Applications/DuckDB.app", homeDirectory: home.url.path, isTranslocated: true) == .failure(.notInstalled))
    }

    @Test func nothingIsEverReplaced() throws {
        let home = try Home()
        let old = try home.makeApp("DuckDB.app", content: "old")
        let new = try home.makeApp("DUX.app", content: "new")
        #expect(home.target(old) == .failure(.newNameIsTaken(new.path)))
        // Also when it is asked for all the same: the rename itself refuses a name that is taken.
        #expect(throws: (any Error).self) { try InstallLocation.rename(bundle: old, to: new) }
        #expect(try String(contentsOf: new.appendingPathComponent("Contents/MacOS/DuckDB"), encoding: .utf8) == "new")
        #expect(try String(contentsOf: old.appendingPathComponent("Contents/MacOS/DuckDB"), encoding: .utf8) == "old")
        // A link of the new name that points at nothing is a name that is taken, too.
        try FileManager.default.removeItem(at: new)
        try FileManager.default.createSymbolicLink(atPath: new.path, withDestinationPath: "/nowhere/DUX.app")
        #expect(home.target(old) == .failure(.newNameIsTaken(new.path)))
    }

    @Test func aLinkAndAFolderThatCannotBeWrittenToAreLeftAlone() throws {
        let home = try Home()
        let elsewhere = try home.makeApp("DuckDB.app", in: home.url.appendingPathComponent("tools", isDirectory: true))
        let link = home.applications.appendingPathComponent("DuckDB.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: elsewhere)
        #expect(home.target(link) == .failure(.isALink))
        try FileManager.default.removeItem(at: link)

        let old = try home.makeApp("DuckDB.app")
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: home.applications.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: home.applications.path) }
        #expect(home.target(old) == .failure(.folderIsNotWritable(home.applications.path)))
    }

    /// The move to Applications of a copy called DUX.app: the DuckDB.app that is there is the same app.
    @Test func theMoveFindsTheAppUnderItsEarlierName() throws {
        let home = try Home()
        #expect(InstallLocation.formerBundle(in: home.applications, identifier: AppIdentity.bundleIdentifier) == nil)
        let old = try home.makeApp("DuckDB.app")
        #expect(InstallLocation.formerBundle(in: home.applications, identifier: AppIdentity.bundleIdentifier)?.path == old.path)
        // Another program that happens to have the name is not the app.
        #expect(InstallLocation.formerBundle(in: home.applications, identifier: "org.example.other") == nil)
        try FileManager.default.removeItem(at: old)
        try home.makeApp("DuckDB.app", identifier: "org.example.other")
        #expect(InstallLocation.formerBundle(in: home.applications, identifier: AppIdentity.bundleIdentifier) == nil)
    }
}
