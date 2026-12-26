import Foundation
import R1999Core

private func printLog(_ line: LogLine) {
    let prefix: String
    switch line.level {
    case .info:    prefix = "==>"
    case .success: prefix = "[OK]"
    case .warning: prefix = "[!]"
    case .error:   prefix = "[x]"
    case .command: prefix = "  "
    }
    if line.level == .error || line.level == .warning {
        FileHandle.standardError.write(Data("\(prefix) \(line.message)\n".utf8))
    } else {
        print("\(prefix) \(line.message)")
    }
}

private func printUsage() {
    print("""
    r1999-cli — 《重返未来：1999》macOS 全屏与 PlayCover 管理工具

    用法:
      r1999-cli status                              查看本机环境、PlayCover 与游戏安装状态
      r1999-cli scan [path] [--json]                动态扫描 .app 或 UnityFramework 特征码与偏移
      r1999-cli prepare [--app <path>] [--out <ipa>] [--no-reveal]
                                                    从本机 App Store 副本制作本地导入 IPA
      r1999-cli deploy [--server cn|global|jp]      编译启动壳并原子部署到 PlayCover 游戏包
      r1999-cli verify [--server cn|global|jp]      全面校验 PlayCover 游戏包签名、特征码与组件
      r1999-cli start [--server cn|global|jp]       启动 PlayCover 中的游戏
      r1999-cli controls [native|mapped|status]     查看或切换 PlayCover 输入控制模式
      r1999-cli config [show|set <k> <v>|reset]     查看或修改运行配置 (config.plist)
      r1999-cli shortcut [install|uninstall|status] 管理 Finder /Applications 启动入口
    """)
}

private func parseServerOption(_ args: [String]) -> GameServer {
    if let idx = args.firstIndex(of: "--server"), idx + 1 < args.count {
        switch args[idx + 1].lowercased() {
        case "cn": return .cn
        case "global", "en": return .global
        case "jp": return .jp
        default: return .custom(args[idx + 1])
        }
    }
    return .cn
}

private func optionValue(_ flag: String, in args: [String]) -> String? {
    guard let idx = args.firstIndex(of: flag), idx + 1 < args.count else { return nil }
    return args[idx + 1]
}

private func runStatus(args: [String]) {
    let server = parseServerOption(args)
    let detector = EnvironmentDetector()
    let snap = detector.detect(preferredServer: server)

    print("=== 环境状态 ===")
    print("架构           : \(snap.architecture) (\(snap.isAppleSilicon ? "Apple Silicon ✓" : "非 Apple Silicon ✗"))")
    print("macOS 版本     : \(snap.macOSVersionString)")
    print("Xcode CLT      : \(snap.hasXcodeCLT ? "已安装 (\(snap.xcodeCLTPath ?? ""))" : "未安装")")
    print("PlayCover      : \(snap.playCoverAppURL?.path ?? "未找到")")
    print("PlayTools      : \(snap.playToolsDirectoryURL?.appendingPathComponent("PlayTools.framework").path ?? "未找到")")
    print(String(format: "剩余磁盘空间   : %.1f GB", snap.freeDiskSpaceGB))

    print("\n=== 游戏安装 ===")
    if let appStore = snap.appStoreGame {
        print("App Store 原件 : \(appStore.displayName) \(appStore.versionSummary)")
        print("  Bundle ID    : \(appStore.bundleId) [\(appStore.server.displayName)]")
        print("  路径         : \(appStore.outerAppPath.path)")
    } else {
        print("App Store 原件 : 未找到")
    }

    if let pc = snap.playCoverGame {
        print("PlayCover 副本 : \(pc.displayName) \(pc.versionSummary)")
        print("  Bundle ID    : \(pc.bundleId) [\(pc.server.displayName)]")
        print("  路径         : \(pc.bundlePath.path)")
        print("  运行中       : \(snap.isGameRunning ? "是" : "否")")
    } else {
        print("PlayCover 副本 : 未导入")
    }

    switch snap.shortcutStatus {
    case .installed(let shortcut, let target):
        print("Finder 入口    : 已安装 (\(shortcut.path) -> \(target.path))")
    case .notInstalled:
        print("Finder 入口    : 未安装")
    case .broken(let shortcut, let target):
        print("Finder 入口    : 失效 (\(shortcut.path) -> \(target.path))")
    case .conflict(let shortcut, let existing):
        print("Finder 入口    : 冲突 (\(shortcut.path) 指向 \(existing))")
    }
}

private func runScan(args: [String]) throws {
    let wantJSON = args.contains("--json")
    let positional = args.filter { !$0.hasPrefix("--") }

    let scanner = SignatureScanner()
    let report: BinaryScanReport
    if let rawPath = positional.first {
        let url = URL(fileURLWithPath: (rawPath as NSString).expandingTildeInPath)
        report = try scanner.scan(path: url)
    } else {
        let detector = EnvironmentDetector()
        let snap = detector.detect()
        guard let target = snap.activeGame else {
            throw R1999Error.bundleNotFound("未自动检测到游戏，请传入 .app 或 UnityFramework 路径")
        }
        report = try scanner.scan(bundle: target)
    }

    if wantJSON {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(report)
        print(String(decoding: data, as: UTF8.self))
        return
    }

    print("=== Mach-O 与动态特征码扫描报告 ===")
    if let bundle = report.scannedBundle {
        print("游戏名称       : \(bundle.displayName) \(bundle.versionSummary)")
        print("Bundle ID      : \(bundle.bundleId) [\(bundle.server.displayName)]")
        print("包布局         : \(bundle.isPlayCoverFlattened ? "PlayCover 拍平" : "App Store Wrapper")")
    }
    print("UnityFramework : \(report.binaryPath.path)")
    print("文件体积       : \(report.fileSizeBytes) B")
    print("Unity UUID     : \(report.unityUUID ?? "未知")")
    print("Unity cryptid  : \(report.unityCryptID.map(String.init) ?? "none")")
    if let mainCrypt = report.mainExecCryptID {
        print("主程序 cryptid : \(mainCrypt)")
    }
    print("特征码状态     : \(report.thresholdState.rawValue) (strategy=\(report.matchStrategy.rawValue), hits=\(report.matchCount))")
    if let threshHex = report.thresholdOffsetHex {
        let regStr = report.matchedRegister.map { "w\($0)" } ?? "?"
        let sectStr = report.matchedSection ?? "?"
        print("阈值 movk 偏移 : \(threshHex) (reg=\(regStr), section=__TEXT,\(sectStr))")
    }
    if let designHex = report.designOffsetHex {
        let dims = (report.designWidth != nil && report.designHeight != nil)
            ? String(format: "%.1f × %.1f", report.designWidth!, report.designHeight!)
            : "未知"
        print("设计分辨率偏移 : \(designHex) (\(dims), verified=\(report.designVerified))")
    } else {
        print("设计分辨率偏移 : 未解码")
    }
    print("兼容性结论     : \(report.isCompatible ? "兼容 ✓" : "不兼容 ✗")")
}

private func runPrepare(args: [String]) throws {
    let server = parseServerOption(args)
    let reveal = !args.contains("--no-reveal")

    var sourceBundle: GameBundleInfo?
    if let appPath = optionValue("--app", in: args) {
        let url = URL(fileURLWithPath: (appPath as NSString).expandingTildeInPath)
        guard let parsed = EnvironmentDetector.parseGameBundle(at: url) else {
            throw R1999Error.bundleNotFound("无法识别游戏包: \(appPath)")
        }
        sourceBundle = parsed
    }

    let outURL = optionValue("--out", in: args).map {
        URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)
    }

    let preparer = IPAPreparer()
    let result = try preparer.prepareLocalIPA(
        sourceBundle: sourceBundle,
        preferredServer: server,
        outputIPAURL: outURL,
        revealInFinder: reveal,
        log: printLog
    )
    print("\n准备完成：请将 \(result.ipaURL.path) 拖入 PlayCover 导入，然后运行 `r1999-cli deploy`。")
}

private func runDeploy(args: [String]) throws {
    let server = parseServerOption(args)
    let deployer = GameDeployer()
    let res = try deployer.deploy(preferredServer: server, log: printLog)
    print("\n部署完成：\(res.bundle.displayName) \(res.bundle.versionSummary)")
}

private func runVerify(args: [String]) throws {
    let server = parseServerOption(args)
    let deployer = GameDeployer()
    let result = try deployer.verify(preferredServer: server)

    print("=== 部署自检报告 (\(result.bundle.displayName) \(result.bundle.versionSummary)) ===")
    for item in result.checks {
        let tag: String
        switch item.status {
        case .passed:  tag = "[✓]"
        case .warning: tag = "[!]"
        case .failed:  tag = "[✗]"
        }
        print("\(tag) \(item.title): \(item.detail)")
    }
    print("\n总体结果: \(result.isHealthy ? "全部通过 ✓" : "存在失败项 ✗")")
    if !result.isHealthy {
        exit(1)
    }
}

private func runStart(args: [String]) throws {
    let server = parseServerOption(args)
    let detector = EnvironmentDetector()
    guard let pcGame = detector.findPlayCoverGame(preferredServer: server) else {
        throw R1999Error.bundleNotFound("请先用 PlayCover 导入游戏")
    }
    try PlayCoverManager().launchGame(at: pcGame.bundlePath)
    print("已启动 \(pcGame.displayName) (\(pcGame.bundlePath.path))")
}

private func runControls(args: [String]) throws {
    let server = parseServerOption(args)
    let detector = EnvironmentDetector()
    let bundleId = detector.findPlayCoverGame(preferredServer: server)?.bundleId ?? server.bundleId
    let pcMgr = PlayCoverManager()

    let positional = args.filter { !$0.hasPrefix("--") }
    let action = positional.first ?? "status"

    switch action {
    case "status":
        let exists = pcMgr.settingsFileExists(for: bundleId)
        let settings = try pcMgr.loadSettings(for: bundleId)
        print("Bundle ID         : \(bundleId)")
        print("设置文件存在      : \(exists ? "是" : "否（使用默认值）")")
        print("当前输入模式      : \(settings.controlMode.displayName) (keymapping=\(settings.keymapping))")
        print("窗口比例模式      : \(settings.windowMode.displayName) (resolution=\(settings.resolution), resizableAspectRatioType=\(settings.resizableAspectRatioType))")
        print("Metal 性能浮窗    : \(settings.metalHUD)")
        print("输入框禁用映射    : \(settings.noKMOnInput)")
        print("鼠标滚轮支持      : \(settings.enableScrollWheel)")
        print("隐藏标题栏        : \(settings.hideTitleBar)")
    case "native":
        let updated = try pcMgr.setControlMode(.native, for: bundleId)
        print("已切换为原生键鼠模式 (keymapping=\(updated.keymapping), noKMOnInput=\(updated.noKMOnInput), enableScrollWheel=\(updated.enableScrollWheel))。完全退出并重启游戏生效。")
    case "mapped":
        let updated = try pcMgr.setControlMode(.mapped, for: bundleId)
        print("已切换为 PlayCover 键位映射模式 (keymapping=\(updated.keymapping))。完全退出并重启游戏生效。")
    default:
        print("用法: r1999-cli controls [native|mapped|status]")
        exit(2)
    }
}

private func runConfig(args: [String]) throws {
    let store = ConfigStore()
    let positional = args.filter { !$0.hasPrefix("--") }
    let action = positional.first ?? "show"

    switch action {
    case "show":
        let cfg = try store.load()
        print("配置文件: \(store.configURL.path) (\(store.configExists ? "已存在" : "未创建，显示默认值"))")
        print("  removeLetterbox       = \(cfg.removeLetterbox)")
        print("  designResolutionMode  = \(cfg.designResolutionMode.rawValue)")
        print("  customDesignWidth     = \(Int(cfg.customDesignWidth))")
        print("  customDesignHeight    = \(Int(cfg.customDesignHeight))")
        print("  fpsCapMode            = \(cfg.fpsCapMode.rawValue)")
        print("  fixBackgroundDownload = \(cfg.fixBackgroundDownload)")
        print("  forceIPv4             = \(cfg.forceIPv4)")
        print("  enableMetalHUD        = \(cfg.enableMetalHUD)")
        if let off = cfg.cachedThresholdOffset {
            print(String(format: "  cachedThresholdOffset = 0x%llx", off))
        }
        if let off = cfg.cachedDesignOffset {
            print(String(format: "  cachedDesignOffset    = 0x%llx", off))
        }
        if let uuid = cfg.cachedUnityUUID {
            print("  cachedUnityUUID       = \(uuid)")
        }
    case "reset":
        try store.save(.default)
        print("已重置为默认配置: \(store.configURL.path)")
    case "set":
        guard positional.count >= 3 else {
            print("用法: r1999-cli config set <key> <value>")
            exit(2)
        }
        let key = positional[1]
        let value = positional[2]
        var cfg = try store.load()
        let boolVal = ["true", "1", "yes", "on"].contains(value.lowercased())

        switch key {
        case "removeLetterbox":
            cfg.removeLetterbox = boolVal
        case "designResolutionMode":
            guard let mode = DesignResolutionMode(rawValue: value) else {
                throw R1999Error.invalidPlist("可选值: native16x9 | macbook16x10 | ipad4x3 | custom")
            }
            cfg.designResolutionMode = mode
        case "customDesignWidth":
            guard let w = Double(value) else { throw R1999Error.invalidPlist("无效宽度: \(value)") }
            cfg.customDesignWidth = w
        case "customDesignHeight":
            guard let h = Double(value) else { throw R1999Error.invalidPlist("无效高度: \(value)") }
            cfg.customDesignHeight = h
        case "fpsCapMode":
            guard let mode = FPSCapMode(rawValue: value) else {
                throw R1999Error.invalidPlist("可选值: default | cap60 | cap120")
            }
            cfg.fpsCapMode = mode
        case "fixBackgroundDownload":
            cfg.fixBackgroundDownload = boolVal
        case "forceIPv4":
            cfg.forceIPv4 = boolVal
        case "enableMetalHUD":
            cfg.enableMetalHUD = boolVal
        default:
            throw R1999Error.invalidPlist("未知配置项: \(key)")
        }

        try store.save(cfg)
        print("已保存配置: \(key) = \(value)")
    default:
        print("用法: r1999-cli config [show|set <key> <value>|reset]")
        exit(2)
    }
}

private func runShortcut(args: [String]) throws {
    let server = parseServerOption(args)
    let detector = EnvironmentDetector()
    let mgr = ShortcutManager()
    let pcGame = detector.findPlayCoverGame(preferredServer: server)
    let positional = args.filter { !$0.hasPrefix("--") }
    let action = positional.first ?? "status"

    switch action {
    case "status":
        switch mgr.status(for: pcGame?.bundlePath) {
        case .installed(let shortcut, let target):
            print("已安装: \(shortcut.path) -> \(target.path)")
        case .notInstalled(let shortcut):
            print("未安装: \(shortcut.path)")
        case .broken(let shortcut, let target):
            print("已失效: \(shortcut.path) -> \(target.path)")
        case .conflict(let shortcut, let existing):
            print("存在冲突: \(shortcut.path) -> \(existing)")
        }
    case "install":
        guard let pcGame else {
            throw R1999Error.bundleNotFound("请先用 PlayCover 导入游戏")
        }
        let installed = try mgr.install(for: pcGame.bundlePath)
        print("Finder 入口已就绪: \(installed.path)")
    case "uninstall":
        try mgr.uninstall(for: pcGame?.bundlePath)
        print("Finder 入口已移除。")
    default:
        print("用法: r1999-cli shortcut [install|uninstall|status]")
        exit(2)
    }
}

// MARK: - Entry Point

let rawArgs = Array(CommandLine.arguments.dropFirst())
guard let subcommand = rawArgs.first else {
    printUsage()
    exit(0)
}
let subArgs = Array(rawArgs.dropFirst())

do {
    switch subcommand {
    case "status":
        runStatus(args: subArgs)
    case "scan":
        try runScan(args: subArgs)
    case "prepare":
        try runPrepare(args: subArgs)
    case "deploy":
        try runDeploy(args: subArgs)
    case "verify":
        try runVerify(args: subArgs)
    case "start":
        try runStart(args: subArgs)
    case "controls":
        try runControls(args: subArgs)
    case "config":
        try runConfig(args: subArgs)
    case "shortcut":
        try runShortcut(args: subArgs)
    case "-h", "--help", "help":
        printUsage()
    default:
        FileHandle.standardError.write(Data("[x] 未知子命令: \(subcommand)\n".utf8))
        printUsage()
        exit(2)
    }
} catch {
    FileHandle.standardError.write(Data("[x] \(error.localizedDescription)\n".utf8))
    exit(1)
}
