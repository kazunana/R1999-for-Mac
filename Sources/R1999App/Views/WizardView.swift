import R1999Core
import SwiftUI

public struct WizardView: View {
    @ObservedObject public var viewModel: AppViewModel

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                NoirPageHeader(
                    eyebrow: "CHRONOMETER GUIDE · 02",
                    title: "四步安装向导",
                    subtitle: "零命令行门槛：自动识别 App Store 原版游戏、编译免黑边启动壳、引导导入 PlayCover 并完成原子部署。"
                ) {
                    Button {
                        Task { await viewModel.refreshAll() }
                    } label: {
                        Label("重新检测进度", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(SmokedGlassButtonStyle())
                    .disabled(viewModel.isBusy)
                }

                // 4-step Roman-numeral Chronometer Stepper
                chronometerStepper

                // Active Step Card
                stepDetailCard

                // Live progress console
                if !viewModel.logs.isEmpty || viewModel.isBusy {
                    SmokedGlassCard(
                        eyebrow: "OPERATION TRANSCRIPT",
                        title: "实时执行日志"
                    ) {
                        ArchivalConsoleView(
                            text: viewModel.formattedLogsText,
                            placeholder: "执行向导操作时，此处将实时输出编译与部署进度...",
                            minHeight: 130,
                            maxHeight: 220
                        )
                    }
                }
            }
            .padding(.horizontal, 26)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
    }

    // MARK: - Horizontal Roman-Numeral Chronometer Stepper

    private var chronometerStepper: some View {
        SmokedGlassCard(padding: 12, accentBorder: true) {
            HStack(spacing: 0) {
                ForEach(WizardStep.allCases) { step in
                    let isSelected = (viewModel.selectedWizardStep == step)
                    let state = viewModel.wizardState(for: step)

                    Button {
                        viewModel.selectedWizardStep = step
                    } label: {
                        HStack(spacing: 10) {
                            ChronometerBadge(
                                roman: step.roman,
                                state: isSelected && state != .completed ? .active : state,
                                size: 34
                            )

                            VStack(alignment: .leading, spacing: 1) {
                                Text("STEP \(step.roman)")
                                    .font(R1999Font.eyebrow(8.5))
                                    .tracking(1.6)
                                    .foregroundStyle(isSelected ? R1999Palette.goldBright : R1999Palette.ivoryMuted)

                                Text(step.shortTitle)
                                    .font(R1999Font.body(13, weight: isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? R1999Palette.ivoryPrimary : R1999Palette.ivorySecondary)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(isSelected ? R1999Palette.vermilion.opacity(0.18) : Color.clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(isSelected ? R1999Palette.champagneGold.opacity(0.55) : Color.clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)

                    if step != WizardStep.allCases.last {
                        Rectangle()
                            .fill(R1999Palette.brassHairline)
                            .frame(width: 16, height: 1)
                            .padding(.horizontal, 4)
                    }
                }
            }
        }
    }

    // MARK: - Step Detail Switcher

    @ViewBuilder
    private var stepDetailCard: some View {
        switch viewModel.selectedWizardStep {
        case .environment:
            step1EnvironmentCard
        case .prepareIPA:
            step2PrepareIPACard
        case .importPlayCover:
            step3ImportPlayCoverCard
        case .deployAndLaunch:
            step4DeployAndLaunchCard
        }
    }

    // MARK: - Step I: Environment Check

    private var step1EnvironmentCard: some View {
        SmokedGlassCard(
            eyebrow: "STEP I · PREREQUISITE INSPECTION",
            title: "步骤 I：本机环境体检",
            subtitle: "自动检查 Apple Silicon 芯片、Xcode 编译工具链、PlayCover 宿主以及 Mac App Store 原版游戏。"
        ) {
            VStack(spacing: 10) {
                envCheckRow(
                    title: "Apple Silicon 芯片（M1 / M2 / M3 / M4）",
                    ok: viewModel.snapshot?.isAppleSilicon == true,
                    detail: viewModel.snapshot.map { "当前架构：\($0.architecture) · macOS \($0.macOSVersionString)" } ?? "检测中..."
                ) {
                    EmptyView()
                }

                envCheckRow(
                    title: "Xcode Command Line Tools（clang / codesign）",
                    ok: viewModel.snapshot?.hasXcodeCLT == true,
                    detail: viewModel.snapshot?.xcodeCLTPath ?? "用于在本机编译免费开源的启动壳，无需安装完整 Xcode"
                ) {
                    if viewModel.snapshot?.hasXcodeCLT != true {
                        Button("一键安装 CLT") {
                            viewModel.triggerXcodeCLTInstall()
                        }
                        .buttonStyle(VermilionPrimaryButtonStyle())
                    }
                }

                envCheckRow(
                    title: "PlayCover（iPad 应用运行容器）",
                    ok: viewModel.snapshot?.hasPlayCover == true,
                    detail: (viewModel.snapshot?.playCoverAppURL?.path ?? "未在「应用程序」中找到 PlayCover.app")
                        + "\n提示：首次打开 PlayCover 若提示“无法验证开发者”或被系统拦截，请前往「系统设置 → 隐私与安全性」底部点击「仍要打开」放行。"
                ) {
                    if viewModel.snapshot?.hasPlayCover == true {
                        Button("打开 PlayCover") {
                            viewModel.openPlayCover()
                        }
                        .buttonStyle(SmokedGlassButtonStyle())
                    } else {
                        Button("下载 PlayCover") {
                            viewModel.openPlayCoverDownloadPage()
                        }
                        .buttonStyle(VermilionPrimaryButtonStyle())
                    }
                }

                envCheckRow(
                    title: "Mac App Store 原版《重返未来：1999》",
                    ok: viewModel.snapshot?.appStoreGame != nil,
                    detail: appStoreGameDetailText
                ) {
                    if let game = viewModel.snapshot?.appStoreGame {
                        Button("在 Finder 显示") {
                            viewModel.revealFile(game.outerAppPath)
                        }
                        .buttonStyle(SmokedGlassButtonStyle())
                    }
                }
            }

            OrnamentalDivider()

            HStack {
                if viewModel.isEnvironmentReady {
                    StatusPill("全部前置条件已满足", tone: .success, icon: "checkmark.seal.fill")
                } else {
                    StatusPill("请先补齐上方标注的缺项", tone: .warning)
                }

                Spacer()

                Button("下一步：准备本机导入包 →") {
                    viewModel.selectedWizardStep = .prepareIPA
                }
                .buttonStyle(ChampagneGoldButtonStyle())
                .disabled(!viewModel.isEnvironmentReady)
            }
        }
    }

    private var appStoreGameDetailText: String {
        guard let game = viewModel.snapshot?.appStoreGame else {
            return "请打开 Mac App Store 搜索「重返未来：1999」并下载 iPad 版（自动识别 /Applications/1999.app）"
        }
        let compat: String
        if let rep = viewModel.scanReport, rep.isCompatible {
            compat = " · 动态特征码验证通过 (\(rep.thresholdOffsetHex ?? "-"))"
        } else {
            compat = ""
        }
        return "\(game.outerAppPath.path) · \(game.versionSummary)\(compat)"
    }

    private func envCheckRow<Action: View>(
        title: String,
        ok: Bool,
        detail: String,
        @ViewBuilder action: () -> Action
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 16))
                .foregroundStyle(ok ? R1999Palette.statusSuccess : R1999Palette.statusWarning)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(R1999Font.body(13, weight: .semibold))
                    .foregroundStyle(R1999Palette.ivoryPrimary)
                Text(detail)
                    .font(R1999Font.body(11.5))
                    .foregroundStyle(R1999Palette.ivorySecondary)
                    .textSelection(.enabled)
            }

            Spacer(minLength: 8)

            action()
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(R1999Palette.glassInset)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(
                    ok ? R1999Palette.statusSuccess.opacity(0.32) : R1999Palette.statusWarning.opacity(0.42),
                    lineWidth: 0.9
                )
        )
    }

    // MARK: - Step II: Prepare Local Import IPA

    private var step2PrepareIPACard: some View {
        SmokedGlassCard(
            eyebrow: "STEP II · BUILD LOCAL IPA",
            title: "步骤 II：生成本机 PlayCover 导入包",
            subtitle: "从你的 App Store 游戏原件以只读方式复制副本，动态校验特征码、注入自定义启动壳并打包为本机 .ipa。"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(R1999Palette.statusInfo)
                    Text("安全承诺：整个过程完全在你的 Mac 本机完成，绝不会修改或破坏 /Applications 中的 App Store 原版应用。")
                        .font(R1999Font.body(12.5))
                        .foregroundStyle(R1999Palette.ivoryPrimary)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(R1999Palette.statusInfo.opacity(0.12))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(R1999Palette.statusInfo.opacity(0.35), lineWidth: 0.9)
                )

                if let source = viewModel.snapshot?.appStoreGame {
                    TechnicalReadoutRow(label: "检测到源应用", value: "\(source.displayName) \(source.versionSummary)", isMonospace: false)
                    TechnicalReadoutRow(label: "源应用路径", value: source.outerAppPath.path)
                }

                if let ipa = viewModel.lastPreparedIPAURL, FileManager.default.fileExists(atPath: ipa.path) {
                    let size = Uninstaller.sizeOfItem(at: ipa)
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("已检测到本机导入包")
                                .font(R1999Font.body(12, weight: .semibold))
                                .foregroundStyle(R1999Palette.statusSuccess)
                            Text("\(ipa.lastPathComponent)（\(formatByteSize(size))）")
                                .font(R1999Font.mono(11.5))
                                .foregroundStyle(R1999Palette.ivorySecondary)
                        }
                        Spacer()
                        Button("在 Finder 中显示") {
                            viewModel.revealPreparedIPA()
                        }
                        .buttonStyle(SmokedGlassButtonStyle())
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(R1999Palette.statusSuccess.opacity(0.12))
                    )
                }
            }

            OrnamentalDivider()

            HStack {
                Button {
                    viewModel.prepareLocalIPA()
                } label: {
                    Label(viewModel.hasPreparedIPA ? "重新生成本机 IPA" : "一键编译并生成本机 IPA", systemImage: "shippingbox.fill")
                }
                .buttonStyle(VermilionPrimaryButtonStyle())
                .disabled(viewModel.isBusy || viewModel.snapshot?.appStoreGame == nil)

                Spacer()

                Button("下一步：导入 PlayCover →") {
                    viewModel.selectedWizardStep = .importPlayCover
                }
                .buttonStyle(SmokedGlassButtonStyle())
            }
        }
    }

    // MARK: - Step III: Import into PlayCover

    private var step3ImportPlayCoverCard: some View {
        SmokedGlassCard(
            eyebrow: "STEP III · IMPORT INTO PLAYCOVER",
            title: "步骤 III：将本机 IPA 导入 PlayCover",
            subtitle: "只需 10 秒：将刚刚生成的 .ipa 拖入 PlayCover 窗口，PlayCover 会自动完成容器注册与签名准备。"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                numberedInstruction(1, title: "打开 PlayCover", detail: "点击下方「打开 PlayCover」按钮启动 PlayCover 应用窗口。首次打开 PlayCover 若提示“无法验证开发者”或被系统拦截，请前往「系统设置 → 隐私与安全性」底部点击「仍要打开」放行。")
                numberedInstruction(2, title: "拖入 .ipa 文件", detail: "将 Finder 中已高亮的本机 .ipa 拖入 PlayCover 窗口（或点击 PlayCover 顶部的 + 按钮选择该文件）。")
                numberedInstruction(3, title: "等待导入完成并检测", detail: "PlayCover 应用列表中出现《重返未来：1999》后，点击「重新检测导入状态」或开启自动监听。")

                HStack(spacing: 10) {
                    Image(systemName: "hand.raised.shield.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(R1999Palette.statusWarning)
                    Text("macOS 门禁提醒：首次打开 PlayCover 若提示“无法验证开发者”或被系统拦截，请前往「系统设置 → 隐私与安全性」底部点击「仍要打开」放行。")
                        .font(R1999Font.body(11.5))
                        .foregroundStyle(R1999Palette.ivoryPrimary)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(R1999Palette.statusWarning.opacity(0.11))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(R1999Palette.statusWarning.opacity(0.35), lineWidth: 0.9)
                )

                HStack(spacing: 12) {
                    Toggle("自动监听 PlayCover 导入状态（每 3 秒检测）", isOn: Binding(
                        get: { viewModel.autoPollImport },
                        set: { viewModel.setAutoPollImport($0) }
                    ))
                    .toggleStyle(.switch)
                    .font(R1999Font.body(12.5))
                    .foregroundStyle(R1999Palette.ivoryPrimary)

                    Spacer()

                    if viewModel.isPlayCoverImported {
                        StatusPill("已检测到 PlayCover 游戏", tone: .success, icon: "checkmark.circle.fill")
                    } else if viewModel.autoPollImport {
                        StatusPill("正在监听导入...", tone: .info, icon: "antenna.radiowaves.left.and.right")
                    } else {
                        StatusPill("尚未检测到导入", tone: .warning)
                    }
                }
                .padding(.top, 4)
            }

            OrnamentalDivider()

            HStack(spacing: 10) {
                Button {
                    viewModel.openPlayCover()
                } label: {
                    Label("打开 PlayCover", systemImage: "macwindow")
                }
                .buttonStyle(VermilionPrimaryButtonStyle())

                Button {
                    viewModel.revealPreparedIPA()
                } label: {
                    Label("显示 .ipa 文件", systemImage: "folder")
                }
                .buttonStyle(SmokedGlassButtonStyle())

                Button {
                    Task { await viewModel.refreshAll() }
                } label: {
                    Label("重新检测导入状态", systemImage: "arrow.clockwise")
                }
                .buttonStyle(SmokedGlassButtonStyle())
                .disabled(viewModel.isBusy)

                Spacer()

                Button("下一步：一键部署 →") {
                    viewModel.selectedWizardStep = .deployAndLaunch
                }
                .buttonStyle(ChampagneGoldButtonStyle())
                .disabled(!viewModel.isPlayCoverImported)
            }
        }
    }

    private func numberedInstruction(_ index: Int, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(index)")
                .font(R1999Font.chronometer(13, weight: .bold))
                .foregroundStyle(R1999Palette.obsidianVoid)
                .frame(width: 26, height: 26)
                .background(Circle().fill(R1999Palette.champagneGoldGradient))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(R1999Font.body(13, weight: .semibold))
                    .foregroundStyle(R1999Palette.ivoryPrimary)
                Text(detail)
                    .font(R1999Font.body(12))
                    .foregroundStyle(R1999Palette.ivorySecondary)
            }
        }
    }

    // MARK: - Step IV: Atomic Deploy & Launch

    private var step4DeployAndLaunchCard: some View {
        SmokedGlassCard(
            eyebrow: "STEP IV · ATOMIC DEPLOY & LAUNCH",
            title: "步骤 IV：一键原子部署并启动游戏",
            subtitle: "使用 APFS 零额外占用克隆暂存 + 严格签名校验 + Darwin 原子替换，并可选自动配置原生键鼠与 Finder 入口。"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if let pcGame = viewModel.snapshot?.playCoverGame {
                    TechnicalReadoutRow(label: "PlayCover 目标包", value: "\(pcGame.displayName) \(pcGame.versionSummary)", isMonospace: false)
                    TechnicalReadoutRow(label: "容器路径", value: pcGame.bundlePath.path)
                } else {
                    Text("尚未在 PlayCover 中检测到《重返未来：1999》，请先完成步骤 III。")
                        .font(R1999Font.body(12.5))
                        .foregroundStyle(R1999Palette.statusWarning)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Toggle("自动配置 PlayCover 原生键鼠模式（推荐：解决登录框无法输入、开启滚轮）", isOn: $viewModel.autoConfigureNativeOnDeploy)
                        .font(R1999Font.body(12.5))
                    Toggle("自动创建 /Applications Finder 快捷入口（可在聚焦搜索 / 启动台直接打开）", isOn: $viewModel.installShortcutOnDeploy)
                        .font(R1999Font.body(12.5))
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(R1999Palette.glassInset)
                )

                if let check = viewModel.deployCheck {
                    HStack(spacing: 8) {
                        StatusPill(
                            check.isHealthy ? "部署校验全部通过" : "存在待修复检查项",
                            tone: check.isHealthy ? .success : .warning,
                            icon: check.isHealthy ? "checkmark.shield.fill" : "exclamationmark.triangle"
                        )
                        Text("共检查 \(check.checks.count) 项")
                            .font(R1999Font.body(11.5))
                            .foregroundStyle(R1999Palette.ivorySecondary)
                    }
                }
            }

            OrnamentalDivider()

            HStack(spacing: 12) {
                Button {
                    viewModel.deployToPlayCover(
                        configureNativeControls: viewModel.autoConfigureNativeOnDeploy,
                        ensureShortcut: viewModel.installShortcutOnDeploy
                    )
                } label: {
                    Label("一键部署免黑边启动壳", systemImage: "wand.and.stars")
                }
                .buttonStyle(ChampagneGoldButtonStyle())
                .disabled(viewModel.isBusy || !viewModel.isPlayCoverImported)

                Button {
                    viewModel.launchGame()
                } label: {
                    Label("立即启动游戏", systemImage: "play.fill")
                }
                .buttonStyle(VermilionPrimaryButtonStyle())
                .disabled(viewModel.isBusy || !viewModel.isPlayCoverImported)

                Spacer()
            }
        }
    }
}
