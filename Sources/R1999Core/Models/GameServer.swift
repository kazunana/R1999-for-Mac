import Foundation

/// Supported Reverse: 1999 game regions / bundle identifiers.
public enum GameServer: Sendable, Hashable, Codable, Identifiable {
    case cn
    case global
    case jp
    case custom(String)

    public static let cnBundleID = "com.bluepoch.m.reverse1999"
    public static let globalBundleID = "com.bluepoch.m.en.reverse1999.ios"
    public static let jpBundleID = "com.bluepoch.m.jp.reverse1999"

    /// Known standard servers in priority order.
    public static let standardCases: [GameServer] = [.cn, .global, .jp]

    public var id: String { bundleId }

    public var bundleId: String {
        switch self {
        case .cn:
            return Self.cnBundleID
        case .global:
            return Self.globalBundleID
        case .jp:
            return Self.jpBundleID
        case .custom(let customId):
            return customId
        }
    }

    public var displayName: String {
        switch self {
        case .cn:
            return "国服 (CN)"
        case .global:
            return "国际服 (Global)"
        case .jp:
            return "日服 (JP)"
        case .custom(let id):
            return "自定义 (\(id))"
        }
    }

    public var shortTag: String {
        switch self {
        case .cn: return "cn"
        case .global: return "global"
        case .jp: return "jp"
        case .custom: return "custom"
        }
    }

    /// Infer server from an iOS bundle identifier.
    public static func from(bundleId: String) -> GameServer {
        switch bundleId {
        case cnBundleID:
            return .cn
        case globalBundleID:
            return .global
        case jpBundleID, "com.bluepoch.m.jp.reverse1999.ios":
            return .jp
        default:
            return .custom(bundleId)
        }
    }

    /// Whether a bundle identifier looks like a Reverse: 1999 distribution.
    public static func isKnownGameBundleID(_ bundleId: String) -> Bool {
        if bundleId == cnBundleID || bundleId == globalBundleID || bundleId == jpBundleID {
            return true
        }
        return bundleId.hasPrefix("com.bluepoch.m.") && bundleId.contains("reverse1999")
    }
}
