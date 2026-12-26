import Foundation
import Testing
@testable import R1999Core

@Suite("EnvironmentDetector, ShortcutManager, IPAPreparer & Uninstaller")
struct ServicesTests {
    private func makeTempPaths() throws -> (root: URL, paths: R1999Paths) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("r1999-svc-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let paths = R1999Paths(
            homeDirectory: root.appendingPathComponent("home", isDirectory: true),
            applicationsDirectory: root.appendingPathComponent("Applications", isDirectory: true)
        )
        try FileManager.default.createDirectory(at: paths.applicationsDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: paths.playCoverApplicationsDirectory, withIntermediateDirectories: true)
        return (root, paths)
    }

    private func writePlist(_ dict: [String: Any], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        try data.write(to: url, options: .atomic)
    }

    @Test("EnvironmentDetector finds localized wrapped App Store bundle by CFBundleIdentifier")
    func environmentDetectorFindsLocalizedWrappedAppStoreBundle() throws {
        let (root, paths) = try makeTempPaths()
        defer { try? FileManager.default.removeItem(at: root) }

        let outer = paths.applicationsDirectory.appendingPathComponent("任意本地化名称.app", isDirectory: true)
        let inner = outer.appendingPathComponent("Wrapper/1999.app", isDirectory: true)
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)

        try writePlist([
            "CFBundleIdentifier": GameServer.cnBundleID,
            "CFBundleDisplayName": "重返未来：1999",
            "CFBundleShortVersionString": "4.1.0",
            "CFBundleVersion": "220",
            "CFBundleExecutable": "1999"
        ], to: inner.appendingPathComponent("Info.plist"))

        let iconURL = inner.appendingPathComponent("AppIcon76x76@2x~ipad.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: iconURL)

        let detector = EnvironmentDetector(paths: paths)
        let found = try #require(detector.findAppStoreGame(preferredServer: .cn))
        #expect(found.bundleId == GameServer.cnBundleID)
        #expect(found.shortVersion == "4.1.0")
        #expect(found.buildVersion == "220")
        #expect(!found.isPlayCoverFlattened)
        #expect(found.outerAppPath.standardizedFileURL.path == outer.standardizedFileURL.path)
        #expect(found.bundlePath.standardizedFileURL.path == inner.standardizedFileURL.path)
        #expect(found.iconPath?.lastPathComponent == "AppIcon76x76@2x~ipad.png")
    }

    @Test("ShortcutManager install, idempotent re-install, conflict safety & uninstall")
    func shortcutManagerLifecycleAndConflictSafety() throws {
        let (root, paths) = try makeTempPaths()
        defer { try? FileManager.default.removeItem(at: root) }

        let targetApp = paths.playCoverAppURL(bundleId: GameServer.cnBundleID)
        try writePlist(["CFBundleIdentifier": GameServer.cnBundleID], to: targetApp.appendingPathComponent("Info.plist"))

        let mgr = ShortcutManager(paths: paths)
        #expect(!mgr.status(for: targetApp).isInstalled)

        let shortcut = try mgr.install(for: targetApp)
        #expect(mgr.status(for: targetApp).isInstalled)
        #expect(shortcut.path == paths.defaultShortcutURL.path)

        // Idempotent re-install
        _ = try mgr.install(for: targetApp)
        #expect(mgr.status(for: targetApp).isInstalled)

        // Uninstall
        try mgr.uninstall(for: targetApp)
        #expect(!mgr.status(for: targetApp).isInstalled)

        // Conflict safety: unrelated directory must not be overwritten or deleted
        try FileManager.default.createDirectory(at: paths.defaultShortcutURL, withIntermediateDirectories: true)
        #expect(throws: Error.self) {
            _ = try mgr.install(for: targetApp)
        }
        #expect(throws: Error.self) {
            try mgr.uninstall(for: targetApp)
        }
    }

    @Test("IPAPreparer.patchInfoPlist enables ProMotion keys and iPad landscape orientations")
    func patchInfoPlistAddsProMotionAndLandscapeOrientations() throws {
        let (root, _) = try makeTempPaths()
        defer { try? FileManager.default.removeItem(at: root) }

        let plistURL = root.appendingPathComponent("Info.plist")
        try writePlist([
            "CFBundleIdentifier": GameServer.cnBundleID,
            "CADisableMinimumFrameDuration": false,
            "UISupportedInterfaceOrientations~ipad": ["UIInterfaceOrientationLandscapeLeft"]
        ], to: plistURL)

        try IPAPreparer.patchInfoPlist(at: plistURL)

        let raw = try #require(
            PropertyListSerialization.propertyList(from: Data(contentsOf: plistURL), format: nil) as? [String: Any]
        )
        #expect(raw["CADisableMinimumFrameDuration"] as? Bool == true)
        #expect(raw["CADisableMinimumFrameDurationOnPhone"] as? Bool == true)
        let orients = try #require(raw["UISupportedInterfaceOrientations~ipad"] as? [String])
        #expect(orients.contains("UIInterfaceOrientationLandscapeLeft"))
        #expect(orients.contains("UIInterfaceOrientationLandscapeRight"))
    }

    @Test("Uninstaller inspects item sizes and moves ONLY selected items to Trash")
    func uninstallerInspectsSizesAndTrashesOnlySelected() throws {
        let (root, paths) = try makeTempPaths()
        defer { try? FileManager.default.removeItem(at: root) }

        try FileManager.default.createDirectory(at: paths.buildCacheDirectory, withIntermediateDirectories: true)
        let dummyIPA = paths.buildCacheDirectory.appendingPathComponent("dummy.ipa")
        try Data(repeating: 0xAA, count: 4096).write(to: dummyIPA)

        let store = ConfigStore(paths: paths)
        try store.save(.default)

        let docsRes = paths.documentsDirectory.appendingPathComponent("ResLib", isDirectory: true)
        try FileManager.default.createDirectory(at: docsRes, withIntermediateDirectories: true)
        try Data(repeating: 0xBB, count: 2048).write(to: docsRes.appendingPathComponent("pack.bin"))

        let uninstaller = Uninstaller(paths: paths)
        let items = uninstaller.inspectCleanupItems()

        let buildItem = try #require(items.first { $0.category == .buildCacheAndIPA })
        #expect(buildItem.exists)
        #expect(buildItem.sizeBytes == 4096)

        let docsItem = try #require(items.first { $0.category == .documentsGameFiles })
        #expect(docsItem.exists)
        #expect(docsItem.sizeBytes == 2048)

        let cfgItem = try #require(items.first { $0.category == .configAndLogs })
        #expect(cfgItem.exists)

        let trashed = try uninstaller.moveToTrash(items: [buildItem])
        #expect(trashed.count == 1)
        #expect(!FileManager.default.fileExists(atPath: paths.buildCacheDirectory.path))
        #expect(FileManager.default.fileExists(atPath: store.configURL.path))
        #expect(FileManager.default.fileExists(atPath: docsRes.path))

        for url in trashed {
            try? FileManager.default.removeItem(at: url)
        }
    }

    @Test("ShellBuilder compiles shell/entry.s + shell/shell.m for macCatalyst with >= 0x1200 guardrail")
    func shellBuilderCompilesAndVerifiesGuardrail() throws {
        let (root, paths) = try makeTempPaths()
        defer { try? FileManager.default.removeItem(at: root) }

        let builder = ShellBuilder(paths: paths)
        let detector = EnvironmentDetector(paths: paths)
        guard detector.detectXcodeCLT().installed,
              let srcDir = builder.locateShellSources() else {
            return
        }

        let outDir = root.appendingPathComponent("shell-build", isDirectory: true)
        let result = try builder.build(
            sourcesDirectory: srcDir,
            outputDirectory: outDir,
            executableName: "1999"
        )

        #expect(FileManager.default.isExecutableFile(atPath: result.outputURL.path))
        #expect(result.platform == MachOBuildVersion.platformMacCatalyst)
        #expect(result.entryOffset >= ShellBuilder.minimumEntryOffset)
        #expect(result.fileSizeBytes > 0)
    }

    @Test("IPAPreparer packs Payload with store-mode zip preserving symlinks and detects zi* progress")
    func ipaPreparerFastZipAndProgressTracking() throws {
        let (root, paths) = try makeTempPaths()
        defer { try? FileManager.default.removeItem(at: root) }

        let workDir = root.appendingPathComponent("work", isDirectory: true)
        let appDir = workDir.appendingPathComponent("Payload/Test.app", isDirectory: true)
        try FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)

        let payloadData = Data(repeating: 0x5A, count: 2 * 1024 * 1024)
        try payloadData.write(to: appDir.appendingPathComponent("data.bin"))
        try FileManager.default.createSymbolicLink(
            at: appDir.appendingPathComponent("data.link"),
            withDestinationURL: URL(fileURLWithPath: "data.bin")
        )

        // Verify currentZipOutputBytes detects Info-ZIP's temporary zi* files
        let fakeZi = workDir.appendingPathComponent("ziTest123")
        try Data(repeating: 0x11, count: 12345).write(to: fakeZi)
        let stagedIPA = workDir.appendingPathComponent("test-local.ipa")
        #expect(IPAPreparer.currentZipOutputBytes(in: workDir, targetIPA: stagedIPA) == 12345)
        try FileManager.default.removeItem(at: fakeZi)

        let preparer = IPAPreparer(paths: paths)
        try preparer.packagePayloadToIPA(
            workDir: workDir,
            stagedIPAURL: stagedIPA,
            expectedBytes: UInt64(payloadData.count),
            pollIntervalMs: 50
        )

        #expect(FileManager.default.fileExists(atPath: stagedIPA.path))
        let attrs = try FileManager.default.attributesOfItem(atPath: stagedIPA.path)
        let zipSize = (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        // Store mode (-0) should keep archive size >= uncompressed payload bytes
        #expect(zipSize >= UInt64(payloadData.count))

        // Verify zip contains Payload/Test.app/data.bin and Payload/Test.app/data.link
        let listOut = try ProcessRunner().runChecked(
            executable: "/usr/bin/unzip",
            arguments: ["-Z", "-1", stagedIPA.path],
            streamOutput: false
        )
        #expect(listOut.stdout.contains("Payload/Test.app/data.bin"))
        #expect(listOut.stdout.contains("Payload/Test.app/data.link"))
    }
}
