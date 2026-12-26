import AppKit
import R1999Core
import SwiftUI

public struct DashboardView: View {
    @ObservedObject public var viewModel: AppViewModel
    @ObservedObject private var artwork: ThemeArtworkProvider

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
        self.artwork = viewModel.artwork
    }

    public var body: some View {
        GeometryReader { geo in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    // Dramatic Official Launcher Showcase Stage
                    launcherHeroStage

                    // Bottom 3-Column Smoked-Glass Status Deck (fits cleanly within default 750pt height!)
                    HStack(alignment: .top, spacing: 14) {
                        pipelineDeckCard
                        policyDeckCard
                        signatureDeckCard
                    }
                }
                .padding(.horizontal, 26)
                .padding(.top, 26)
                .padding(.bottom, 22)
                .frame(minHeight: geo.size.height, alignment: .bottom)
            }
        }
    }

    // MARK: - Dramatic Official Launcher Hero Showcase

    private var launcherHeroStage: some View {
        ZStack(alignment: .bottomTrailing) {
            // Subtle architectural film-frame hairline & "1999" editorial watermark
            VStack {
                HStack {
                    HStack(spacing: 8) {
                        Rectangle()
                            .fill(R1999Palette.vermilionBright)
                            .frame(width: 18, height: 2)
                        Text("ARCHIVE LAUNCHER · MAC SUITCASE")
                            .font(R1999Font.eyebrow(10))
                            .tracking(2.4)
                            .foregroundStyle(R1999Palette.champagneGold)
                    }

                    Spacer()

                    Button {
                        Task { await viewModel.refreshAll() }
                    } label: {
                        Label("刷新检测", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(SmokedGlassButtonStyle())
                    .disabled(viewModel.isBusy)
                }
                Spacer()
            }

            // Right-aligned Sonetto (十四行诗) Official Standee with subtle bottom feather
            if let standee = artwork.sonettoPortrait {
                Image(nsImage: standee)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 365)
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .black, location: 0.0),
                                .init(color: .black, location: 0.80),
                                .init(color: .black.opacity(0.2), location: 0.96),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .shadow(color: Color.black.opacity(0.55), radius: 22, x: -8, y: 6)
                    .offset(x: 12, y: 14)
                    .allowsHitTesting(false)
            }

            // Left-aligned Official Wordmark, Status Badges & Primary Vermilion CTA
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 14) {
                    Spacer(minLength: 42)

                    // Official Reverse: 1999 Wordmark Logo
                    if let logo = artwork.officialLogoLight {
                        Image(nsImage: logo)
                            .resizable()
                            .renderingMode(.template)
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(height: 112)
                            .foregroundStyle(
                                LinearGradient(
                                    colors: [R1999Palette.ivoryPrimary, Color(hex: 0xECE1CB)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .shadow(color: Color.black.opacity(0.75), radius: 14, x: 0, y: 4)
                    } else {
                        Text("重返未来：1999")
                            .font(R1999Font.display(36, weight: .bold))
                            .foregroundStyle(R1999Palette.ivoryPrimary)
                    }

                    // Subtitle & Live Version Readout
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            if let game = viewModel.snapshot?.activeGame {
                                StatusPill(game.server.displayName, tone: .gold)
                                Text(game.versionSummary)
                                    .font(R1999Font.mono(12.5, weight: .semibold))
                                    .foregroundStyle(R1999Palette.ivoryPrimary)
                                    .shadow(color: .black.opacity(0.8), radius: 4)
                                Text("·")
                                    .foregroundStyle(R1999Palette.champagneGold)
                                Text(game.isPlayCoverFlattened ? "PlayCover 已就绪" : "App Store 原件（待导入 PlayCover）")
                                    .font(R1999Font.body(12.5, weight: .medium))
                                    .foregroundStyle(R1999Palette.ivorySecondary)
                            } else {
                                Text("尚未在本机检测到《重返未来：1999》，请先从 Mac App Store 安装 iPad 版")
                                    .font(R1999Font.body(13))
                                    .foregroundStyle(R1999Palette.ivorySecondary)
                            }
                        }

                        HStack(spacing: 8) {
                            dynamicScanBadge

                            if viewModel.snapshot?.isGameRunning == true {
                                StatusPill("游戏运行中", tone: .vermilion, icon: "play.circle.fill")
                            } else if viewModel.isDeployedHealthy {
                                StatusPill("免黑边启动壳已部署", tone: .success, icon: "checkmark.shield.fill")
                            } else {
                                StatusPill("零硬编码动态适配引擎", tone: .neutral, icon: "sparkles")
                            }
                        }
                    }

                    // Primary Vermilion CTA + Sleek Smoked-Glass Secondary Actions
                    HStack(spacing: 10) {
                        if viewModel.isPlayCoverImported {
                            Button {
                                viewModel.launchGame()
                            } label: {
                                Label("启动游戏", systemImage: "play.fill")
                            }
                            .buttonStyle(VermilionPrimaryButtonStyle(large: true))
                            .disabled(viewModel.isBusy)

                            Button {
                                viewModel.deployToPlayCover(configureNativeControls: false, ensureShortcut: false)
                            } label: {
                                Label("重新部署启动壳", systemImage: "arrow.triangle.2.circlepath")
                            }
                            .buttonStyle(SmokedGlassButtonStyle())
                            .disabled(viewModel.isBusy)
                        } else {
                            Button {
                                viewModel.selectedTab = .wizard
                                viewModel.selectedWizardStep = viewModel.recommendedWizardStep
                            } label: {
                                Label("开始四步安装向导", systemImage: "dial.medium.fill")
                            }
                            .buttonStyle(VermilionPrimaryButtonStyle(large: true))
                            .disabled(viewModel.isBusy)
                        }

                        Button {
                            viewModel.verifyInstallation()
                        } label: {
                            Label("校验特征码与签名", systemImage: "checkmark.seal")
                        }
                        .buttonStyle(SmokedGlassButtonStyle())
                        .disabled(viewModel.isBusy || viewModel.snapshot?.activeGame == nil)
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: 560, alignment: .leading)

                Spacer(minLength: 180)
            }
        }
        .frame(height: 360)
    }

    @ViewBuilder
    private var dynamicScanBadge: some View {
        if let report = viewModel.scanReport {
            if report.isCompatible {
                StatusPill("动态特征码验证通过 · \(report.thresholdOffsetHex ?? "-")", tone: .success, icon: "cpu")
            } else {
                StatusPill("特征码未命中 (\(report.thresholdState.rawValue))", tone: .danger, icon: "exclamationmark.triangle")
            }
        } else if viewModel.snapshot?.activeGame != nil {
            StatusPill("等待特征码扫描", tone: .gold, icon: "magnifyingglass")
        } else {
            StatusPill("等待安装原版游戏", tone: .warning, icon: "arrow.down.app")
        }
    }

    // MARK: - Bottom 3-Column Smoked-Glass Telemetry Deck

    private var pipelineDeckCard: some View {
        SmokedGlassCard(
            eyebrow: "PIPELINE",
            title: "安装链路",
            padding: 15
        ) {
            VStack(spacing: 7) {
                compactStatusRow(
                    "Apple Silicon & CLT",
                    ok: (viewModel.snapshot?.isAppleSilicon == true) && (viewModel.snapshot?.hasXcodeCLT == true),
                    right: viewModel.snapshot?.hasXcodeCLT == true ? "已就绪" : "缺 CLT"
                )
                compactStatusRow(
                    "App Store 原件",
                    ok: viewModel.snapshot?.appStoreGame != nil,
                    right: viewModel.snapshot?.appStoreGame.map { "v\($0.shortVersion)" } ?? "未检测"
                )
                compactStatusRow(
                    "PlayCover 游戏",
                    ok: viewModel.isPlayCoverImported,
                    right: viewModel.isPlayCoverImported ? "已导入" : (viewModel.snapshot?.hasPlayCover == true ? "待导入" : "待安装")
                )
                compactStatusRow(
                    "Finder 快捷入口",
                    ok: viewModel.snapshot?.shortcutStatus.isInstalled == true,
                    right: viewModel.snapshot?.shortcutStatus.isInstalled == true ? "已创建" : "未创建"
                )
            }

            OrnamentalDivider(showCenterDiamond: false)

            Button {
                viewModel.selectedTab = .wizard
                viewModel.selectedWizardStep = viewModel.recommendedWizardStep
            } label: {
                HStack {
                    Text(viewModel.isDeployedHealthy ? "查看部署向导" : "继续完成配置")
                        .font(R1999Font.body(11.5, weight: .medium))
                    Spacer()
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(R1999Palette.goldBright)
            }
            .buttonStyle(.plain)
        }
    }

    private var policyDeckCard: some View {
        SmokedGlassCard(
            eyebrow: "DIRECTIVES",
            title: "画面与操控",
            padding: 15
        ) {
            VStack(spacing: 7) {
                compactKeyValue(
                    "去黑边补丁",
                    viewModel.config.removeLetterbox ? "开启 (0.7537)" : "关闭",
                    color: viewModel.config.removeLetterbox ? R1999Palette.statusSuccess : R1999Palette.ivoryMuted
                )
                compactKeyValue("设计分辨率", designResolutionCompact)
                compactKeyValue("帧率干预", fpsCompact)
                compactKeyValue(
                    "操控模式",
                    viewModel.playCoverSettings.controlMode == .native ? "原生键鼠（推荐）" : "键位映射",
                    color: viewModel.playCoverSettings.controlMode == .native ? R1999Palette.goldBright : R1999Palette.statusInfo
                )
            }

            OrnamentalDivider(showCenterDiamond: false)

            Button {
                viewModel.selectedTab = .settings
            } label: {
                HStack {
                    Text("调整画面、输入与网络")
                        .font(R1999Font.body(11.5, weight: .medium))
                    Spacer()
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(R1999Palette.goldBright)
            }
            .buttonStyle(.plain)
        }
    }

    private var signatureDeckCard: some View {
        SmokedGlassCard(
            eyebrow: "SIGNATURE ENGINE",
            title: "动态特征码",
            padding: 15
        ) {
            if let rep = viewModel.scanReport {
                VStack(spacing: 7) {
                    compactKeyValue(
                        "阈值偏移",
                        "\(rep.thresholdOffsetHex ?? "-") (\(rep.matchedSection ?? "-"))",
                        mono: true,
                        color: rep.isCompatible ? R1999Palette.statusSuccess : R1999Palette.statusDanger
                    )
                    compactKeyValue(
                        "设计分辨率",
                        "\(rep.designOffsetHex ?? "-") (\(rep.designWidth.map { Int($0) } ?? 0)×\(rep.designHeight.map { Int($0) } ?? 0))",
                        mono: true,
                        color: rep.designVerified ? R1999Palette.statusInfo : R1999Palette.statusWarning
                    )
                    compactKeyValue(
                        "Unity UUID",
                        rep.unityUUID.map { String($0.prefix(13)) + "…" } ?? "-",
                        mono: true
                    )
                    compactKeyValue(
                        "CryptID",
                        "Unity=\(rep.unityCryptID.map(String.init) ?? "-") · Main=\(rep.mainExecCryptID.map(String.init) ?? "-")",
                        mono: true
                    )
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("等待扫描 UnityFramework 二进制以确认跨版本特征码偏移。")
                        .font(R1999Font.body(11.5))
                        .foregroundStyle(R1999Palette.ivorySecondary)
                        .frame(minHeight: 84, alignment: .topLeading)
                }
            }

            OrnamentalDivider(showCenterDiamond: false)

            Button {
                viewModel.selectedTab = .diagnostics
            } label: {
                HStack {
                    Text("打开完整 Mach-O 诊断")
                        .font(R1999Font.body(11.5, weight: .medium))
                    Spacer()
                    Image(systemName: "arrow.right")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(R1999Palette.goldBright)
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Compact Deck Helpers

    private func compactStatusRow(_ label: String, ok: Bool, right: String) -> some View {
        HStack(spacing: 7) {
            Circle()
                .fill(ok ? R1999Palette.statusSuccess : R1999Palette.statusWarning)
                .frame(width: 6, height: 6)
            Text(label)
                .font(R1999Font.body(11.5))
                .foregroundStyle(R1999Palette.ivorySecondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(right)
                .font(R1999Font.mono(11, weight: .medium))
                .foregroundStyle(ok ? R1999Palette.ivoryPrimary : R1999Palette.statusWarning)
                .lineLimit(1)
        }
    }

    private func compactKeyValue(
        _ label: String,
        _ value: String,
        mono: Bool = false,
        color: Color = R1999Palette.ivoryPrimary
    ) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(R1999Font.body(11.5))
                .foregroundStyle(R1999Palette.ivorySecondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            Text(value)
                .font(mono ? R1999Font.mono(11, weight: .medium) : R1999Font.body(11.5, weight: .medium))
                .foregroundStyle(color)
                .lineLimit(1)
        }
    }

    private var designResolutionCompact: String {
        switch viewModel.config.designResolutionMode {
        case .native16x9:    return "原生 16:9 (1920×1080)"
        case .macbook16x10:  return "16:10 (1728×1080)"
        case .ipad4x3:       return "4:3 (1440×1080)"
        case .custom:
            let d = viewModel.config.effectiveDesignDimensions
            return "自定义 (\(Int(d.width))×\(Int(d.height)))"
        }
    }

    private var fpsCompact: String {
        switch viewModel.config.fpsCapMode {
        case .default: return "跟随默认"
        case .cap60:   return "限制 60 FPS"
        case .cap120:  return "实验性 120 FPS"
        }
    }
}
