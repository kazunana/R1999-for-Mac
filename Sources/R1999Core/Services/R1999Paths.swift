import Foundation

/// Centralized filesystem paths used across `R1999Core` services.
public struct R1999Paths: Sendable {
    public let homeDirectory: URL
    public let applicationsDirectory: URL

    public init(
        homeDirectory: URL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true),
        applicationsDirectory: URL = URL(fileURLWithPath: "/Applications", isDirectory: true)
    ) {
        self.homeDirectory = homeDirectory
        self.applicationsDirectory = applicationsDirectory
    }

    public static let `default` = R1999Paths()

    /// `~/Library/Application Support/R1999Mac` (host-side config/build/log directory).
    public var supportDirectory: URL {
        homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("R1999Mac", isDirectory: true)
    }

    /// `~/Library/Application Support/R1999Mac/config.plist`
    public var configPlistURL: URL {
        supportDirectory.appendingPathComponent("config.plist")
    }

    /// `~/Library/Application Support/R1999Mac/shell-last-run.log`
    public var shellLastRunLogURL: URL {
        supportDirectory.appendingPathComponent("shell-last-run.log")
    }

    /// `~/Library/Application Support/R1999Mac/build`
    public var buildCacheDirectory: URL {
        supportDirectory.appendingPathComponent("build", isDirectory: true)
    }

    /// `~/Library/Containers/<bundleId>/Data` (PlayCover macCatalyst sandbox home directory).
    public func containerDataDirectory(bundleId: String) -> URL {
        homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Containers", isDirectory: true)
            .appendingPathComponent(bundleId, isDirectory: true)
            .appendingPathComponent("Data", isDirectory: true)
    }

    /// `~/Library/Containers/<bundleId>/Data/Library/Application Support/R1999Mac`
    /// This is where `shell/shell.m` resolves `NSHomeDirectory()/Library/Application Support/R1999Mac` inside PlayCover's sandbox.
    public func containerSupportDirectory(bundleId: String) -> URL {
        containerDataDirectory(bundleId: bundleId)
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("R1999Mac", isDirectory: true)
    }

    /// `~/Library/Containers/<bundleId>/Data/Library/Application Support/R1999Mac/config.plist`
    public func containerConfigPlistURL(bundleId: String) -> URL {
        containerSupportDirectory(bundleId: bundleId).appendingPathComponent("config.plist")
    }

    /// `~/Library/Containers/<bundleId>/Data/Library/Application Support/R1999Mac/shell-last-run.log`
    public func containerShellLastRunLogURL(bundleId: String) -> URL {
        containerSupportDirectory(bundleId: bundleId).appendingPathComponent("shell-last-run.log")
    }

    /// `~/Library/Containers/io.playcover.PlayCover`
    public var playCoverContainerDirectory: URL {
        homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Containers", isDirectory: true)
            .appendingPathComponent("io.playcover.PlayCover", isDirectory: true)
    }

    /// `~/Library/Containers/io.playcover.PlayCover/Applications`
    public var playCoverApplicationsDirectory: URL {
        playCoverContainerDirectory.appendingPathComponent("Applications", isDirectory: true)
    }

    /// `~/Library/Containers/io.playcover.PlayCover/App Settings`
    public var playCoverAppSettingsDirectory: URL {
        playCoverContainerDirectory.appendingPathComponent("App Settings", isDirectory: true)
    }

    /// `~/Library/Frameworks`
    public var userFrameworksDirectory: URL {
        homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Frameworks", isDirectory: true)
    }

    /// `~/Applications`
    public var userApplicationsDirectory: URL {
        homeDirectory.appendingPathComponent("Applications", isDirectory: true)
    }

    /// `~/Documents`
    public var documentsDirectory: URL {
        homeDirectory.appendingPathComponent("Documents", isDirectory: true)
    }

    /// `/Applications/重返未来：1999（PlayCover）.app`
    public var defaultShortcutURL: URL {
        applicationsDirectory.appendingPathComponent("重返未来：1999（PlayCover）.app")
    }

    public func playCoverAppURL(bundleId: String) -> URL {
        playCoverApplicationsDirectory.appendingPathComponent("\(bundleId).app", isDirectory: true)
    }

    public func playCoverSettingsURL(bundleId: String) -> URL {
        playCoverAppSettingsDirectory.appendingPathComponent("\(bundleId).plist")
    }
}
