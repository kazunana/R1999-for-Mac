import Foundation

/// Design resolution strategy read by `shell.m` under `designResolutionMode`.
public enum DesignResolutionMode: String, Sendable, Hashable, Codable, CaseIterable, Identifiable {
    /// Keep Unity's native 1920x1080 (16:9) design resolution — zero UI distortion.
    case native16x9 = "native16x9"
    /// Override design resolution to 1728x1080 (16:10 MacBook display).
    case macbook16x10 = "macbook16x10"
    /// Override design resolution to 1440x1080 (4:3 iPad aspect).
    case ipad4x3 = "ipad4x3"
    /// Override design resolution with `customDesignWidth` x `customDesignHeight`.
    case custom = "custom"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .native16x9:
            return "原生 16:9（推荐，1920×1080）"
        case .macbook16x10:
            return "MacBook 16:10（1728×1080）"
        case .ipad4x3:
            return "iPad 4:3（1440×1080）"
        case .custom:
            return "自定义分辨率"
        }
    }

    public var presetDimensions: (width: Double, height: Double)? {
        switch self {
        case .native16x9: return (1920, 1080)
        case .macbook16x10: return (1728, 1080)
        case .ipad4x3: return (1440, 1080)
        case .custom: return nil
        }
    }
}

/// Optional CADisplayLink FPS cap read by `shell.m` under `fpsCapMode`.
public enum FPSCapMode: String, Sendable, Hashable, Codable, CaseIterable, Identifiable {
    /// Do not swizzle CADisplayLink (recommended for stability).
    case `default` = "default"
    /// Cap preferredFramesPerSecond to 60 Hz.
    case cap60 = "cap60"
    /// Experimental 120 Hz cap (ProMotion displays).
    case cap120 = "cap120"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .default:
            return "跟随默认（推荐，不干预）"
        case .cap60:
            return "限制 60 FPS"
        case .cap120:
            return "实验性 120 FPS (ProMotion)"
        }
    }
}

/// Runtime configuration persisted at `~/Library/Application Support/R1999Mac/config.plist`.
/// Property names map 1-to-1 to the keys loaded by `shell/shell.m`.
public struct R1999Config: Sendable, Hashable, Codable {
    public var removeLetterbox: Bool
    public var designResolutionMode: DesignResolutionMode
    public var customDesignWidth: Double
    public var customDesignHeight: Double
    public var fpsCapMode: FPSCapMode
    public var fixBackgroundDownload: Bool
    public var forceIPv4: Bool
    public var enableMetalHUD: Bool
    public var cachedThresholdOffset: UInt64?
    public var cachedDesignOffset: UInt64?
    public var cachedUnityUUID: String?

    public init(
        removeLetterbox: Bool = true,
        designResolutionMode: DesignResolutionMode = .native16x9,
        customDesignWidth: Double = 1920,
        customDesignHeight: Double = 1080,
        fpsCapMode: FPSCapMode = .default,
        fixBackgroundDownload: Bool = true,
        forceIPv4: Bool = false,
        enableMetalHUD: Bool = false,
        cachedThresholdOffset: UInt64? = nil,
        cachedDesignOffset: UInt64? = nil,
        cachedUnityUUID: String? = nil
    ) {
        self.removeLetterbox = removeLetterbox
        self.designResolutionMode = designResolutionMode
        self.customDesignWidth = customDesignWidth
        self.customDesignHeight = customDesignHeight
        self.fpsCapMode = fpsCapMode
        self.fixBackgroundDownload = fixBackgroundDownload
        self.forceIPv4 = forceIPv4
        self.enableMetalHUD = enableMetalHUD
        self.cachedThresholdOffset = cachedThresholdOffset
        self.cachedDesignOffset = cachedDesignOffset
        self.cachedUnityUUID = cachedUnityUUID
    }

    public static let `default` = R1999Config()

    private enum CodingKeys: String, CodingKey {
        case removeLetterbox
        case designResolutionMode
        case customDesignWidth
        case customDesignHeight
        case fpsCapMode
        case fixBackgroundDownload
        case forceIPv4
        case enableMetalHUD
        case cachedThresholdOffset
        case cachedDesignOffset
        case cachedUnityUUID
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.removeLetterbox = try container.decodeIfPresent(Bool.self, forKey: .removeLetterbox) ?? true
        self.designResolutionMode = try container.decodeIfPresent(DesignResolutionMode.self, forKey: .designResolutionMode) ?? .native16x9
        self.customDesignWidth = try container.decodeIfPresent(Double.self, forKey: .customDesignWidth) ?? 1920
        self.customDesignHeight = try container.decodeIfPresent(Double.self, forKey: .customDesignHeight) ?? 1080
        self.fpsCapMode = try container.decodeIfPresent(FPSCapMode.self, forKey: .fpsCapMode) ?? .default
        self.fixBackgroundDownload = try container.decodeIfPresent(Bool.self, forKey: .fixBackgroundDownload) ?? true
        self.forceIPv4 = try container.decodeIfPresent(Bool.self, forKey: .forceIPv4) ?? false
        self.enableMetalHUD = try container.decodeIfPresent(Bool.self, forKey: .enableMetalHUD) ?? false
        self.cachedThresholdOffset = try container.decodeIfPresent(UInt64.self, forKey: .cachedThresholdOffset)
        self.cachedDesignOffset = try container.decodeIfPresent(UInt64.self, forKey: .cachedDesignOffset)
        self.cachedUnityUUID = try container.decodeIfPresent(String.self, forKey: .cachedUnityUUID)
    }

    /// Effective design resolution dimensions that `shell.m` will apply.
    public var effectiveDesignDimensions: (width: Double, height: Double) {
        if let preset = designResolutionMode.presetDimensions {
            return preset
        }
        let w = min(max(customDesignWidth, 640), 7680)
        let h = min(max(customDesignHeight, 480), 4320)
        return (w, h)
    }
}
