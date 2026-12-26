import Foundation

/// Compiles `shell/entry.s` + `shell/shell.m` into a macCatalyst (`arm64-apple-ios18.0-macabi`)
/// custom launcher binary and verifies its Mach-O platform and `0x1200` entry guardrail.
public struct ShellBuilder: Sendable {
    public static let defaultTargetTriple = "arm64-apple-ios18.0-macabi"
    public static let minimumEntryOffset: UInt64 = 0x1200

    public let paths: R1999Paths
    private let runner = ProcessRunner()
    private let inspector = MachOInspector()

    public init(paths: R1999Paths = .default) {
        self.paths = paths
    }

    /// Locate the directory containing both `entry.s` and `shell.m`.
    /// Search order:
    /// 1. Explicit `overrideDirectory`
    /// 2. `Bundle.main.resourceURL/ShellSources` (packaged standalone `.app`)
    /// 3. Repo root `shell/` walking up from current working directory and executable path
    public func locateShellSources(overrideDirectory: URL? = nil) -> URL? {
        let fm = FileManager.default

        func hasSources(_ dir: URL) -> Bool {
            fm.fileExists(atPath: dir.appendingPathComponent("entry.s").path) &&
            fm.fileExists(atPath: dir.appendingPathComponent("shell.m").path)
        }

        if let overrideDirectory, hasSources(overrideDirectory) {
            return overrideDirectory
        }

        if let resURL = Bundle.main.resourceURL {
            let bundled = resURL.appendingPathComponent("ShellSources", isDirectory: true)
            if hasSources(bundled) {
                return bundled
            }
        }

        var searchStarts: [URL] = [
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        ]
        if let execURL = Bundle.main.executableURL {
            searchStarts.append(execURL.deletingLastPathComponent())
        }

        for start in searchStarts {
            var cursor = start.standardizedFileURL
            for _ in 0..<8 {
                let candidate = cursor.appendingPathComponent("shell", isDirectory: true)
                if hasSources(candidate) {
                    return candidate
                }
                let parent = cursor.deletingLastPathComponent()
                if parent.path == cursor.path { break }
                cursor = parent
            }
        }

        return nil
    }

    /// Compile `entry.s` and `shell.m` into `<outputDirectory>/<executableName>`.
    public func build(
        sourcesDirectory: URL? = nil,
        outputDirectory: URL? = nil,
        executableName: String = "1999",
        playToolsDirectory: URL? = nil,
        targetTriple: String = ShellBuilder.defaultTargetTriple,
        log: LogHandler? = nil
    ) throws -> ShellBuildResult {
        guard let srcDir = locateShellSources(overrideDirectory: sourcesDirectory) else {
            throw R1999Error.shellSourcesNotFound
        }

        let detector = EnvironmentDetector(paths: paths)
        let (hasCLT, _) = detector.detectXcodeCLT()
        guard hasCLT else {
            throw R1999Error.toolchainMissing("未检测到 clang / otool / codesign，请先运行 xcode-select --install")
        }

        let outDir = outputDirectory ?? paths.buildCacheDirectory
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let entryS = srcDir.appendingPathComponent("entry.s")
        let shellM = srcDir.appendingPathComponent("shell.m")
        let entryO = outDir.appendingPathComponent("entry.o")
        let shellO = outDir.appendingPathComponent("shell.o")
        let outExec = outDir.appendingPathComponent(executableName)

        log?(LogLine(level: .info, message: "启动壳源码目录: \(srcDir.path)"))
        log?(LogLine(level: .info, message: "编译目标: \(targetTriple)"))

        // 1. Assemble entry.s (0x1200 guardrail)
        try runner.runChecked(
            executable: "/usr/bin/clang",
            arguments: ["-c", entryS.path, "-o", entryO.path, "-target", targetTriple],
            log: log
        )
        log?(LogLine(level: .success, message: "entry.o 编译完成"))

        // 2. Compile shell.m
        try runner.runChecked(
            executable: "/usr/bin/clang",
            arguments: [
                "-c", shellM.path, "-o", shellO.path,
                "-target", targetTriple,
                "-fobjc-arc", "-fblocks", "-O2", "-Wall", "-Wno-unused-parameter"
            ],
            log: log
        )
        log?(LogLine(level: .success, message: "shell.o 编译完成"))

        // 3. Link with Foundation + optional weak PlayTools
        let resolvedPlayTools = playToolsDirectory ?? detector.findPlayToolsDirectory()
        var linkArgs: [String] = [
            entryO.path,
            shellO.path,
            "-o", outExec.path,
            "-target", targetTriple,
            "-framework", "Foundation"
        ]

        var linkedPlayTools = false
        if let ptDir = resolvedPlayTools,
           FileManager.default.fileExists(atPath: ptDir.appendingPathComponent("PlayTools.framework/PlayTools").path) {
            linkArgs.append(contentsOf: [
                "-F", ptDir.path,
                "-Wl,-weak_framework,PlayTools",
                "-Wl,-rpath,\(paths.userFrameworksDirectory.path)"
            ])
            if ptDir.standardizedFileURL.path != paths.userFrameworksDirectory.standardizedFileURL.path {
                linkArgs.append("-Wl,-rpath,\(ptDir.path)")
            }
            linkedPlayTools = true
            log?(LogLine(level: .info, message: "弱链 PlayTools: \(ptDir.path)"))
        } else {
            log?(LogLine(level: .warning, message: "未找到 PlayTools.framework，跳过编译期弱链（运行时将通过 dlopen 兜底加载）"))
        }

        try runner.runChecked(
            executable: "/usr/bin/clang",
            arguments: linkArgs,
            log: log
        )

        // Ensure executable bit is set
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: outExec.path)

        // 4. Verify Mach-O structure (platform=6 MACCATALYST, LC_MAIN entryoff >= 0x1200)
        let machO = try inspector.inspect(fileURL: outExec)
        guard let platform = machO.primaryPlatform else {
            throw R1999Error.verificationFailed("编译产物缺少 LC_BUILD_VERSION")
        }
        guard platform == MachOBuildVersion.platformMacCatalyst else {
            throw R1999Error.verificationFailed("编译产物 platform=\(platform)，期望 6 (MACCATALYST)")
        }
        guard let entryOff = machO.entryOffset, entryOff >= Self.minimumEntryOffset else {
            let foundStr = machO.entryOffset.map { String(format: "0x%llx", $0) } ?? "nil"
            throw R1999Error.verificationFailed("LC_MAIN entryoff=\(foundStr) 小于安全护栏 0x1200")
        }

        let attrs = try FileManager.default.attributesOfItem(atPath: outExec.path)
        let sizeBytes = (attrs[.size] as? NSNumber)?.uint64Value ?? 0

        log?(LogLine(
            level: .success,
            message: String(
                format: "启动壳校验通过: %@ (%llu B, platform=%u, entryoff=0x%llx)",
                outExec.lastPathComponent, sizeBytes, platform, entryOff
            )
        ))

        return ShellBuildResult(
            outputURL: outExec,
            fileSizeBytes: sizeBytes,
            entryOffset: entryOff,
            platform: platform,
            linkedPlayTools: linkedPlayTools,
            playToolsDirectory: resolvedPlayTools,
            sourcesDirectory: srcDir
        )
    }
}
