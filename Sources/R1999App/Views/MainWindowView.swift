import AppKit
import R1999Core
import SwiftUI

public struct MainWindowView: View {
    @ObservedObject public var viewModel: AppViewModel
    @ObservedObject private var artwork: ThemeArtworkProvider

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
        self.artwork = viewModel.artwork
    }

    public var body: some View {
        ZStack {
            // 1. Full-Bleed Cinematic Reverse: 1999 Backdrop Layer
            cinematicBackdrop
                .ignoresSafeArea()

            // 2. Main Split Layout (Smoked-Glass Left Rail + Content Canvas)
            HStack(spacing: 0) {
                sidebar
                    .frame(width: 232)

                // Metallic champagne-gold vertical hairline
                Rectangle()
                    .fill(
                        LinearGradient(
                            colors: [
                                R1999Palette.champagneGold.opacity(0.08),
                                R1999Palette.champagneGold.opacity(0.42),
                                R1999Palette.champagneGold.opacity(0.12)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 1)

                detailCanvas
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(R1999Palette.obsidianVoid)
        .tint(R1999Palette.vermilionBright)
    }

    // MARK: - Full-Bleed Atmospheric Backdrop + Film-Noir Vignette

    @ViewBuilder
    private var cinematicBackdrop: some View {
        ZStack {
            R1999Palette.obsidianVoid

            if let bg = backdropImage(for: viewModel.selectedTab) {
                GeometryReader { geo in
                    Image(nsImage: bg)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .opacity(viewModel.selectedTab == .dashboard ? 0.84 : 0.36)
                        .blur(radius: viewModel.selectedTab == .dashboard ? 0 : 2.5)
                }
            }

            // Directional film-noir scrims tailored per tab
            if viewModel.selectedTab == .dashboard {
                // Keep upper-center/right dirigible & poppies rich while making left text + bottom deck ultra-crisp
                LinearGradient(
                    stops: [
                        .init(color: R1999Palette.obsidianVoid.opacity(0.88), location: 0.0),
                        .init(color: R1999Palette.obsidianVoid.opacity(0.62), location: 0.34),
                        .init(color: R1999Palette.obsidianVoid.opacity(0.18), location: 0.68),
                        .init(color: R1999Palette.obsidianVoid.opacity(0.45), location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )

                LinearGradient(
                    stops: [
                        .init(color: R1999Palette.obsidianVoid.opacity(0.42), location: 0.0),
                        .init(color: Color.clear, location: 0.25),
                        .init(color: R1999Palette.obsidianVoid.opacity(0.55), location: 0.64),
                        .init(color: R1999Palette.obsidianVoid.opacity(0.94), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                // Deeper editorial scrim for Wizard / Settings / Diagnostics / Maintenance
                LinearGradient(
                    colors: [
                        R1999Palette.obsidianVoid.opacity(0.76),
                        R1999Palette.obsidianBase.opacity(0.68),
                        R1999Palette.obsidianVoid.opacity(0.88)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .animation(.easeInOut(duration: 0.28), value: viewModel.selectedTab)
    }

    private func backdropImage(for tab: SidebarTab) -> NSImage? {
        switch tab {
        case .dashboard:
            return artwork.stagePoppyBG ?? artwork.heroVertinBG
        case .wizard:
            return artwork.heroVertinBG ?? artwork.theaterStageBG
        case .settings, .diagnostics, .maintenance:
            return artwork.theaterStageBG ?? artwork.stagePoppyBG
        }
    }

    // MARK: - Left Smoked-Glass Navigation Rail

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Clearance for macOS traffic-light window controls + Brand Header
            HStack(spacing: 11) {
                if let icon = artwork.displayGameIcon {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(R1999Palette.champagneGoldGradient, lineWidth: 1.3)
                        )
                        .shadow(color: .black.opacity(0.55), radius: 6, x: 0, y: 3)
                } else {
                    BrassSuitcaseEmblem(size: 40)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("重返未来：1999")
                        .font(R1999Font.display(15, weight: .bold))
                        .foregroundStyle(R1999Palette.ivoryPrimary)
                        .lineLimit(1)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(R1999Palette.vermilionBright)
                            .frame(width: 5, height: 5)
                        Text("MAC LAUNCHER")
                            .font(R1999Font.eyebrow(9))
                            .tracking(1.6)
                            .foregroundStyle(R1999Palette.champagneGold)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 38)
            .padding(.bottom, 16)

            OrnamentalDivider(color: R1999Palette.champagneGold.opacity(0.32))
                .padding(.horizontal, 14)
                .padding(.bottom, 14)

            // Navigation Items
            VStack(spacing: 5) {
                ForEach(SidebarTab.allCases) { tab in
                    sidebarItem(for: tab)
                }
            }
            .padding(.horizontal, 12)

            Spacer(minLength: 16)

            // Compact System Telemetry Panel
            sidebarTelemetryBox
                .padding(.horizontal, 14)
                .padding(.bottom, 16)
        }
        .background(
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                Rectangle().fill(R1999Palette.glassSidebar)
            }
        )
    }

    private func sidebarItem(for tab: SidebarTab) -> some View {
        let isSelected = (viewModel.selectedTab == tab)

        return Button {
            viewModel.selectedTab = tab
        } label: {
            HStack(spacing: 11) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? R1999Palette.goldBright : R1999Palette.ivorySecondary)
                    .frame(width: 20, alignment: .center)

                VStack(alignment: .leading, spacing: 1) {
                    Text(tab.title)
                        .font(R1999Font.body(13.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? R1999Palette.ivoryPrimary : R1999Palette.ivorySecondary)

                    Text(tab.englishCode)
                        .font(R1999Font.eyebrow(8.5))
                        .tracking(1.5)
                        .foregroundStyle(isSelected ? R1999Palette.champagneGold : R1999Palette.ivoryMuted)
                }

                Spacer(minLength: 4)

                sidebarAccessoryBadge(for: tab)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isSelected
                        ? AnyShapeStyle(
                            LinearGradient(
                                colors: [
                                    R1999Palette.vermilion.opacity(0.22),
                                    R1999Palette.champagneGold.opacity(0.10)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        : AnyShapeStyle(Color.clear)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        isSelected ? R1999Palette.champagneGold.opacity(0.45) : Color.clear,
                        lineWidth: 0.9
                    )
            )
            .overlay(alignment: .leading) {
                if isSelected {
                    Capsule(style: .continuous)
                        .fill(R1999Palette.vermilionBright)
                        .frame(width: 3, height: 22)
                        .offset(x: 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func sidebarAccessoryBadge(for tab: SidebarTab) -> some View {
        switch tab {
        case .wizard:
            if !viewModel.isDeployedHealthy {
                Text(viewModel.recommendedWizardStep.roman)
                    .font(R1999Font.chronometer(10, weight: .bold))
                    .foregroundStyle(R1999Palette.ivoryPrimary)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(R1999Palette.vermilion))
            } else {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(R1999Palette.statusSuccess)
            }
        case .diagnostics:
            if let rep = viewModel.scanReport {
                Circle()
                    .fill(rep.isCompatible ? R1999Palette.statusSuccess : R1999Palette.statusDanger)
                    .frame(width: 7, height: 7)
            }
        default:
            EmptyView()
        }
    }

    private var sidebarTelemetryBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("SYSTEM TELEMETRY")
                    .font(R1999Font.eyebrow(8.5))
                    .tracking(1.6)
                    .foregroundStyle(R1999Palette.champagneGold)
                Spacer()
                if viewModel.snapshot?.isGameRunning == true {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(R1999Palette.statusSuccess)
                            .frame(width: 6, height: 6)
                        Text("运行中")
                            .font(R1999Font.body(10, weight: .medium))
                            .foregroundStyle(R1999Palette.statusSuccess)
                    }
                }
            }

            if let snap = viewModel.snapshot {
                VStack(alignment: .leading, spacing: 4) {
                    telemetryLine("架构", snap.isAppleSilicon ? "Apple Silicon (\(snap.architecture))" : snap.architecture)
                    telemetryLine("系统", "macOS \(snap.macOSVersionString)")
                    telemetryLine("容器", snap.hasPlayCover ? "PlayCover 已就绪" : "PlayCover 待安装")
                    telemetryLine("空间", String(format: "%.1f GB 可用", snap.freeDiskSpaceGB))
                }
            } else {
                Text("正在检测本机环境...")
                    .font(R1999Font.body(11))
                    .foregroundStyle(R1999Palette.ivoryMuted)
            }

            Button {
                Task { await viewModel.refreshAll() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("刷新环境检测")
                        .font(R1999Font.body(11, weight: .medium))
                }
                .foregroundStyle(R1999Palette.goldBright)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(R1999Palette.brassHairline, lineWidth: 0.85)
                )
            }
            .buttonStyle(.plain)
            .disabled(viewModel.isBusy)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(R1999Palette.glassInset)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(R1999Palette.brassHairline, lineWidth: 0.9)
        )
    }

    private func telemetryLine(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(R1999Font.body(10.5))
                .foregroundStyle(R1999Palette.ivoryMuted)
            Spacer()
            Text(value)
                .font(R1999Font.mono(10.5, weight: .medium))
                .foregroundStyle(R1999Palette.ivoryPrimary.opacity(0.92))
                .lineLimit(1)
        }
    }

    // MARK: - Right Content Canvas

    private var detailCanvas: some View {
        VStack(spacing: 0) {
            if viewModel.isBusy {
                busyProgressRibbon
            } else if let banner = viewModel.banner {
                statusBannerRibbon(banner)
            }

            Group {
                switch viewModel.selectedTab {
                case .dashboard:
                    DashboardView(viewModel: viewModel)
                case .wizard:
                    WizardView(viewModel: viewModel)
                case .settings:
                    SettingsPanelView(viewModel: viewModel)
                case .diagnostics:
                    DiagnosticsView(viewModel: viewModel)
                case .maintenance:
                    MaintenanceView(viewModel: viewModel)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var busyProgressRibbon: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
                .tint(R1999Palette.goldBright)

            Text(viewModel.busyTitle)
                .font(R1999Font.body(12.5, weight: .medium))
                .foregroundStyle(R1999Palette.ivoryPrimary)

            if let latest = viewModel.logs.last?.message, !latest.isEmpty, !latest.hasPrefix("▶ ") {
                Text("·")
                    .foregroundStyle(R1999Palette.champagneGold.opacity(0.6))
                Text(latest)
                    .font(R1999Font.mono(11.5))
                    .foregroundStyle(R1999Palette.goldBright)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer()

            Text("PROCESSING")
                .font(R1999Font.eyebrow(9.5))
                .tracking(1.6)
                .foregroundStyle(R1999Palette.champagneGold)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 10)
        .background(R1999Palette.obsidianSurface.opacity(0.94))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(R1999Palette.champagneGold.opacity(0.4))
                .frame(height: 1)
        }
    }

    private func statusBannerRibbon(_ banner: StatusBanner) -> some View {
        HStack(spacing: 10) {
            StatusPill(banner.title, tone: banner.tone)

            if let detail = banner.detail {
                Text(detail)
                    .font(R1999Font.body(12))
                    .foregroundStyle(R1999Palette.ivorySecondary)
                    .lineLimit(2)
            }

            Spacer()

            Button {
                viewModel.dismissBanner()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(R1999Palette.ivoryMuted)
                    .padding(4)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 9)
        .background(R1999Palette.obsidianSurface.opacity(0.92))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(R1999Palette.brassHairline)
                .frame(height: 1)
        }
    }
}
