import AppKit
import Foundation
import R1999Core
import SwiftUI

public enum SidebarTab: String, CaseIterable, Identifiable {
    case dashboard
    case wizard
    case settings
    case diagnostics
    case maintenance

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .dashboard:   return "箱中总览"
        case .wizard:      return "安装向导"
        case .settings:    return "画面与输入"
        case .diagnostics: return "诊断与日志"
        case .maintenance: return "维护与卸载"
        }
    }

    public var englishCode: String {
        switch self {
        case .dashboard:   return "DOSSIER"
        case .wizard:      return "CHRONOMETER"
        case .settings:    return "OPTICS"
        case .diagnostics: return "TELEMETRY"
        case .maintenance: return "MAINTENANCE"
        }
    }

    public var systemImage: String {
        switch self {
        case .dashboard:   return "briefcase.fill"
        case .wizard:      return "dial.medium.fill"
        case .settings:    return "slider.horizontal.3"
        case .diagnostics: return "waveform.path.ecg.rectangle"
        case .maintenance: return "wrench.and.screwdriver.fill"
        }
    }
}

public enum WizardStep: Int, CaseIterable, Identifiable {
    case environment = 1
    case prepareIPA = 2
    case importPlayCover = 3
    case deployAndLaunch = 4

    public var id: Int { rawValue }

    public var roman: String {
        switch self {
        case .environment:     return "I"
        case .prepareIPA:      return "II"
        case .importPlayCover: return "III"
        case .deployAndLaunch: return "IV"
        }
    }

    public var title: String {
        switch self {
        case .environment:     return "环境体检"
        case .prepareIPA:      return "准备本机导入包"
        case .importPlayCover: return "导入 PlayCover"
        case .deployAndLaunch: return "部署与启动"
        }
    }

    public var shortTitle: String {
        switch self {
        case .environment:     return "环境体检"
        case .prepareIPA:      return "生成 IPA"
        case .importPlayCover: return "导入游戏"
        case .deployAndLaunch: return "部署启动"
        }
    }
}

public struct StatusBanner: Identifiable, Equatable {
    public let id = UUID()
    public let tone: StatusTone
    public let title: String
    public let detail: String?

    public init(tone: StatusTone, title: String, detail: String? = nil) {
        self.tone = tone
        self.title = title
        self.detail = detail
    }
}

@MainActor
public final class AppViewModel: ObservableObject {
    // MARK: - Core Services
    public let paths: R1999Paths
    public let artwork: ThemeArtworkProvider

    private let configStore: ConfigStore
    private let detector: EnvironmentDetector
    private let scanner: SignatureScanner
    private let ipaPreparer: IPAPreparer
    private let deployer: GameDeployer
    private let playCoverManager: PlayCoverManager
    private let shortcutManager: ShortcutManager
    private let uninstaller: Uninstaller

    // MARK: - Navigation & UI State
    @Published public var selectedTab: SidebarTab = .dashboard
    @Published public var selectedWizardStep: WizardStep = .environment
    @Published public var autoPollImport: Bool = false

    @Published public var isBusy: Bool = false
    @Published public var busyTitle: String = ""
    @Published public var banner: StatusBanner?

    // MARK: - Environment & Inspection State
    @Published public var snapshot: EnvironmentSnapshot?
    @Published public var scanReport: BinaryScanReport?
    @Published public var deployCheck: DeployCheckResult?
    @Published public var deployedBundledConfig: R1999Config?
    @Published public var lastShellLog: String = ""
    @Published public var latestShellLogURL: URL?
    @Published public var logs: [LogLine] = []

    // MARK: - Wizard State
    @Published public var lastPreparedIPAURL: URL?
    @Published public var autoConfigureNativeOnDeploy: Bool = true
    @Published public var installShortcutOnDeploy: Bool = true

    // MARK: - Settings State
    @Published public var config: R1999Config = .default
    @Published public var playCoverSettings: PlayCoverSettings = .recommendedNative
    @Published public var playCoverSettingsDirty: Bool = false

    // MARK: - Maintenance / Safe Uninstall State
    @Published public var cleanupItems: [CleanupItem] = []
    @Published public var selectedCleanupIDs: Set<String> = []
    @Published public var showTrashConfirmation: Bool = false

    private var pollTask: Task<Void, Never>?
    private var suppressConfigAutoSave = true

    public init(paths: R1999Paths = .default, initialTab: SidebarTab = .dashboard) {
        self.paths = paths
        self.artwork = ThemeArtworkProvider()
        self.configStore = ConfigStore(paths: paths)
        self.detector = EnvironmentDetector(paths: paths)
        self.scanner = SignatureScanner()
        self.ipaPreparer = IPAPreparer(paths: paths)
        self.deployer = GameDeployer(paths: paths)
        self.playCoverManager = PlayCoverManager(paths: paths)
        self.shortcutManager = ShortcutManager(paths: paths)
        self.uninstaller = Uninstaller(paths: paths)
        self.selectedTab = initialTab

        // Discover any existing prepared IPA in build cache
        self.lastPreparedIPAURL = Self.findLatestCachedIPA(in: paths.buildCacheDirectory)
    }

    deinit {
        pollTask?.cancel()
    }

    // MARK: - Derived Properties

    public var activeBundleId: String {
        snapshot?.activeGame?.bundleId ?? GameServer.cn.bundleId
    }

    public var isEnvironmentReady: Bool {
        guard let snap = snapshot else { return false }
        return snap.isAppleSilicon && snap.hasXcodeCLT && snap.hasPlayCover && snap.appStoreGame != nil
    }

    public var hasPreparedIPA: Bool {
        if let url = lastPreparedIPAURL {
            return FileManager.default.fileExists(atPath: url.path)
        }
        return false
    }

    public var isPlayCoverImported: Bool {
        snapshot?.playCoverGame != nil
    }

    public var isDeployedHealthy: Bool {
        deployCheck?.isHealthy == true
    }

    /// True when PlayCover is imported and either the on-disk UnityFramework bytes OR the
    /// bundled `r1999-config.plist` inside the game `.app` differ from the user's current `R1999Config`.
    public var needsDiskPatchApply: Bool {
        guard isPlayCoverImported else {
            return false
        }
        if let rep = scanReport, rep.isCompatible {
            let thresholdMatches = (config.removeLetterbox && rep.thresholdState == .patched)
                || (!config.removeLetterbox && rep.thresholdState == .original)
            let target = config.effectiveDesignDimensions
            let curW = Double(rep.designWidth ?? 0)
            let curH = Double(rep.designHeight ?? 0)
            let designMatches = rep.designOffset == nil
                || (abs(curW - target.width) < 1.0 && abs(curH - target.height) < 1.0)
            if !thresholdMatches || !designMatches {
                return true
            }
        }
        guard let deployed = deployedBundledConfig else {
            return true
        }
        let curDims = config.effectiveDesignDimensions
        let depDims = deployed.effectiveDesignDimensions
        return deployed.removeLetterbox != config.removeLetterbox
            || abs(depDims.width - curDims.width) >= 1.0
            || abs(depDims.height - curDims.height) >= 1.0
            || deployed.fpsCapMode != config.fpsCapMode
            || deployed.enableMetalHUD != config.enableMetalHUD
            || deployed.fixBackgroundDownload != config.fixBackgroundDownload
            || deployed.forceIPv4 != config.forceIPv4
    }

    public var recommendedWizardStep: WizardStep {
        if isPlayCoverImported {
            return .deployAndLaunch
        }
        if hasPreparedIPA {
            return .importPlayCover
        }
        if isEnvironmentReady {
            return .prepareIPA
        }
        return .environment
    }

    public func wizardState(for step: WizardStep) -> ChronometerStepState {
        switch step {
        case .environment:
            if isEnvironmentReady { return .completed }
            return selectedWizardStep == step ? .active : .warning
        case .prepareIPA:
            if isPlayCoverImported || hasPreparedIPA { return .completed }
            return selectedWizardStep == step ? .active : .pending
        case .importPlayCover:
            if isPlayCoverImported { return .completed }
            return selectedWizardStep == step ? .active : .pending
        case .deployAndLaunch:
            if isDeployedHealthy { return .completed }
            return selectedWizardStep == step ? .active : .pending
        }
    }

    public var formattedLogsText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return logs.map { line in
            let ts = formatter.string(from: line.timestamp)
            let tag: String
            switch line.level {
            case .info:    tag = "INFO"
            case .success: tag = " OK "
            case .warning: tag = "WARN"
            case .error:   tag = "ERR "
            case .command: tag = "CMD "
            }
            return "[\(ts)] [\(tag)] \(line.message)"
        }.joined(separator: "\n")
    }

    // MARK: - Refresh & Detection

    public func initialLoad() async {
        await refreshAll(adjustWizardStep: true)
    }

    public func refreshAll(adjustWizardStep: Bool = false) async {
        let detector = self.detector
        let configStore = self.configStore
        let playCoverManager = self.playCoverManager
        let scanner = self.scanner
        let deployer = self.deployer
        let uninstaller = self.uninstaller
        let buildCacheDir = self.paths.buildCacheDirectory

        let result = await Task.detached(priority: .userInitiated) { () -> RefreshPayload in
            let snap = detector.detect(preferredServer: .cn)
            let bundleId = snap.activeGame?.bundleId ?? GameServer.cn.bundleId
            let cfg = (try? configStore.load(bundleId: bundleId)) ?? .default
            let pcSettings = (try? playCoverManager.loadSettings(for: bundleId)) ?? .recommendedNative
            let shellLogURL = configStore.latestShellLogURL(bundleId: bundleId)
            let shellLog = configStore.readLastShellLog(bundleId: bundleId) ?? ""
            let cleanup = uninstaller.inspectCleanupItems()
            let cachedIPA = Self.findLatestCachedIPA(in: buildCacheDir)

            var report: BinaryScanReport?
            var check: DeployCheckResult?
            var bundledCfg: R1999Config?

            if let pcGame = snap.playCoverGame {
                bundledCfg = configStore.loadBundledConfig(from: pcGame.bundlePath)
                check = try? deployer.verify(
                    playCoverApp: pcGame,
                    preferredServer: pcGame.server,
                    playToolsDirectory: snap.playToolsDirectoryURL
                )
                report = check?.scanReport ?? (try? scanner.scan(bundle: pcGame))
            } else if let asGame = snap.appStoreGame {
                report = try? scanner.scan(bundle: asGame)
            }

            return RefreshPayload(
                snapshot: snap,
                config: cfg,
                deployedBundledConfig: bundledCfg,
                playCoverSettings: pcSettings,
                scanReport: report,
                deployCheck: check,
                shellLog: shellLog,
                shellLogURL: shellLogURL,
                cleanupItems: cleanup,
                cachedIPA: cachedIPA
            )
        }.value

        suppressConfigAutoSave = true
        self.snapshot = result.snapshot
        self.config = result.config
        self.deployedBundledConfig = result.deployedBundledConfig
        self.playCoverSettings = result.playCoverSettings
        self.playCoverSettingsDirty = false
        self.scanReport = result.scanReport
        self.deployCheck = result.deployCheck
        self.lastShellLog = result.shellLog
        self.latestShellLogURL = result.shellLogURL
        self.cleanupItems = result.cleanupItems
        if let ipa = result.cachedIPA {
            self.lastPreparedIPAURL = ipa
        }

        // Preserve existing cleanup selection or default to recommended items that exist
        let existingIDs = Set(result.cleanupItems.filter(\.exists).map(\.id))
        if selectedCleanupIDs.isEmpty {
            selectedCleanupIDs = Set(
                result.cleanupItems
                    .filter { $0.exists && $0.isRecommendedDefault }
                    .map(\.id)
            )
        } else {
            selectedCleanupIDs = selectedCleanupIDs.intersection(existingIDs)
        }

        // Refresh runtime local game icon (never bundled in repo)
        var bundlePaths: [String] = []
        var explicitIcons: [String] = []
        if let pc = result.snapshot.playCoverGame {
            bundlePaths.append(pc.outerAppPath.path)
            if let icon = pc.iconPath { explicitIcons.append(icon.path) }
        }
        if let appStore = result.snapshot.appStoreGame {
            bundlePaths.append(appStore.outerAppPath.path)
            if let icon = appStore.iconPath { explicitIcons.append(icon.path) }
        }
        artwork.refreshGameIcon(preferredPaths: bundlePaths, explicitIconPaths: explicitIcons)

        if adjustWizardStep {
            self.selectedWizardStep = recommendedWizardStep
        }

        if isPlayCoverImported && autoPollImport {
            setAutoPollImport(false)
            showBanner(.success, title: "已检测到 PlayCover 游戏导入", detail: "现在可以进入步骤 IV 一键部署启动壳。")
            selectedWizardStep = .deployAndLaunch
        }

        suppressConfigAutoSave = false
    }

    // MARK: - Reactive Config Persistence

    public func persistConfigChange(requiresDiskRepatch: Bool = false) {
        guard !suppressConfigAutoSave else { return }
        do {
            try configStore.save(config, bundleId: activeBundleId)
            appendLog(.success, "已保存运行配置至本机 config.plist")
            if requiresDiskRepatch && isPlayCoverImported {
                showBanner(
                    .warning,
                    title: "设置已暂存（请点击应用到游戏）",
                    detail: "点击「保存并应用到游戏（重签部署）」将配置内嵌至游戏包并完成 UnityFramework 预补丁（约 2 秒），绕过 macOS 沙盒 TCC 限制。"
                )
            } else {
                showBanner(.success, title: "配置已保存", detail: "请点击「保存并应用到游戏」写入游戏包内生效。")
            }
        } catch {
            appendLog(.error, "保存配置失败：\(error.localizedDescription)")
            showBanner(.danger, title: "保存配置失败", detail: error.localizedDescription)
        }
    }

    public func saveAndApplyDisplayPatch() {
        guard !isBusy else { return }
        let bundleId = activeBundleId
        do {
            try configStore.save(config, bundleId: bundleId)
            appendLog(.success, "已同步最新画面配置，准备对 UnityFramework 执行磁盘预补丁与重签部署...")
        } catch {
            appendLog(.error, "保存配置失败：\(error.localizedDescription)")
            showBanner(.danger, title: "保存配置失败", detail: error.localizedDescription)
            return
        }
        deployToPlayCover(configureNativeControls: false, ensureShortcut: false)
    }

    public func applyControlMode(_ mode: PlayCoverControlMode) {
        switch mode {
        case .native:
            playCoverSettings.keymapping = false
            playCoverSettings.noKMOnInput = true
            playCoverSettings.enableScrollWheel = true
        case .mapped:
            playCoverSettings.keymapping = true
        }
        playCoverSettingsDirty = true
    }

    public func savePlayCoverSettings() {
        let bundleId = activeBundleId
        do {
            try playCoverManager.saveSettings(playCoverSettings, for: bundleId)
            playCoverSettingsDirty = false
            appendLog(.success, "已写入 PlayCover 设置：\(playCoverManager.settingsURL(for: bundleId).lastPathComponent)")
            let restartHint = (snapshot?.isGameRunning == true)
                ? "检测到游戏正在运行，请重启游戏使新输入设置生效。"
                : "已保留 PlayCover 其余自定义字段，下次启动游戏即生效。"
            showBanner(.success, title: "PlayCover 输入设置已同步", detail: restartHint)
        } catch {
            appendLog(.error, "写入 PlayCover 设置失败：\(error.localizedDescription)")
            showBanner(.danger, title: "写入 PlayCover 设置失败", detail: error.localizedDescription)
        }
    }

    // MARK: - Wizard & Deployment Operations

    public func prepareLocalIPA() {
        guard !isBusy else { return }
        let preparer = self.ipaPreparer
        let source = self.snapshot?.appStoreGame
        let server = source?.server ?? .cn

        runTask(title: "正在编译启动壳并打包本机导入 IPA...") { [weak self] logHandler in
            let res = try preparer.prepareLocalIPA(
                sourceBundle: source,
                preferredServer: server,
                revealInFinder: true,
                log: logHandler
            )
            await MainActor.run {
                self?.lastPreparedIPAURL = res.ipaURL
                let mb = Double(res.ipaSizeBytes) / 1_048_576.0
                self?.showBanner(
                    .success,
                    title: "本机导入 IPA 已就绪（\(String(format: "%.1f MB", mb))）",
                    detail: "已在 Finder 中高亮显示，请前往步骤 III 将其拖入 PlayCover。"
                )
                self?.selectedWizardStep = .importPlayCover
            }
        }
    }

    public func deployToPlayCover(
        configureNativeControls: Bool = false,
        ensureShortcut: Bool = false
    ) {
        guard !isBusy else { return }
        let deployer = self.deployer
        let pcMgr = self.playCoverManager
        let scMgr = self.shortcutManager
        let cfgStore = self.configStore
        let targetApp = self.snapshot?.playCoverGame
        let playTools = self.snapshot?.playToolsDirectoryURL
        let currentConfig = self.config

        runTask(title: "正在编译并原子部署启动壳至 PlayCover...") { [weak self] logHandler in
            let res = try deployer.deploy(
                playCoverApp: targetApp,
                preferredServer: targetApp?.server ?? .cn,
                playToolsDirectory: playTools,
                configStore: cfgStore,
                log: logHandler
            )

            // Sync PlayCover window dimensions & resolution=6 (free resizable) to match current design resolution mode
            do {
                var pcSettings = (try? pcMgr.loadSettings(for: res.bundle.bundleId)) ?? .recommendedNative
                pcSettings.syncForDesignMode(
                    currentConfig.designResolutionMode,
                    customWidth: currentConfig.customDesignWidth,
                    customHeight: currentConfig.customDesignHeight
                )
                if configureNativeControls {
                    pcSettings.keymapping = false
                    pcSettings.noKMOnInput = true
                    pcSettings.enableScrollWheel = true
                }
                try pcMgr.saveSettings(pcSettings, for: res.bundle.bundleId)
                logHandler(LogLine(
                    level: .success,
                    message: "已同步 PlayCover 窗口尺寸：\(pcSettings.windowWidth)×\(pcSettings.windowHeight) (resolution=\(pcSettings.resolution), aspectRatio=\(pcSettings.aspectRatio))"
                ))
                if configureNativeControls {
                    logHandler(LogLine(level: .success, message: "已自动配置 PlayCover 原生键鼠模式（修复登录框输入）"))
                }
            } catch {
                logHandler(LogLine(level: .warning, message: "PlayCover 窗口设置写入失败：\(error.localizedDescription)"))
            }

            if ensureShortcut {
                do {
                    let link = try scMgr.install(for: res.bundle.bundlePath)
                    logHandler(LogLine(level: .success, message: "Finder 快捷入口已就绪：\(link.path)"))
                } catch {
                    logHandler(LogLine(level: .warning, message: "快捷入口未自动创建：\(error.localizedDescription)"))
                }
            }

            await MainActor.run {
                self?.showBanner(
                    .success,
                    title: "启动壳部署并校验通过",
                    detail: "已原子替换至 \(res.bundle.versionSummary)，动态偏移 \(res.scanReport.thresholdOffsetHex ?? "-") 与 PlayCover 窗口尺寸已同步。"
                )
            }
        }
    }

    public func verifyInstallation() {
        guard !isBusy else { return }
        let scanner = self.scanner
        let deployer = self.deployer
        let snap = self.snapshot

        runTask(title: "正在执行动态特征码与部署完整性校验...") { [weak self] logHandler in
            if let pcGame = snap?.playCoverGame {
                logHandler(LogLine(level: .info, message: "校验 PlayCover 游戏包：\(pcGame.bundlePath.path)"))
                let check = try deployer.verify(
                    playCoverApp: pcGame,
                    preferredServer: pcGame.server,
                    playToolsDirectory: snap?.playToolsDirectoryURL
                )
                for item in check.checks {
                    let lvl: LogLine.Level = item.status == .passed ? .success : (item.status == .warning ? .warning : .error)
                    logHandler(LogLine(level: lvl, message: "[\(item.title)] \(item.detail)"))
                }
                await MainActor.run {
                    self?.deployCheck = check
                    if let rep = check.scanReport { self?.scanReport = rep }
                    self?.showBanner(
                        check.isHealthy ? .success : .warning,
                        title: check.isHealthy ? "全部校验项通过" : "检测到需要处理的异常项",
                        detail: "共检查 \(check.checks.count) 项，请在「诊断与日志」查看详情。"
                    )
                }
            } else if let asGame = snap?.appStoreGame {
                logHandler(LogLine(level: .info, message: "扫描 App Store 原件（只读）：\(asGame.bundlePath.path)"))
                let report = try scanner.scan(bundle: asGame)
                logHandler(LogLine(
                    level: report.isCompatible ? .success : .error,
                    message: "扫描结果: state=\(report.thresholdState.rawValue), threshold=\(report.thresholdOffsetHex ?? "-"), design=\(report.designOffsetHex ?? "-") (\(report.matchedSection ?? "-"))"
                ))
                await MainActor.run {
                    self?.scanReport = report
                    self?.showBanner(
                        report.isCompatible ? .success : .danger,
                        title: report.isCompatible ? "App Store 原件特征码兼容" : "未能匹配特征码",
                        detail: "版本 \(asGame.versionSummary) · 偏移 \(report.thresholdOffsetHex ?? "-")"
                    )
                }
            } else {
                throw R1999Error.bundleNotFound("未检测到 App Store 或 PlayCover 游戏安装")
            }
        }
    }

    // MARK: - Launch & External Helpers

    public func launchGame() {
        guard let pcGame = snapshot?.playCoverGame else {
            selectedTab = .wizard
            selectedWizardStep = recommendedWizardStep
            showBanner(.info, title: "请先完成 PlayCover 导入与部署", detail: "已为你跳转至安装向导。")
            return
        }
        do {
            try playCoverManager.launchGame(at: pcGame.bundlePath)
            appendLog(.success, "已启动游戏：\(pcGame.displayName) \(pcGame.versionSummary)")
            showBanner(.success, title: "正在启动《重返未来：1999》", detail: "如为首次启动，请稍候片刻待 Unity 引擎初始化。")
            Task {
                try? await Task.sleep(for: .seconds(2))
                await refreshAll()
            }
        } catch {
            appendLog(.error, "启动游戏失败：\(error.localizedDescription)")
            showBanner(.danger, title: "启动游戏失败", detail: error.localizedDescription)
        }
    }

    public func openPlayCover() {
        do {
            try playCoverManager.openPlayCover(at: snapshot?.playCoverAppURL)
            appendLog(.info, "已打开 PlayCover")
        } catch {
            showBanner(.warning, title: "无法打开 PlayCover", detail: "请确认已将 PlayCover.app 拖入「应用程序」文件夹。")
        }
    }

    public func openPlayCoverDownloadPage() {
        if let url = URL(string: "https://playcover.io") {
            NSWorkspace.shared.open(url)
        }
    }

    public func triggerXcodeCLTInstall() {
        do {
            try detector.triggerXcodeCLTInstall()
            appendLog(.info, "已唤起系统 Xcode Command Line Tools 安装向导")
            showBanner(.info, title: "已唤起 Xcode CLT 安装弹窗", detail: "安装完成后请点击「刷新检测」。")
        } catch {
            showBanner(.danger, title: "无法启动 CLT 安装器", detail: error.localizedDescription)
        }
    }

    public func revealPreparedIPA() {
        guard let url = lastPreparedIPAURL, FileManager.default.fileExists(atPath: url.path) else {
            openDirectory(paths.buildCacheDirectory, createIfMissing: true)
            return
        }
        try? playCoverManager.revealInFinder(url)
    }

    public func setAutoPollImport(_ enabled: Bool) {
        autoPollImport = enabled
        pollTask?.cancel()
        pollTask = nil

        guard enabled else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled, let self else { break }
                await self.refreshAll()
                if self.isPlayCoverImported {
                    break
                }
            }
        }
    }

    // MARK: - Shortcut & Folders

    public func installShortcut() {
        guard let pcGame = snapshot?.playCoverGame else {
            showBanner(.warning, title: "尚未导入 PlayCover 游戏", detail: "请先完成 PlayCover 导入后再创建快捷入口。")
            return
        }
        do {
            let link = try shortcutManager.install(for: pcGame.bundlePath)
            appendLog(.success, "已创建 Finder 快捷入口：\(link.path)")
            showBanner(.success, title: "Finder 快捷入口已创建", detail: link.path)
            Task { await refreshAll() }
        } catch {
            appendLog(.error, "创建快捷入口失败：\(error.localizedDescription)")
            showBanner(.danger, title: "创建快捷入口失败", detail: error.localizedDescription)
        }
    }

    public func removeShortcut() {
        do {
            try shortcutManager.uninstall(for: snapshot?.playCoverGame?.bundlePath)
            appendLog(.success, "已移除 Finder 快捷入口")
            showBanner(.success, title: "已移除 Finder 快捷入口")
            Task { await refreshAll() }
        } catch {
            appendLog(.error, "移除快捷入口失败：\(error.localizedDescription)")
            showBanner(.danger, title: "移除快捷入口失败", detail: error.localizedDescription)
        }
    }

    public func openDirectory(_ url: URL, createIfMissing: Bool = false) {
        do {
            try playCoverManager.openDirectory(url, createIfMissing: createIfMissing)
        } catch {
            showBanner(.warning, title: "无法打开目录", detail: url.path)
        }
    }

    public func revealFile(_ url: URL) {
        if FileManager.default.fileExists(atPath: url.path) {
            try? playCoverManager.revealInFinder(url)
        } else {
            openDirectory(url.deletingLastPathComponent(), createIfMissing: true)
        }
    }

    // MARK: - Safe Trash Uninstall

    public var selectedCleanupItems: [CleanupItem] {
        cleanupItems.filter { $0.exists && selectedCleanupIDs.contains($0.id) }
    }

    public var selectedCleanupTotalBytes: UInt64 {
        selectedCleanupItems.reduce(0) { $0 + $1.sizeBytes }
    }

    public func toggleCleanupSelection(_ id: String) {
        if selectedCleanupIDs.contains(id) {
            selectedCleanupIDs.remove(id)
        } else {
            selectedCleanupIDs.insert(id)
        }
    }

    public func executeSelectedTrashCleanup() {
        let items = selectedCleanupItems
        guard !items.isEmpty else { return }

        do {
            let trashed = try uninstaller.moveToTrash(items: items)
            appendLog(.success, "已安全移入废纸篓 \(trashed.count) 个项目（可随时从废纸篓还原）")
            showBanner(.success, title: "已安全移入废纸篓", detail: "共移入 \(trashed.count) 个项目，不会影响 App Store 原版游戏。")
            selectedCleanupIDs.removeAll()
            Task { await refreshAll() }
        } catch {
            appendLog(.error, "移入废纸篓失败：\(error.localizedDescription)")
            showBanner(.danger, title: "移入废纸篓失败", detail: error.localizedDescription)
        }
    }

    // MARK: - Clipboard & Diagnostics Helpers

    public func copyDiagnosticsSummary() {
        var lines: [String] = []
        lines.append("=== 重返未来：1999 Mac 助手 诊断报告 ===")
        if let snap = snapshot {
            lines.append("系统: macOS \(snap.macOSVersionString) (\(snap.architecture))")
            lines.append("Xcode CLT: \(snap.hasXcodeCLT ? (snap.xcodeCLTPath ?? "已安装") : "未安装")")
            lines.append("PlayCover: \(snap.playCoverAppURL?.path ?? "未安装")")
            lines.append("PlayTools: \(snap.playToolsDirectoryURL?.path ?? "未找到")")
            lines.append("App Store 游戏: \(snap.appStoreGame.map { "\($0.displayName) \($0.versionSummary) [\($0.bundleId)]" } ?? "未检测到")")
            lines.append("PlayCover 游戏: \(snap.playCoverGame.map { "\($0.displayName) \($0.versionSummary) [\($0.bundleId)]" } ?? "未导入")")
        }
        if let rep = scanReport {
            lines.append("--- Mach-O & 动态特征码 ---")
            lines.append("Binary: \(rep.binaryPath.path)")
            lines.append("Unity UUID: \(rep.unityUUID ?? "-")")
            lines.append("Unity cryptid: \(rep.unityCryptID.map(String.init) ?? "-") | Main cryptid: \(rep.mainExecCryptID.map(String.init) ?? "-")")
            lines.append("Threshold: \(rep.thresholdState.rawValue) @ \(rep.thresholdOffsetHex ?? "-") (section=\(rep.matchedSection ?? "-"), reg=\(rep.matchedRegister.map { "w\($0)" } ?? "-"))")
            lines.append("DesignRes: \(rep.designOffsetHex ?? "-") (\(rep.designWidth.map { Int($0) } ?? 0)x\(rep.designHeight.map { Int($0) } ?? 0), verified=\(rep.designVerified))")
        }
        copyToPasteboard(lines.joined(separator: "\n"))
        showBanner(.info, title: "已复制诊断报告至剪贴板")
    }

    public func copyToPasteboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    public func clearLogs() {
        logs.removeAll()
    }

    // MARK: - Internal Task Runner

    private func runTask(
        title: String,
        operation: @escaping @Sendable (@escaping LogHandler) async throws -> Void
    ) {
        isBusy = true
        busyTitle = title
        appendLog(.info, "▶ \(title)")

        let logHandler: LogHandler = { [weak self] line in
            Task { @MainActor in
                self?.logs.append(line)
            }
        }

        Task { [weak self] in
            do {
                try await Task.detached(priority: .userInitiated) {
                    try await operation(logHandler)
                }.value
                await self?.refreshAll()
            } catch {
                await MainActor.run {
                    self?.appendLog(.error, error.localizedDescription)
                    self?.showBanner(.danger, title: "操作未完成", detail: error.localizedDescription)
                }
            }

            await MainActor.run {
                self?.isBusy = false
                self?.busyTitle = ""
            }
        }
    }

    public func appendLog(_ level: LogLine.Level, _ message: String) {
        logs.append(LogLine(level: level, message: message))
    }

    public func showBanner(_ tone: StatusTone, title: String, detail: String? = nil) {
        banner = StatusBanner(tone: tone, title: title, detail: detail)
    }

    public func dismissBanner() {
        banner = nil
    }

    nonisolated private static func findLatestCachedIPA(in dir: URL) -> URL? {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }
        let ipas = items.filter { $0.pathExtension.lowercased() == "ipa" }
        return ipas.max { lhs, rhs in
            let d1 = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let d2 = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return d1 < d2
        }
    }
}

private struct RefreshPayload: Sendable {
    let snapshot: EnvironmentSnapshot
    let config: R1999Config
    let deployedBundledConfig: R1999Config?
    let playCoverSettings: PlayCoverSettings
    let scanReport: BinaryScanReport?
    let deployCheck: DeployCheckResult?
    let shellLog: String
    let shellLogURL: URL?
    let cleanupItems: [CleanupItem]
    let cachedIPA: URL?
}

public func formatByteSize(_ bytes: UInt64) -> String {
    let formatter = ByteCountFormatter()
    formatter.allowedUnits = [.useKB, .useMB, .useGB]
    formatter.countStyle = .file
    return formatter.string(fromByteCount: Int64(bytes))
}
