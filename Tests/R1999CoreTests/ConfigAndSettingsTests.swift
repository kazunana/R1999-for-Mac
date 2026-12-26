import Foundation
import Testing
@testable import R1999Core

@Suite("ConfigStore & PlayCoverSettings Persistence")
struct ConfigAndSettingsTests {
    private func makeTempPaths() throws -> (root: URL, paths: R1999Paths) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("r1999-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let paths = R1999Paths(
            homeDirectory: root.appendingPathComponent("home", isDirectory: true),
            applicationsDirectory: root.appendingPathComponent("Applications", isDirectory: true)
        )
        return (root, paths)
    }

    @Test("ConfigStore plist round-trip matches shell.m keys 1-to-1")
    func configStoreRoundTripMatchesShellMKeys() throws {
        let (root, paths) = try makeTempPaths()
        defer { try? FileManager.default.removeItem(at: root) }

        let store = ConfigStore(paths: paths)
        #expect(!store.configExists)
        #expect(try store.load() == .default)

        let custom = R1999Config(
            removeLetterbox: false,
            designResolutionMode: .custom,
            customDesignWidth: 2560,
            customDesignHeight: 1440,
            fpsCapMode: .cap120,
            fixBackgroundDownload: false,
            forceIPv4: true,
            cachedThresholdOffset: 0x5534620,
            cachedDesignOffset: 0x6e6f080,
            cachedUnityUUID: "A12D7CB3-A76C-3E8E-8A40-380CC3725D84"
        )
        try store.save(custom)
        #expect(store.configExists)

        let reloaded = try store.load()
        #expect(reloaded == custom)

        // Verify raw NSDictionary keys exactly match shell/shell.m expectations
        let raw = try #require(NSDictionary(contentsOf: store.configURL))
        #expect((raw["removeLetterbox"] as? NSNumber)?.boolValue == false)
        #expect(raw["designResolutionMode"] as? String == "custom")
        #expect((raw["customDesignWidth"] as? NSNumber)?.doubleValue == 2560.0)
        #expect((raw["customDesignHeight"] as? NSNumber)?.doubleValue == 1440.0)
        #expect(raw["fpsCapMode"] as? String == "cap120")
        #expect((raw["fixBackgroundDownload"] as? NSNumber)?.boolValue == false)
        #expect((raw["forceIPv4"] as? NSNumber)?.boolValue == true)
        #expect((raw["cachedThresholdOffset"] as? NSNumber)?.uint64Value == 0x5534620)
        #expect((raw["cachedDesignOffset"] as? NSNumber)?.uint64Value == 0x6e6f080)
        #expect(raw["cachedUnityUUID"] as? String == "A12D7CB3-A76C-3E8E-8A40-380CC3725D84")
    }

    @Test("PlayCoverSettings creates valid PlayCover 3.x default plist and preserves unknown keys")
    func playCoverSettingsCreationAndUnknownKeyPreservation() throws {
        let (root, paths) = try makeTempPaths()
        defer { try? FileManager.default.removeItem(at: root) }

        let manager = PlayCoverManager(paths: paths)
        let bundleId = GameServer.cnBundleID

        #expect(!manager.settingsFileExists(for: bundleId))
        let initial = try manager.loadSettings(for: bundleId)
        #expect(initial == .recommendedNative)

        try manager.setControlMode(.native, for: bundleId)
        #expect(manager.settingsFileExists(for: bundleId))

        let settingsURL = manager.settingsURL(for: bundleId)
        var rawDict = try #require(
            PropertyListSerialization.propertyList(
                from: Data(contentsOf: settingsURL),
                options: .mutableContainersAndLeaves,
                format: nil
            ) as? [String: Any]
        )
        #expect(rawDict["keymapping"] as? Bool == false)
        #expect(rawDict["noKMOnInput"] as? Bool == true)
        #expect(rawDict["enableScrollWheel"] as? Bool == true)
        #expect(rawDict["iosDeviceModel"] as? String == "iPad13,8")
        #expect(rawDict["version"] as? String == "3.0.0")
        #expect(rawDict["discordActivity"] != nil)

        // Inject unknown keys and verify they survive subsequent saves
        rawDict["customFuturePlayCoverKey"] = "keep-me-intact"
        rawDict["customNumericFlag"] = 42
        let modifiedData = try PropertyListSerialization.data(fromPropertyList: rawDict, format: .xml, options: 0)
        try modifiedData.write(to: settingsURL, options: .atomic)

        var loaded = try manager.loadSettings(for: bundleId)
        loaded.keymapping = true
        loaded.hideTitleBar = true
        loaded.windowWidth = 2560
        loaded.windowHeight = 1440
        try manager.saveSettings(loaded, for: bundleId)

        let afterRaw = try #require(
            PropertyListSerialization.propertyList(
                from: Data(contentsOf: settingsURL),
                format: nil
            ) as? [String: Any]
        )
        #expect(afterRaw["keymapping"] as? Bool == true)
        #expect(afterRaw["hideTitleBar"] as? Bool == true)
        #expect(afterRaw["windowWidth"] as? Int == 2560)
        #expect(afterRaw["windowHeight"] as? Int == 1440)
        #expect(afterRaw["customFuturePlayCoverKey"] as? String == "keep-me-intact")
        #expect(afterRaw["customNumericFlag"] as? Int == 42)
    }

    @Test("ConfigStore dual-writes to host + sandbox container and reads newest shell-last-run.log")
    func configStoreDualWriteAndNewestShellLogLookup() throws {
        let (root, paths) = try makeTempPaths()
        defer { try? FileManager.default.removeItem(at: root) }

        let bundleId = GameServer.cnBundleID
        let store = ConfigStore(paths: paths)
        let cfg = R1999Config(
            removeLetterbox: true,
            designResolutionMode: .macbook16x10,
            fpsCapMode: .cap120
        )
        try store.save(cfg, bundleId: bundleId)

        let hostPlist = paths.configPlistURL
        let containerPlist = paths.containerConfigPlistURL(bundleId: bundleId)
        #expect(FileManager.default.fileExists(atPath: hostPlist.path))
        #expect(FileManager.default.fileExists(atPath: containerPlist.path))

        let containerRaw = try #require(NSDictionary(contentsOf: containerPlist))
        #expect(containerRaw["designResolutionMode"] as? String == "macbook16x10")
        #expect(containerRaw["fpsCapMode"] as? String == "cap120")

        // Write older host log and newer container log -> container log must win
        let hostLog = paths.shellLastRunLogURL
        let containerLog = paths.containerShellLastRunLogURL(bundleId: bundleId)
        try "OLD HOST LOG".write(to: hostLog, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -120)],
            ofItemAtPath: hostLog.path
        )
        try "NEW CONTAINER LOG".write(to: containerLog, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -10)],
            ofItemAtPath: containerLog.path
        )

        #expect(store.readLastShellLog(bundleId: bundleId) == "NEW CONTAINER LOG")
        #expect(store.latestShellLogURL(bundleId: bundleId)?.standardizedFileURL.path == containerLog.standardizedFileURL.path)

        // Update host log to be newer -> host log must win
        try "NEWEST HOST LOG".write(to: hostLog, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.modificationDate: Date()],
            ofItemAtPath: hostLog.path
        )
        #expect(store.readLastShellLog(bundleId: bundleId) == "NEWEST HOST LOG")
    }

    @Test("PlayCoverSettings round-trips metalHUD, resizableAspectRatioType, and PlayCoverWindowMode")
    func playCoverSettingsWindowModeAndMetalHUDRoundTrip() throws {
        let (root, paths) = try makeTempPaths()
        defer { try? FileManager.default.removeItem(at: root) }

        let manager = PlayCoverManager(paths: paths)
        let bundleId = GameServer.cnBundleID

        // Seed existing plist with PlayCover's default locked resolution=1 and unknown keys
        let settingsURL = manager.settingsURL(for: bundleId)
        try FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var initialDict = PlayCoverSettings.defaultPlayCoverPlistDictionary(bundleId: bundleId)
        initialDict["resolution"] = 1
        initialDict["resizableAspectRatioType"] = 0
        initialDict["metalHUD"] = false
        initialDict["notch"] = true
        let initialData = try PropertyListSerialization.data(fromPropertyList: initialDict, format: .xml, options: 0)
        try initialData.write(to: settingsURL, options: .atomic)

        var loaded = try manager.loadSettings(for: bundleId)
        #expect(loaded.windowMode == .autoDisplay)
        #expect(!loaded.metalHUD)

        // Switch to freeResizable + enable metalHUD
        loaded = try manager.setWindowMode(.freeResizable, for: bundleId)
        #expect(loaded.resolution == 6)
        #expect(loaded.resizableAspectRatioType == 0)
        #expect(loaded.windowMode == .freeResizable)

        loaded = try manager.setMetalHUD(true, for: bundleId)
        #expect(loaded.metalHUD)

        // Switch to fixed16x10 and verify plist contents + unknown key preservation
        loaded = try manager.setWindowMode(.fixed16x10, for: bundleId)
        #expect(loaded.resolution == 6)
        #expect(loaded.resizableAspectRatioType == 4)
        #expect(loaded.aspectRatio == 2)
        #expect(loaded.windowWidth == 1920)
        #expect(loaded.windowHeight == 1200)
        #expect(loaded.windowMode == .fixed16x10)

        let rawAfter = try #require(
            PropertyListSerialization.propertyList(from: Data(contentsOf: settingsURL), format: nil) as? [String: Any]
        )
        #expect(rawAfter["resolution"] as? Int == 6)
        #expect(rawAfter["resizableAspectRatioType"] as? Int == 4)
        #expect(rawAfter["aspectRatio"] as? Int == 2)
        #expect(rawAfter["windowWidth"] as? Int == 1920)
        #expect(rawAfter["windowHeight"] as? Int == 1200)
        #expect(rawAfter["metalHUD"] as? Bool == true)
        #expect(rawAfter["notch"] as? Bool == true)

        // Verify syncForDesignMode across all 4 DesignResolutionModes
        var synced = loaded
        synced.syncForDesignMode(.macbook16x10, customWidth: 1920, customHeight: 1080)
        #expect(synced.resolution == 6)
        #expect(synced.resizableAspectRatioType == 0)
        #expect(synced.aspectRatio == 2)
        #expect(synced.windowWidth == 1920)
        #expect(synced.windowHeight == 1200)

        synced.syncForDesignMode(.native16x9, customWidth: 1920, customHeight: 1080)
        #expect(synced.resolution == 6)
        #expect(synced.resizableAspectRatioType == 0)
        #expect(synced.aspectRatio == 1)
        #expect(synced.windowWidth == 1920)
        #expect(synced.windowHeight == 1080)

        synced.syncForDesignMode(.ipad4x3, customWidth: 1920, customHeight: 1080)
        #expect(synced.resolution == 6)
        #expect(synced.resizableAspectRatioType == 0)
        #expect(synced.aspectRatio == 0)
        #expect(synced.windowWidth == 1440)
        #expect(synced.windowHeight == 1080)

        synced.syncForDesignMode(.custom, customWidth: 2560.4, customHeight: 1600.6)
        #expect(synced.resolution == 6)
        #expect(synced.resizableAspectRatioType == 0)
        #expect(synced.windowWidth == 2560)
        #expect(synced.windowHeight == 1601)
    }

    @Test("R1999Config decodes legacy plist without enableMetalHUD as false and bundles r1999-config.plist cleanly")
    func enableMetalHUDLegacyDecodeAndBundledConfig() throws {
        let (root, paths) = try makeTempPaths()
        defer { try? FileManager.default.removeItem(at: root) }

        // Legacy plist missing enableMetalHUD must decode cleanly with enableMetalHUD == false
        let legacyDict: [String: Any] = [
            "removeLetterbox": true,
            "designResolutionMode": "native16x9",
            "fpsCapMode": "default",
            "fixBackgroundDownload": true,
            "forceIPv4": false
        ]
        let legacyData = try PropertyListSerialization.data(fromPropertyList: legacyDict, format: .xml, options: 0)
        let decodedLegacy = try PropertyListDecoder().decode(R1999Config.self, from: legacyData)
        #expect(!decodedLegacy.enableMetalHUD)

        // Write bundled r1999-config.plist inside a staged .app directory and verify NSDictionary & ConfigStore read it
        let fakeApp = root.appendingPathComponent("Test.app", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeApp, withIntermediateDirectories: true)

        let cfg = R1999Config(
            removeLetterbox: true,
            designResolutionMode: .macbook16x10,
            fpsCapMode: .cap120,
            enableMetalHUD: true,
            cachedThresholdOffset: 0x5534620,
            cachedDesignOffset: 0x6e6f080,
            cachedUnityUUID: "A12D7CB3-A76C-3E8E-8A40-380CC3725D84"
        )
        let bundledURL = try GameDeployer.writeBundledConfig(cfg, toAppBundle: fakeApp)
        #expect(bundledURL.lastPathComponent == "r1999-config.plist")

        let raw = try #require(NSDictionary(contentsOf: bundledURL))
        #expect((raw["enableMetalHUD"] as? NSNumber)?.boolValue == true)
        #expect(raw["fpsCapMode"] as? String == "cap120")

        let store = ConfigStore(paths: paths)
        let loaded = try #require(store.loadBundledConfig(from: fakeApp))
        #expect(loaded == cfg)
    }
}
