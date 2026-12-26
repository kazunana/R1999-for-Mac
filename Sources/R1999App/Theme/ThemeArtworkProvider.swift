import AppKit
import ImageIO
import SwiftUI

/// Loads curated Reverse: 1999 visual assets from the app bundle (`Contents/Resources/Artwork/`),
/// falling back to the repository `assets/artwork/` directory during `swift run`,
/// plus runtime-loads the locally installed game's AppIcon from disk.
@MainActor
public final class ThemeArtworkProvider: ObservableObject {
    @Published public private(set) var gameIcon: NSImage?
    @Published public private(set) var gameIconSourcePath: String?

    public let heroVertinBG: NSImage?
    public let stagePoppyBG: NSImage?
    public let theaterStageBG: NSImage?
    public let sonettoPortrait: NSImage?
    public let officialLogoLight: NSImage?
    public let bundledAppIcon: NSImage?

    public init() {
        let artworkDir = Self.locateArtworkDirectory()
        self.heroVertinBG      = artworkDir.flatMap { Self.loadImage(atPath: $0.appendingPathComponent("hero_bg.jpg").path) }
        self.stagePoppyBG      = artworkDir.flatMap { Self.loadImage(atPath: $0.appendingPathComponent("stage_poppy_bg.jpg").path) }
        self.theaterStageBG    = artworkDir.flatMap { Self.loadImage(atPath: $0.appendingPathComponent("secondary_bg.jpg").path) }
        self.sonettoPortrait   = artworkDir.flatMap { Self.loadImage(atPath: $0.appendingPathComponent("portrait.png").path) }
        self.officialLogoLight = artworkDir.flatMap { Self.loadImage(atPath: $0.appendingPathComponent("logo_light.png").path) }
        self.bundledAppIcon    = artworkDir.flatMap { Self.loadImage(atPath: $0.appendingPathComponent("icon_source.png").path) }
    }

    /// Best icon for UI display: prefers the user's installed game icon, falling back to bundled 1024px icon.
    public var displayGameIcon: NSImage? {
        gameIcon ?? bundledAppIcon
    }

    /// Loads the game's AppIcon at runtime from the user's installed App Store or PlayCover bundle.
    public func refreshGameIcon(preferredPaths: [String], explicitIconPaths: [String] = []) {
        for bundlePath in preferredPaths where FileManager.default.fileExists(atPath: bundlePath) {
            let candidates = Self.iconCandidates(insideBundle: bundlePath)
            for candidate in candidates where FileManager.default.fileExists(atPath: candidate) {
                if let img = Self.loadImage(atPath: candidate) {
                    self.gameIcon = img
                    self.gameIconSourcePath = candidate
                    return
                }
            }

            let wsIcon = NSWorkspace.shared.icon(forFile: bundlePath)
            wsIcon.size = NSSize(width: 256, height: 256)
            self.gameIcon = wsIcon
            self.gameIconSourcePath = bundlePath
            return
        }

        for iconPath in explicitIconPaths where FileManager.default.fileExists(atPath: iconPath) {
            if let img = Self.loadImage(atPath: iconPath) {
                self.gameIcon = img
                self.gameIconSourcePath = iconPath
                return
            }
        }

        self.gameIcon = nil
        self.gameIconSourcePath = nil
    }

    // MARK: - Helpers

    private static func locateArtworkDirectory() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("Artwork", isDirectory: true))
        }

        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        candidates.append(cwd.appendingPathComponent("assets/artwork", isDirectory: true))

        // Walk up from executable URL (handles `.build/release/R1999App` during swift run)
        var cursor = Bundle.main.executableURL?.deletingLastPathComponent()
        for _ in 0..<6 {
            guard let dir = cursor else { break }
            candidates.append(dir.appendingPathComponent("assets/artwork", isDirectory: true))
            cursor = dir.deletingLastPathComponent()
        }

        for dir in candidates {
            if fm.fileExists(atPath: dir.appendingPathComponent("stage_poppy_bg.jpg").path)
                || fm.fileExists(atPath: dir.appendingPathComponent("hero_bg.jpg").path) {
                return dir
            }
        }
        return nil
    }

    private static func iconCandidates(insideBundle bundlePath: String) -> [String] {
        let base = URL(fileURLWithPath: bundlePath)
        var roots: [URL] = [base]
        let wrapperDir = base.appendingPathComponent("Wrapper", isDirectory: true)
        if let items = try? FileManager.default.contentsOfDirectory(
            at: wrapperDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) {
            for item in items where item.pathExtension == "app" {
                roots.insert(item, at: 0)
            }
        }

        let filenames = [
            "AppIcon76x76@2x~ipad.png",
            "AppIcon83.5x83.5@2x~ipad.png",
            "AppIcon60x60@3x.png",
            "AppIcon60x60@2x.png"
        ]
        var paths: [String] = []
        for root in roots {
            for name in filenames {
                paths.append(root.appendingPathComponent(name).path)
            }
        }
        return paths
    }

    private static func loadImage(atPath path: String) -> NSImage? {
        let url = URL(fileURLWithPath: path)
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }
        return NSImage(contentsOf: url)
    }
}
