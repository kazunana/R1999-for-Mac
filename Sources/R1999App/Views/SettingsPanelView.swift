import R1999Core
import SwiftUI

public struct SettingsPanelView: View {
    @ObservedObject public var viewModel: AppViewModel

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                NoirPageHeader(
                    eyebrow: "OPTICS & CONTROLS · 03",
                    title: "画面、输入与网络",
                    subtitle: "配置启动壳运行时画面/网络策略（config.plist）以及 PlayCover 键鼠操控与窗口模式。"
                )

                displayAndLetterboxCard
                playCoverControlsCard
                networkCompatCard
            }
            .padding(.horizontal, 26)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
    }

    // MARK: - 1. 画面与黑边适配

    private var displayAndLetterboxCard: some View {
        SmokedGlassCard(
            eyebrow: "DISPLAY & ASPECT RATIO",
            title: "画面与黑边适配",
            subtitle: "自动保存至 ~/Library/Application Support/R1999Mac/config.plist，重启游戏即生效，无需重新编译。"
        ) {
            VStack(alignment: .leading, spacing: 14) {
                Toggle(isOn: Binding(
                    get: { viewModel.config.removeLetterbox },
                    set: {
                        viewModel.config.removeLetterbox = $0
                        viewModel.persistConfigChange()
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("开启去黑边全屏补丁（推荐开启）")
                            .font(R1999Font.body(13, weight: .semibold))
                            .foregroundStyle(R1999Palette.ivoryPrimary)
                        Text("启动时动态扫描并将 WHRateThreshold 提升至 0.7537，消除宽屏/全屏窗口两侧黑边遮罩。")
                            .font(R1999Font.body(11.5))
                            .foregroundStyle(R1999Palette.ivorySecondary)
                    }
                }
                .toggleStyle(.switch)

                OrnamentalDivider(showCenterDiamond: false)

                // Design Resolution Selector
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("UI 设计分辨率策略")
                            .font(R1999Font.body(13, weight: .semibold))
                            .foregroundStyle(R1999Palette.ivoryPrimary)
                        Spacer()
                        let dims = viewModel.config.effectiveDesignDimensions
                        StatusPill("\(Int(dims.width)) × \(Int(dims.height))", tone: .gold)
                    }

                    NoirSegmentedPicker(
                        options: DesignResolutionMode.allCases,
                        selection: Binding(
                            get: { viewModel.config.designResolutionMode },
                            set: {
                                viewModel.config.designResolutionMode = $0
                                viewModel.persistConfigChange()
                            }
                        )
                    ) { mode in
                        switch mode {
                        case .native16x9:   return "原生 16:9（推荐）"
                        case .macbook16x10: return "MacBook 16:10"
                        case .ipad4x3:      return "iPad 4:3"
                        case .custom:       return "自定义尺寸"
                        }
                    }

                    if viewModel.config.designResolutionMode == .custom {
                        HStack(spacing: 12) {
                            HStack(spacing: 6) {
                                Text("宽度")
                                    .font(R1999Font.body(12))
                                    .foregroundStyle(R1999Palette.ivorySecondary)
                                TextField("1920", value: $viewModel.config.customDesignWidth, format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 90)
                            }

                            HStack(spacing: 6) {
                                Text("高度")
                                    .font(R1999Font.body(12))
                                    .foregroundStyle(R1999Palette.ivorySecondary)
                                TextField("1080", value: $viewModel.config.customDesignHeight, format: .number)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 90)
                            }

                            Button("应用自定义尺寸") {
                                viewModel.persistConfigChange()
                            }
                            .buttonStyle(ChampagneGoldButtonStyle())
                        }
                        .padding(.top, 4)
                    }

                    Text("说明：默认保留原生 16:9（1920×1080）可获得最稳妥的零 UI 裁切表现；MacBook 16:10（1728×1080）或 iPad 4:3（1440×1080）在启动时动态覆写 DesignWidth/DesignHeight。")
                        .font(R1999Font.body(11.5))
                        .foregroundStyle(R1999Palette.ivorySecondary)
                }

                OrnamentalDivider(showCenterDiamond: false)

                // FPS Cap Picker
                VStack(alignment: .leading, spacing: 9) {
                    Text("帧率上限控制（CADisplayLink）")
                        .font(R1999Font.body(13, weight: .semibold))
                        .foregroundStyle(R1999Palette.ivoryPrimary)

                    NoirSegmentedPicker(
                        options: FPSCapMode.allCases,
                        selection: Binding(
                            get: { viewModel.config.fpsCapMode },
                            set: {
                                viewModel.config.fpsCapMode = $0
                                viewModel.persistConfigChange()
                            }
                        )
                    ) { $0.displayName }

                    if viewModel.config.fpsCapMode == .cap120 {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(R1999Palette.statusWarning)
                                .padding(.top, 1)
                            Text("实验性 120Hz 会放宽系统 CADisplayLink 上限，3D/战斗场景可能更顺滑，但 Live2D 立绘与部分 UI 动画本身按 30/60Hz 制作；如需实测实际帧率，可在 PlayCover 游戏设置中开启 Metal HUD 查看实时 FPS。")
                                .font(R1999Font.body(11.5))
                                .foregroundStyle(R1999Palette.statusWarning)
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(R1999Palette.statusWarning.opacity(0.12))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(R1999Palette.statusWarning.opacity(0.35), lineWidth: 0.9)
                        )
                    } else {
                        Text("默认不劫持系统 CADisplayLink，由游戏内设置决定帧率，稳定性最高。实验性 120Hz 会放宽系统 CADisplayLink 上限，3D/战斗场景可能更顺滑，但 Live2D 立绘与部分 UI 动画本身按 30/60Hz 制作；如需实测实际帧率，可在 PlayCover 游戏设置中开启 Metal HUD 查看实时 FPS。")
                            .font(R1999Font.body(11.5))
                            .foregroundStyle(R1999Palette.ivorySecondary)
                    }
                }
            }
        }
    }

    // MARK: - 2. 输入与操控（PlayCover）

    private var playCoverControlsCard: some View {
        SmokedGlassCard(
            eyebrow: "PLAYCOVER INPUT & WINDOW",
            title: "输入与操控（PlayCover）",
            subtitle: "直接同步至 PlayCover App Settings/\(viewModel.activeBundleId).plist（无损保留其他全部高级字段）。"
        ) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 9) {
                    Text("键鼠操控模式")
                        .font(R1999Font.body(13, weight: .semibold))
                        .foregroundStyle(R1999Palette.ivoryPrimary)

                    NoirSegmentedPicker(
                        options: PlayCoverControlMode.allCases,
                        selection: Binding(
                            get: { viewModel.playCoverSettings.controlMode },
                            set: { viewModel.applyControlMode($0) }
                        )
                    ) { $0.displayName }

                    Text(viewModel.playCoverSettings.controlMode == .native
                         ? "原生键鼠模式（keymapping=false, noKMOnInput=true）：彻底解决登录账号/密码框无法输入文字的问题，适合回合制卡牌点击操作。"
                         : "键位映射模式（keymapping=true）：启用 PlayCover 虚拟触控按键映射；若登录框无法打字，请切回原生键鼠模式。")
                        .font(R1999Font.body(11.5))
                        .foregroundStyle(R1999Palette.ivorySecondary)
                }

                HStack(spacing: 24) {
                    Toggle("启用鼠标滚轮缩放支持", isOn: Binding(
                        get: { viewModel.playCoverSettings.enableScrollWheel },
                        set: {
                            viewModel.playCoverSettings.enableScrollWheel = $0
                            viewModel.playCoverSettingsDirty = true
                        }
                    ))
                    .font(R1999Font.body(12.5))
                    .foregroundStyle(R1999Palette.ivoryPrimary)

                    Toggle("隐藏游戏窗口标题栏（沉浸模式）", isOn: Binding(
                        get: { viewModel.playCoverSettings.hideTitleBar },
                        set: {
                            viewModel.playCoverSettings.hideTitleBar = $0
                            viewModel.playCoverSettingsDirty = true
                        }
                    ))
                    .font(R1999Font.body(12.5))
                    .foregroundStyle(R1999Palette.ivoryPrimary)
                }

                OrnamentalDivider(showCenterDiamond: false)

                HStack {
                    if viewModel.playCoverSettingsDirty {
                        StatusPill("有未写入的 PlayCover 修改", tone: .warning)
                    } else {
                        StatusPill("已与 PlayCover 设置同步", tone: .success)
                    }

                    Spacer()

                    Button {
                        viewModel.savePlayCoverSettings()
                    } label: {
                        Label("写入 PlayCover 设置", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(ChampagneGoldButtonStyle())
                    .disabled(viewModel.isBusy)
                }
            }
        }
    }

    // MARK: - 3. 网络兼容修复

    private var networkCompatCard: some View {
        SmokedGlassCard(
            eyebrow: "NETWORK RESILIENCE",
            title: "网络与热更新兼容修复",
            subtitle: "针对 macCatalyst 环境下《重返未来：1999》已知网络问题的运行时修复项。"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                Toggle(isOn: Binding(
                    get: { viewModel.config.fixBackgroundDownload },
                    set: {
                        viewModel.config.fixBackgroundDownload = $0
                        viewModel.persistConfigChange()
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("修复后台下载卡死（默认开启）")
                            .font(R1999Font.body(13, weight: .semibold))
                            .foregroundStyle(R1999Palette.ivoryPrimary)
                        Text("将 NSURLSession backgroundSessionConfiguration 转为 defaultSession，解决热更新进度卡死在 629KB 的问题。")
                            .font(R1999Font.body(11.5))
                            .foregroundStyle(R1999Palette.ivorySecondary)
                    }
                }
                .toggleStyle(.switch)

                OrnamentalDivider(showCenterDiamond: false)

                Toggle(isOn: Binding(
                    get: { viewModel.config.forceIPv4 },
                    set: {
                        viewModel.config.forceIPv4 = $0
                        viewModel.persistConfigChange()
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("强制 IPv4 兜底（默认关闭）")
                            .font(R1999Font.body(13, weight: .semibold))
                            .foregroundStyle(R1999Palette.ivoryPrimary)
                        Text("仅在当前网络缺少 IPv6 出口导致日志报错「Network is unreachable」或登录超时时开启。")
                            .font(R1999Font.body(11.5))
                            .foregroundStyle(R1999Palette.ivorySecondary)
                    }
                }
                .toggleStyle(.switch)
            }
        }
    }
}
