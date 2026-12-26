import R1999Core
import SwiftUI

public struct DiagnosticsView: View {
    @ObservedObject public var viewModel: AppViewModel

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                NoirPageHeader(
                    eyebrow: "ARCHIVAL TELEMETRY · 04",
                    title: "诊断与日志",
                    subtitle: "实时查看 Mach-O 结构、UnityFramework 动态特征码偏移、部署校验项与启动壳运行日志。"
                ) {
                    HStack(spacing: 8) {
                        Button {
                            viewModel.copyDiagnosticsSummary()
                        } label: {
                            Label("复制诊断报告", systemImage: "doc.on.doc")
                        }
                        .buttonStyle(SmokedGlassButtonStyle())

                        Button {
                            viewModel.verifyInstallation()
                        } label: {
                            Label("重新扫描校验", systemImage: "stethoscope")
                        }
                        .buttonStyle(VermilionPrimaryButtonStyle())
                        .disabled(viewModel.isBusy)
                    }
                }

                machOScanCard

                if let check = viewModel.deployCheck {
                    deployChecklistCard(check)
                }

                shellLastRunLogCard
                liveConsoleCard
            }
            .padding(.horizontal, 26)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
    }

    // MARK: - 1. Mach-O & Dynamic Signature Scan Report

    private var machOScanCard: some View {
        SmokedGlassCard(
            eyebrow: "MACH-O & ARM64 SIGNATURE SCANNER",
            title: "Mach-O 与动态特征码报告",
            subtitle: "扫描所有可执行 __TEXT 段（含 __TEXT,il2cpp 与 __TEXT,__text），并通过前置 ADRP + LDR D0 指令精确推导设计分辨率偏移。",
            accentBorder: true
        ) {
            if let rep = viewModel.scanReport {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        StatusPill(
                            rep.isCompatible ? "特征码兼容 · 可安全适配" : "特征码状态：\(rep.thresholdState.rawValue)",
                            tone: rep.isCompatible ? .success : .danger,
                            icon: rep.isCompatible ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"
                        )
                        StatusPill(
                            rep.designVerified ? "DesignRes 验证通过 (1920×1080)" : "DesignRes 未验证",
                            tone: rep.designVerified ? .info : .warning
                        )
                        if let snap = viewModel.snapshot {
                            StatusPill(
                                snap.hasPlayTools ? "PlayTools 已就绪" : "PlayTools 未检测到",
                                tone: snap.hasPlayTools ? .success : .warning
                            )
                        }
                    }

                    OrnamentalDivider(showCenterDiamond: false)

                    TechnicalReadoutRow(label: "目标二进制", value: rep.binaryPath.path)
                    if let bundle = rep.scannedBundle {
                        TechnicalReadoutRow(
                            label: "所属应用包",
                            value: "\(bundle.displayName) \(bundle.versionSummary) [\(bundle.bundleId)]",
                            isMonospace: false
                        )
                    }
                    TechnicalReadoutRow(label: "UnityFramework UUID", value: rep.unityUUID ?? "-")
                    TechnicalReadoutRow(label: "文件体积", value: formatByteSize(rep.fileSizeBytes))
                    TechnicalReadoutRow(
                        label: "加密标记 (cryptid)",
                        value: "UnityFramework=\(rep.unityCryptID.map(String.init) ?? "-")   |   MainExec=\(rep.mainExecCryptID.map(String.init) ?? "-")"
                    )
                    if rep.mainExecPlatform != nil || rep.mainExecEntryOffset != nil {
                        let platStr = rep.mainExecPlatform.map { plat -> String in
                            switch plat {
                            case 6: return "6 (macCatalyst 启动壳)"
                            case 2: return "2 (iOS 原版)"
                            case 1: return "1 (macOS)"
                            default: return "\(plat)"
                            }
                        } ?? "-"
                        let isCustomShell = (rep.mainExecPlatform == 6) && ((rep.mainExecCryptID ?? 0) == 0)
                        let entryStr = rep.mainExecEntryOffset.map { off -> String in
                            if isCustomShell {
                                return String(format: "0x%llx (%@)", off, off >= 0x1200 ? "护栏正常" : "护栏异常，需重编译")
                            } else {
                                return String(format: "0x%llx (原版入口，部署时替换为启动壳)", off)
                            }
                        } ?? "-"
                        TechnicalReadoutRow(label: "主程序 Platform / Entry", value: "platform=\(platStr) · entryoff=\(entryStr)")
                    }
                    TechnicalReadoutRow(
                        label: "WHRateThreshold 偏移",
                        value: "\(rep.thresholdOffsetHex ?? "-")  [state=\(rep.thresholdState.rawValue), section=\(rep.matchedSection ?? "-"), reg=\(rep.matchedRegister.map { "w\($0)" } ?? "-"), hits=\(rep.matchCount)]",
                        accentColor: rep.isCompatible ? R1999Palette.statusSuccess : R1999Palette.statusDanger
                    )
                    TechnicalReadoutRow(
                        label: "DesignWidth / Height",
                        value: "\(rep.designOffsetHex ?? "-")  [\(rep.designWidth.map { String(format: "%.1f", $0) } ?? "-") × \(rep.designHeight.map { String(format: "%.1f", $0) } ?? "-")]",
                        accentColor: rep.designVerified ? R1999Palette.statusInfo : R1999Palette.statusWarning
                    )
                    TechnicalReadoutRow(
                        label: "PlayTools 路径",
                        value: viewModel.snapshot?.playToolsDirectoryURL?.path ?? "未找到（安装 PlayCover 后自动提供）"
                    )
                }
            } else {
                Text("暂无扫描记录。请点击右上角「重新扫描校验」。")
                    .font(R1999Font.body(12.5))
                    .foregroundStyle(R1999Palette.ivorySecondary)
            }
        }
    }

    // MARK: - 2. PlayCover Deployment Health Checklist

    private func deployChecklistCard(_ check: DeployCheckResult) -> some View {
        SmokedGlassCard(
            eyebrow: "DEPLOYMENT VERIFICATION",
            title: "PlayCover 部署完整性检查",
            subtitle: "检查主程序平台、0x1200 护栏偏移、UnityFramework 特征码、AKInterface 与代码签名。"
        ) {
            VStack(spacing: 8) {
                ForEach(check.checks) { item in
                    HStack(spacing: 10) {
                        Image(systemName: iconName(for: item.status))
                            .foregroundStyle(color(for: item.status))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title)
                                .font(R1999Font.body(12.5, weight: .semibold))
                                .foregroundStyle(R1999Palette.ivoryPrimary)
                            Text(item.detail)
                                .font(R1999Font.mono(11))
                                .foregroundStyle(R1999Palette.ivorySecondary)
                                .textSelection(.enabled)
                        }
                        Spacer()
                        StatusPill(
                            item.status == .passed ? "通过" : (item.status == .warning ? "提醒" : "失败"),
                            tone: item.status == .passed ? .success : (item.status == .warning ? .warning : .danger)
                        )
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(R1999Palette.glassInset)
                    )
                }
            }
        }
    }

    private func iconName(for status: DeployCheckItem.Status) -> String {
        switch status {
        case .passed:  return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .failed:  return "xmark.octagon.fill"
        }
    }

    private func color(for status: DeployCheckItem.Status) -> Color {
        switch status {
        case .passed:  return R1999Palette.statusSuccess
        case .warning: return R1999Palette.statusWarning
        case .failed:  return R1999Palette.statusDanger
        }
    }

    // MARK: - 3. shell-last-run.log Viewer

    private var shellLastRunLogCard: some View {
        SmokedGlassCard(
            eyebrow: "SHELL RUNTIME LOG",
            title: "最近一次游戏启动日志 (shell-last-run.log)",
            subtitle: "由自定义启动壳在游戏启动瞬间写入，可用于排查去黑边命中、分辨率覆写与网络修复状态。"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                ArchivalConsoleView(
                    text: viewModel.lastShellLog,
                    placeholder: "尚未发现 shell-last-run.log（通过 PlayCover 启动一次已部署的游戏后即会生成）。",
                    minHeight: 130,
                    maxHeight: 220
                )

                HStack(spacing: 8) {
                    Button {
                        Task { await viewModel.refreshAll() }
                    } label: {
                        Label("刷新日志", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(SmokedGlassButtonStyle())

                    Button {
                        viewModel.copyToPasteboard(viewModel.lastShellLog)
                        viewModel.showBanner(.info, title: "已复制启动壳日志")
                    } label: {
                        Label("复制日志", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(SmokedGlassButtonStyle())
                    .disabled(viewModel.lastShellLog.isEmpty)

                    Button {
                        viewModel.revealFile(viewModel.latestShellLogURL ?? viewModel.paths.shellLastRunLogURL)
                    } label: {
                        Label("在 Finder 中定位", systemImage: "folder")
                    }
                    .buttonStyle(SmokedGlassButtonStyle())

                    Spacer()
                }
            }
        }
    }

    // MARK: - 4. Live Assistant Command Console

    private var liveConsoleCard: some View {
        SmokedGlassCard(
            eyebrow: "ASSISTANT COMMAND STREAM",
            title: "助手操作日志控制台"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                ArchivalConsoleView(
                    text: viewModel.formattedLogsText,
                    placeholder: "暂无操作日志。执行扫描、打包 IPA 或部署操作时将实时记录在此。",
                    minHeight: 130,
                    maxHeight: 220
                )

                HStack(spacing: 8) {
                    Button {
                        viewModel.copyToPasteboard(viewModel.formattedLogsText)
                        viewModel.showBanner(.info, title: "已复制操作日志")
                    } label: {
                        Label("复制全部", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(SmokedGlassButtonStyle())
                    .disabled(viewModel.logs.isEmpty)

                    Button {
                        viewModel.clearLogs()
                    } label: {
                        Label("清空控制台", systemImage: "trash")
                    }
                    .buttonStyle(SmokedGlassButtonStyle())
                    .disabled(viewModel.logs.isEmpty)

                    Spacer()
                }
            }
        }
    }
}
