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
            subtitle: "配置自动同步至宿主与游戏沙盒容器；修改去黑边或设计分辨率后需点击下方按钮写入游戏本体。"
        ) {
            VStack(alignment: .leading, spacing: 14) {
                Toggle(isOn: Binding(
                    get: { viewModel.config.removeLetterbox },
                    set: {
                        viewModel.config.removeLetterbox = $0
                        viewModel.persistConfigChange(requiresDiskRepatch: true)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("开启去黑边全屏补丁（推荐开启）")
                            .font(R1999Font.body(13, weight: .semibold))
                            .foregroundStyle(R1999Palette.ivoryPrimary)
                        Text("部署时直接对 UnityFramework 磁盘预补丁（WHRateThreshold → 0.7537），彻底绕过 Apple Silicon W^X 写保护并消除黑边。")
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
                                viewModel.persistConfigChange(requiresDiskRepatch: true)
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

                            Button("保存自定义尺寸") {
                                viewModel.persistConfigChange(requiresDiskRepatch: true)
                            }
                            .buttonStyle(SmokedGlassButtonStyle())
                        }
                        .padding(.top, 4)
                    }

                    Text("说明：PlayCover + Unity 画面以原生 16:9 渲染（自由窗口模式与 16:9 外接屏完全零黑边；MacBook 16:10 屏幕全屏时上下会留约 5% 自然细边，不会强行拉伸画面）。默认推荐使用「原生 16:9（1920×1080）」；切换 16:10 / 4:3 仅调整 Unity 内部 UI 缩放基准，不限制 Retina 实际渲染精度。点击下方「保存并应用到游戏（重签部署）」会同时写入包内 r1999-config.plist 与 UnityFramework 磁盘预补丁（约 2 秒），绕过 macOS 27 沙盒 TCC 与 W^X 限制。")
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
                                viewModel.persistConfigChange(requiresDiskRepatch: true)
                            }
                        )
                    ) { $0.displayName }

                    if viewModel.config.fpsCapMode == .cap120 {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "bolt.circle.fill")
                                .foregroundStyle(R1999Palette.goldBright)
                                .padding(.top, 1)
                            Text("已实测可突破 60 帧锁（主动拉高 CAFrameRateRange 与 CADisplayLink 至 120Hz，Apple Silicon 实测可达 115+ FPS）；Live2D 立绘与部分 UI 动画本身按 30/60fps 制作，可开启下方「Metal 性能浮窗」实测实时帧率与超 4K 渲染像素。")
                                .font(R1999Font.body(11.5))
                                .foregroundStyle(R1999Palette.goldBright)
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(R1999Palette.champagneGold.opacity(0.11))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(R1999Palette.champagneGold.opacity(0.38), lineWidth: 0.9)
                        )
                    } else {
                        Text("默认不劫持系统 CADisplayLink，由游戏内设置决定帧率。切换到 120 FPS 可主动拉高 CAFrameRateRange 至 120Hz（Apple Silicon 实测 115+ FPS），并可开启下方「Metal 性能浮窗」实测实时帧率与超 4K 渲染像素。")
                            .font(R1999Font.body(11.5))
                            .foregroundStyle(R1999Palette.ivorySecondary)
                    }
                }

                OrnamentalDivider(showCenterDiamond: false)

                // Shell-injected Metal HUD toggle (bypasses macOS 27 PlayCover TCC EPERM!)
                Toggle(isOn: Binding(
                    get: { viewModel.config.enableMetalHUD },
                    set: {
                        viewModel.config.enableMetalHUD = $0
                        viewModel.persistConfigChange(requiresDiskRepatch: true)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("开启 Metal 性能浮窗（Metal HUD）")
                            .font(R1999Font.body(13, weight: .semibold))
                            .foregroundStyle(R1999Palette.ivoryPrimary)
                        Text("由启动壳在游戏进程内直接注入 MTL_HUD_ENABLED=1（不受 macOS 27 PlayCover TCC 权限拦截），在游戏右上角实时显示真实 FPS 与 Metal 渲染像素分辨率。")
                            .font(R1999Font.body(11.5))
                            .foregroundStyle(R1999Palette.ivorySecondary)
                    }
                }
                .toggleStyle(.switch)

                // Disk-patch & bundled config apply bar
                HStack(spacing: 10) {
                    if !viewModel.isPlayCoverImported {
                        StatusPill("请先在向导中导入 PlayCover", tone: .neutral)
                    } else if viewModel.needsDiskPatchApply {
                        StatusPill("配置 / 补丁待写入游戏包", tone: .warning, icon: "exclamationmark.triangle.fill")
                    } else {
                        StatusPill("游戏包配置与磁盘预补丁已同步", tone: .success, icon: "checkmark.seal.fill")
                    }

                    Spacer()

                    if viewModel.needsDiskPatchApply {
                        Button {
                            viewModel.saveAndApplyDisplayPatch()
                        } label: {
                            Label("保存并应用到游戏（重签部署）", systemImage: "wand.and.stars")
                        }
                        .buttonStyle(VermilionPrimaryButtonStyle())
                        .disabled(viewModel.isBusy || !viewModel.isPlayCoverImported)
                    } else {
                        Button {
                            viewModel.saveAndApplyDisplayPatch()
                        } label: {
                            Label("保存并应用到游戏（重签部署）", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(SmokedGlassButtonStyle())
                        .disabled(viewModel.isBusy || !viewModel.isPlayCoverImported)
                    }
                }
                .padding(11)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(viewModel.needsDiskPatchApply ? R1999Palette.statusWarning.opacity(0.10) : R1999Palette.glassInset)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            viewModel.needsDiskPatchApply ? R1999Palette.statusWarning.opacity(0.45) : R1999Palette.brassHairline,
                            lineWidth: 0.9
                        )
                )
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

                OrnamentalDivider(showCenterDiamond: false)

                // PlayCover Window Aspect Ratio Mode
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 8) {
                        Text("PlayCover 窗口比例模式")
                            .font(R1999Font.body(13, weight: .semibold))
                            .foregroundStyle(R1999Palette.ivoryPrimary)
                        Spacer()
                        StatusPill(
                            "当前 PlayCover 窗口: \(viewModel.playCoverSettings.windowWidth)×\(viewModel.playCoverSettings.windowHeight) (resolution=\(viewModel.playCoverSettings.resolution))",
                            tone: .gold
                        )
                    }

                    NoirSegmentedPicker(
                        options: PlayCoverWindowMode.allCases,
                        selection: Binding(
                            get: { viewModel.playCoverSettings.windowMode },
                            set: {
                                viewModel.playCoverSettings.windowMode = $0
                                viewModel.playCoverSettingsDirty = true
                            }
                        )
                    ) { mode in
                        switch mode {
                        case .freeResizable: return "自由缩放（推荐）"
                        case .autoDisplay:   return "跟随显示器自动"
                        case .fixed16x9:     return "锁定 16:9"
                        case .fixed16x10:    return "锁定 16:10"
                        }
                    }

                    Text("推荐使用「自由缩放（推荐）」：在 16:9 窗口模式下完全零黑边，且拉伸窗口时 Retina Metal 渲染分辨率可自适应提升至超 4K 级。修改后请直接从本助手或应用程序快捷入口启动游戏（避免 PlayCover 界面覆写窗口尺寸）。")
                        .font(R1999Font.body(11.5))
                        .foregroundStyle(R1999Palette.ivorySecondary)
                }

                OrnamentalDivider(showCenterDiamond: false)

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
                        viewModel.persistConfigChange(requiresDiskRepatch: true)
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
                        viewModel.persistConfigChange(requiresDiskRepatch: true)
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
