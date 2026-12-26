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
}
