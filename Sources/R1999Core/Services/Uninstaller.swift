import Foundation

/// Inspects removable helper artifacts & game runtime caches and safely moves
/// ONLY user-selected items to the macOS Trash via `FileManager.trashItem`.
public struct Uninstaller: Sendable {
    public let paths: R1999Paths

    public init(paths: R1999Paths = .default) {
        self.paths = paths
    }

    /// Inspect all optional cleanup items along with their current on-disk existence and byte sizes.
    public func inspectCleanupItems() -> [CleanupItem] {
        let fm = FileManager.default

        // 1. Finder shortcut (check via attributesOfItem so broken symlinks are still listed)
        let shortcutURL = paths.defaultShortcutURL
        let shortcutExists = (try? fm.attributesOfItem(atPath: shortcutURL.path)) != nil

        // 2. Build cache & local import IPAs
        let buildDir = paths.buildCacheDirectory
        let buildExists = fm.fileExists(atPath: buildDir.path)
        let buildSize = buildExists ? Self.sizeOfItem(at: buildDir) : 0

        // 3. R1999Mac runtime config & shell launch logs
        let configFiles = [paths.configPlistURL, paths.shellLastRunLogURL].filter {
            fm.fileExists(atPath: $0.path)
        }
        let configSize = configFiles.reduce(UInt64(0)) { $0 + Self.sizeOfItem(at: $1) }

        // 4. Unsandboxed ~/Documents game files written by Reverse: 1999
        let docNames = ["ResLib", "logicLog", "XfPayReport.sqlite"]
        let docPaths = docNames
            .map { paths.documentsDirectory.appendingPathComponent($0) }
            .filter { fm.fileExists(atPath: $0.path) }
        let docSize = docPaths.reduce(UInt64(0)) { $0 + Self.sizeOfItem(at: $1) }

        return [
            CleanupItem(
                id: "finder-shortcut",
                category: .finderShortcut,
                title: "Finder 应用程序入口",
                description: "移除 /Applications/重返未来：1999（PlayCover）.app 快捷方式（不影响游戏本体）",
                paths: shortcutExists ? [shortcutURL] : [],
                sizeBytes: 0,
                exists: shortcutExists,
                isRecommendedDefault: true
            ),
            CleanupItem(
                id: "build-cache",
                category: .buildCacheAndIPA,
                title: "本地编译缓存与导入 IPA",
                description: "清理 ~/Library/Application Support/R1999Mac/build 下的编译产物与 .ipa 安装包",
                paths: buildExists ? [buildDir] : [],
                sizeBytes: buildSize,
                exists: buildExists,
                isRecommendedDefault: true
            ),
            CleanupItem(
                id: "config-and-logs",
                category: .configAndLogs,
                title: "助手运行配置与启动日志",
                description: "清理 R1999Mac/config.plist 与 shell-last-run.log（下次启动将恢复默认配置）",
                paths: configFiles,
                sizeBytes: configSize,
                exists: !configFiles.isEmpty,
                isRecommendedDefault: false
            ),
            CleanupItem(
                id: "documents-game-files",
                category: .documentsGameFiles,
                title: "文稿目录中的游戏缓存文件",
                description: "清理 ~/Documents 下的 ResLib、logicLog、XfPayReport.sqlite（删除后下次进游戏可能重新下载资源）",
                paths: docPaths,
                sizeBytes: docSize,
                exists: !docPaths.isEmpty,
                isRecommendedDefault: false
            )
        ]
    }

    /// Move ONLY the user-selected cleanup items to the macOS Trash (reversible, never uses `rm -rf`).
    @discardableResult
    public func moveToTrash(items: [CleanupItem]) throws -> [URL] {
        let fm = FileManager.default
        var trashedURLs: [URL] = []

        for item in items {
            for url in item.paths {
                // Verify existence (including symlinks via attributesOfItem)
                guard (try? fm.attributesOfItem(atPath: url.path)) != nil else {
                    continue
                }
                var resultingURL: NSURL?
                try fm.trashItem(at: url, resultingItemURL: &resultingURL)
                if let res = resultingURL as URL? {
                    trashedURLs.append(res)
                } else {
                    trashedURLs.append(url)
                }
            }
        }

        return trashedURLs
    }

    /// Compute total byte size of a file or directory tree without following symlinks.
    public static func sizeOfItem(at url: URL) -> UInt64 {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: url.path) else {
            return 0
        }
        let type = attrs[.type] as? FileAttributeType
        if type == .typeSymbolicLink {
            return 0
        }
        if type != .typeDirectory {
            return (attrs[.size] as? NSNumber)?.uint64Value ?? 0
        }

        var total: UInt64 = 0
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        if let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: keys, options: []) {
            for case let fileURL as URL in enumerator {
                guard let vals = try? fileURL.resourceValues(forKeys: Set(keys)),
                      vals.isSymbolicLink != true,
                      vals.isRegularFile == true,
                      let size = vals.fileSize else {
                    continue
                }
                total += UInt64(max(0, size))
            }
        }
        return total
    }
}
