import Foundation

/// Safely manages the `/Applications/重返未来：1999（PlayCover）.app` Finder symlink.
public struct ShortcutManager: Sendable {
    public let paths: R1999Paths

    public init(paths: R1999Paths = .default) {
        self.paths = paths
    }

    public var shortcutURL: URL {
        paths.defaultShortcutURL
    }

    /// Inspect current Finder shortcut state.
    public func status(for expectedTarget: URL?) -> ShortcutStatus {
        let fm = FileManager.default
        let path = shortcutURL.path

        // Use attributesOfItem (does NOT follow symlinks) so dangling symlinks are detected accurately.
        guard let attrs = try? fm.attributesOfItem(atPath: path) else {
            return .notInstalled(shortcutPath: shortcutURL)
        }

        let fileType = attrs[.type] as? FileAttributeType
        guard fileType == .typeSymbolicLink,
              let dest = try? fm.destinationOfSymbolicLink(atPath: path) else {
            return .conflict(shortcutPath: shortcutURL, existingPath: path)
        }

        let resolvedDest = URL(fileURLWithPath: dest).standardizedFileURL
        if let expectedTarget {
            let expectedStd = expectedTarget.resolvingSymlinksInPath().standardizedFileURL
            if resolvedDest.path != expectedStd.path {
                return .conflict(shortcutPath: shortcutURL, existingPath: dest)
            }
        }

        if fm.fileExists(atPath: resolvedDest.path) {
            return .installed(shortcutPath: shortcutURL, targetPath: resolvedDest)
        } else {
            return .broken(shortcutPath: shortcutURL, targetPath: resolvedDest)
        }
    }

    /// Create (or verify) the Finder symlink pointing to the PlayCover game bundle.
    @discardableResult
    public func install(for targetApp: URL) throws -> URL {
        let fm = FileManager.default
        let resolvedTarget = targetApp.resolvingSymlinksInPath().standardizedFileURL

        guard fm.fileExists(atPath: resolvedTarget.appendingPathComponent("Info.plist").path) else {
            throw R1999Error.bundleNotFound("请先使用 PlayCover 导入游戏：\(resolvedTarget.path)")
        }

        switch status(for: resolvedTarget) {
        case .installed:
            return shortcutURL
        case .conflict(_, let existing):
            throw R1999Error.shortcutConflict("应用程序目录已存在同名项目（指向 \(existing)），请手动检查后再操作")
        case .broken:
            try fm.removeItem(at: shortcutURL)
            try fm.createSymbolicLink(at: shortcutURL, withDestinationURL: resolvedTarget)
            return shortcutURL
        case .notInstalled:
            try fm.createSymbolicLink(at: shortcutURL, withDestinationURL: resolvedTarget)
            return shortcutURL
        }
    }

    /// Safely remove the Finder symlink (refusing to touch unrelated files or directories).
    public func uninstall(for expectedTarget: URL? = nil) throws {
        let fm = FileManager.default
        let path = shortcutURL.path

        guard let attrs = try? fm.attributesOfItem(atPath: path) else {
            return // Already absent
        }

        let fileType = attrs[.type] as? FileAttributeType
        guard fileType == .typeSymbolicLink,
              let dest = try? fm.destinationOfSymbolicLink(atPath: path) else {
            throw R1999Error.shortcutConflict("同名项目不是符号链接，为安全起见拒绝删除：\(path)")
        }

        if let expectedTarget {
            let expectedStd = expectedTarget.resolvingSymlinksInPath().standardizedFileURL.path
            let actualStd = URL(fileURLWithPath: dest).standardizedFileURL.path
            if actualStd != expectedStd {
                throw R1999Error.shortcutConflict("快捷方式指向其他位置（\(dest)），请手动确认")
            }
        } else {
            // Even when expectedTarget is nil, only allow removing links pointing into PlayCover Applications
            let playCoverAppsPrefix = paths.playCoverApplicationsDirectory.standardizedFileURL.path
            let actualStd = URL(fileURLWithPath: dest).standardizedFileURL.path
            if !actualStd.hasPrefix(playCoverAppsPrefix) {
                throw R1999Error.shortcutConflict("快捷方式未指向 PlayCover 容器目录（\(dest)），拒绝删除")
            }
        }

        try fm.removeItem(at: shortcutURL)
    }
}
