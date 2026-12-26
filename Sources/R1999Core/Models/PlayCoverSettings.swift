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

/// High-level PlayCover 3.x window sizing & aspect ratio preset.
/// Maps to PlayCover's `resolution` + `resizableAspectRatioType` keys.
public enum PlayCoverWindowMode: String, Sendable, Hashable, Codable, CaseIterable, Identifiable {
    /// Free resizable window (`resolution = 6`, `resizableAspectRatioType = 0`), supports 16:10 fullscreen.
    case freeResizable
    /// Follow host display automatically (`resolution = 1`, `resizableAspectRatioType = 0`).
    case autoDisplay
    /// Resizable locked to 16:9 (`resolution = 6`, `resizableAspectRatioType = 3`).
    case fixed16x9
    /// Resizable locked to 16:10 (`resolution = 6`, `resizableAspectRatioType = 4`).
    case fixed16x10

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .freeResizable:
            return "自由缩放（推荐，支持 16:10 全屏）"
        case .autoDisplay:
            return "跟随显示器自动"
        case .fixed16x9:
            return "锁定 16:9"
        case .fixed16x10:
            return "锁定 16:10"
        }
    }

    public var resolutionValue: Int {
        switch self {
        case .autoDisplay:
            return 1
        case .freeResizable, .fixed16x9, .fixed16x10:
            return 6
        }
    }

    public var resizableAspectRatioTypeValue: Int {
        switch self {
        case .freeResizable, .autoDisplay:
            return 0
        case .fixed16x9:
            return 3
        case .fixed16x10:
            return 4
        }
    }

    public static func from(resolution: Int, resizableAspectRatioType: Int) -> PlayCoverWindowMode {
        if resolution == 6 {
            switch resizableAspectRatioType {
            case 3: return .fixed16x9
            case 4: return .fixed16x10
            default: return .freeResizable
            }
        }
        return .autoDisplay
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
    /// PlayCover 3.x resizable window aspect type: 0=Free, 2=4:3, 3=16:9, 4=16:10.
    public var resizableAspectRatioType: Int
    /// Enables Apple's Metal Performance HUD overlay (live FPS & rendering pixel resolution).
    public var metalHUD: Bool

    public init(
        keymapping: Bool = false,
        noKMOnInput: Bool = true,
        enableScrollWheel: Bool = true,
        hideTitleBar: Bool = false,
        iosDeviceModel: String = "iPad13,8",
        windowWidth: Int = 1920,
        windowHeight: Int = 1080,
        aspectRatio: Int = 2,
        resolution: Int = 1,
        resizableAspectRatioType: Int = 0,
        metalHUD: Bool = false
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
        self.resizableAspectRatioType = resizableAspectRatioType
        self.metalHUD = metalHUD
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
        resolution: 6,
        resizableAspectRatioType: 0,
        metalHUD: false
    )

    public var controlMode: PlayCoverControlMode {
        keymapping ? .mapped : .native
    }

    public var windowMode: PlayCoverWindowMode {
        get {
            PlayCoverWindowMode.from(
                resolution: resolution,
                resizableAspectRatioType: resizableAspectRatioType
            )
        }
        set {
            resolution = newValue.resolutionValue
            resizableAspectRatioType = newValue.resizableAspectRatioTypeValue
            switch newValue {
            case .fixed16x10:
                aspectRatio = 2
                windowWidth = 1920
                windowHeight = 1200
            case .fixed16x9:
                aspectRatio = 1
                windowWidth = 1920
                windowHeight = 1080
            case .freeResizable, .autoDisplay:
                break
            }
        }
    }

    /// Synchronize PlayCover window parameters (`resolution = 6` for true resizable window +
    /// matching initial `windowWidth`/`windowHeight`/`aspectRatio`) with the chosen `DesignResolutionMode`.
    public mutating func syncForDesignMode(
        _ mode: DesignResolutionMode,
        customWidth: Double = 1920,
        customHeight: Double = 1080
    ) {
        resolution = 6
        resizableAspectRatioType = 0
        switch mode {
        case .macbook16x10:
            aspectRatio = 2
            windowWidth = 1920
            windowHeight = 1200
        case .native16x9:
            aspectRatio = 1
            windowWidth = 1920
            windowHeight = 1080
        case .ipad4x3:
            aspectRatio = 0
            windowWidth = 1440
            windowHeight = 1080
        case .custom:
            windowWidth = min(max(Int(customWidth.rounded()), 640), 7680)
            windowHeight = min(max(Int(customHeight.rounded()), 480), 4320)
        }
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
            resolution: Self.intValue(dict["resolution"]) ?? 1,
            resizableAspectRatioType: Self.intValue(dict["resizableAspectRatioType"]) ?? 0,
            metalHUD: (dict["metalHUD"] as? Bool) ?? false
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
            "resolution": 6,
            "resizableAspectRatioType": 0,
            "resizableAspectRatioWidth": 0,
            "resizableAspectRatioHeight": 0,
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
        merged["resizableAspectRatioType"] = resizableAspectRatioType
        merged["metalHUD"] = metalHUD
        return merged
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let i = raw as? Int { return i }
        if let n = raw as? NSNumber { return n.intValue }
        return nil
    }
}
