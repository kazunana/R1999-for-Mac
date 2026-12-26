import Foundation

/// High-level input control mode for PlayCover.
public enum PlayCoverControlMode: String, Sendable, Hashable, Codable, CaseIterable, Identifiable {
    /// Native macOS mouse/keyboard (keymapping=false, noKMOnInput=true, enableScrollWheel=true).
    /// Recommended: fixes login text field focus issues.
    case native
    /// PlayCover virtual touch keymapping enabled (keymapping=true).
    case mapped

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .native:
            return "原生键鼠模式（推荐）"
        case .mapped:
            return "PlayCover 键位映射模式"
        }
    }
}

/// Typed view over PlayCover 3.x `App Settings/<bundleId>.plist` (`AppSettingsData`).
/// Unknown plist keys on disk are preserved by `PlayCoverManager` during save.
public struct PlayCoverSettings: Sendable, Hashable, Codable {
    public var keymapping: Bool
    public var noKMOnInput: Bool
    public var enableScrollWheel: Bool
    public var hideTitleBar: Bool
    public var iosDeviceModel: String
    public var windowWidth: Int
    public var windowHeight: Int
    public var aspectRatio: Int
    public var resolution: Int

    public init(
        keymapping: Bool = false,
        noKMOnInput: Bool = true,
        enableScrollWheel: Bool = true,
        hideTitleBar: Bool = false,
        iosDeviceModel: String = "iPad13,8",
        windowWidth: Int = 1920,
        windowHeight: Int = 1080,
        aspectRatio: Int = 2,
        resolution: Int = 1
    ) {
        self.keymapping = keymapping
        self.noKMOnInput = noKMOnInput
        self.enableScrollWheel = enableScrollWheel
        self.hideTitleBar = hideTitleBar
        self.iosDeviceModel = iosDeviceModel
        self.windowWidth = windowWidth
        self.windowHeight = windowHeight
        self.aspectRatio = aspectRatio
        self.resolution = resolution
    }

    public static let recommendedNative = PlayCoverSettings(
        keymapping: false,
        noKMOnInput: true,
        enableScrollWheel: true,
        hideTitleBar: false,
        iosDeviceModel: "iPad13,8",
        windowWidth: 1920,
        windowHeight: 1080,
        aspectRatio: 2,
        resolution: 1
    )

    public var controlMode: PlayCoverControlMode {
        keymapping ? .mapped : .native
    }

    /// Parse typed fields from a raw plist dictionary (missing keys fall back to sensible defaults).
    public static func from(plistDictionary dict: [String: Any]) -> PlayCoverSettings {
        PlayCoverSettings(
            keymapping: (dict["keymapping"] as? Bool) ?? false,
            noKMOnInput: (dict["noKMOnInput"] as? Bool) ?? true,
            enableScrollWheel: (dict["enableScrollWheel"] as? Bool) ?? true,
            hideTitleBar: (dict["hideTitleBar"] as? Bool) ?? false,
            iosDeviceModel: (dict["iosDeviceModel"] as? String) ?? "iPad13,8",
            windowWidth: Self.intValue(dict["windowWidth"]) ?? 1920,
            windowHeight: Self.intValue(dict["windowHeight"]) ?? 1080,
            aspectRatio: Self.intValue(dict["aspectRatio"]) ?? 2,
            resolution: Self.intValue(dict["resolution"]) ?? 1
        )
    }

    /// Build a complete default PlayCover 3.x `AppSettingsData` plist dictionary
    /// so PlayCover can decode the file cleanly even if the user never saved settings before.
    public static func defaultPlayCoverPlistDictionary(bundleId: String? = nil) -> [String: Any] {
        var dict: [String: Any] = [
            "keymapping": false,
            "noKMOnInput": true,
            "enableScrollWheel": true,
            "hideTitleBar": false,
            "iosDeviceModel": "iPad13,8",
            "windowWidth": 1920,
            "windowHeight": 1080,
            "aspectRatio": 2,
            "resolution": 1,
            "sensitivity": 50.0,
            "disableTimeout": false,
            "bypass": false,
            "playChain": true,
            "playChainDebugging": false,
            "inverseScreenValues": false,
            "metalHUD": false,
            "windowFixMethod": 0,
            "injectIntrospection": false,
            "rootWorkDir": true,
            "popUpFix": false,
            "checkMicPermission": false,
            "limitMotionUpdateFrequency": false,
            "customScaler": 2.0,
            "notch": false,
            "refreshRate": 60,
            "adaptiveDisplay": false,
            "floatingWindow": false,
            "version": "3.0.0",
            "discordActivity": [
                "enable": false,
                "applicationID": "",
                "details": "",
                "state": "",
                "image": ""
            ] as [String: Any]
        ]
        if let bundleId, !bundleId.isEmpty {
            dict["bundleIdentifier"] = bundleId
        }
        return dict
    }

    /// Merge this struct's typed values into an existing (or default) raw plist dictionary
    /// without removing any unknown keys.
    public func applying(to baseDictionary: [String: Any]) -> [String: Any] {
        var merged = baseDictionary
        merged["keymapping"] = keymapping
        merged["noKMOnInput"] = noKMOnInput
        merged["enableScrollWheel"] = enableScrollWheel
        merged["hideTitleBar"] = hideTitleBar
        merged["iosDeviceModel"] = iosDeviceModel
        merged["windowWidth"] = windowWidth
        merged["windowHeight"] = windowHeight
        merged["aspectRatio"] = aspectRatio
        merged["resolution"] = resolution
        return merged
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let i = raw as? Int { return i }
        if let n = raw as? NSNumber { return n.intValue }
        return nil
    }
}
