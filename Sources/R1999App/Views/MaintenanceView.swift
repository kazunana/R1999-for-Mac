import R1999Core
import SwiftUI

public struct MaintenanceView: View {
    @ObservedObject public var viewModel: AppViewModel

    public init(viewModel: AppViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                NoirPageHeader(
                    eyebrow: "SUITCASE MAINTENANCE · 05",
                    title: "维护与安全卸载",
                    subtitle: "管理 Finder 应用程序快捷入口、快速打开相关系统目录，或按需安全清理残留文件至废纸篓。"
                )

                shortcutManagementCard
                quickFoldersCard
                safeUninstallCard
            }
            .padding(.horizontal, 26)
            .padding(.top, 28)
            .padding(.bottom, 24)
        }
        .alert("确认移入废纸篓？", isPresented: $viewModel.showTrashConfirmation) {
            Button("取消", role: .cancel) {}
            Button("移入废纸篓", role: .destructive) {
                viewModel.executeSelectedTrashCleanup()
            }
        } message: {
            let names = viewModel.selectedCleanupItems.map(\.title).joined(separator: "、")
            let sizeText = formatByteSize(viewModel.selectedCleanupTotalBytes)
            Text("即将把以下 \(viewModel.selectedCleanupItems.count) 项（约 \(sizeText)）移入 macOS 废纸篓：\n\(names)\n\n该操作可随时在废纸篓中还原，且绝不会删除 App Store 原版游戏。")
        }
    }

    // MARK: - 1. Finder Shortcut Management

    private var shortcutManagementCard: some View {
        SmokedGlassCard(
            eyebrow: "FINDER APPLICATION ENTRY",
            title: "Finder 应用程序入口管理",
            subtitle: "在 /Applications 中维护指向 PlayCover 游戏包的符号链接，方便在聚焦搜索（Spotlight）或启动台直接打开。"
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    shortcutStatusBadge

                    Text(shortcutDetailDescription)
                        .font(R1999Font.body(12.5))
                        .foregroundStyle(R1999Palette.ivorySecondary)

                    Spacer()
                }

                TechnicalReadoutRow(label: "快捷入口路径", value: viewModel.paths.defaultShortcutURL.path)

                OrnamentalDivider(showCenterDiamond: false)

                HStack(spacing: 10) {
                    Button {
                        viewModel.installShortcut()
                    } label: {
                        Label("创建 / 修复快捷入口", systemImage: "link.badge.plus")
                    }
                    .buttonStyle(ChampagneGoldButtonStyle())
                    .disabled(viewModel.isBusy || !viewModel.isPlayCoverImported)

                    Button {
                        viewModel.removeShortcut()
                    } label: {
                        Label("移除快捷入口", systemImage: "link")
                    }
                    .buttonStyle(SmokedGlassButtonStyle())
                    .disabled(viewModel.isBusy || !(viewModel.snapshot?.shortcutStatus.isInstalled == true))

                    Button {
                        viewModel.revealFile(viewModel.paths.defaultShortcutURL)
                    } label: {
                        Label("在 Finder 中显示", systemImage: "folder")
                    }
                    .buttonStyle(SmokedGlassButtonStyle())

                    Spacer()
                }
            }
        }
    }

    @ViewBuilder
    private var shortcutStatusBadge: some View {
        switch viewModel.snapshot?.shortcutStatus {
        case .installed:
            StatusPill("已创建", tone: .success, icon: "checkmark.circle.fill")
        case .notInstalled, .none:
            StatusPill("未创建", tone: .neutral)
        case .broken:
            StatusPill("链接已失效", tone: .warning, icon: "exclamationmark.triangle")
        case .conflict:
            StatusPill("存在同名冲突", tone: .danger, icon: "xmark.octagon")
        }
    }

    private var shortcutDetailDescription: String {
        switch viewModel.snapshot?.shortcutStatus {
        case .installed(_, let target):
            return "指向 \(target.lastPathComponent)"
        case .notInstalled, .none:
            return "尚未在「应用程序」中创建快捷入口"
        case .broken(_, let target):
            return "原目标已不存在：\(target.path)"
        case .conflict(_, let existing):
            return "检测到非本助手创建的同名文件：\(existing)"
        }
    }

    // MARK: - 2. Quick Directories

    private var quickFoldersCard: some View {
        SmokedGlassCard(
            eyebrow: "ARCHIVAL DIRECTORY SHORTCUTS",
            title: "常用目录快捷跳转"
        ) {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                folderButton(
                    title: "PlayCover 应用目录",
                    subtitle: "Containers/PlayCover/Applications",
                    icon: "app.badge"
                ) {
                    viewModel.openDirectory(viewModel.paths.playCoverApplicationsDirectory, createIfMissing: false)
                }

                folderButton(
                    title: "PlayCover 设置目录",
                    subtitle: "App Settings/*.plist",
                    icon: "gearshape.2"
                ) {
                    viewModel.openDirectory(viewModel.paths.playCoverAppSettingsDirectory, createIfMissing: false)
                }

                folderButton(
                    title: "助手配置与日志",
                    subtitle: "Application Support/R1999Mac",
                    icon: "doc.text.magnifyingglass"
                ) {
                    viewModel.openDirectory(viewModel.paths.supportDirectory, createIfMissing: true)
                }

                folderButton(
                    title: "本机编译与 IPA 缓存",
                    subtitle: "R1999Mac/build",
                    icon: "shippingbox"
                ) {
                    viewModel.openDirectory(viewModel.paths.buildCacheDirectory, createIfMissing: true)
                }

                folderButton(
                    title: "文稿游戏数据目录",
                    subtitle: "~/Documents",
                    icon: "doc.on.doc"
                ) {
                    viewModel.openDirectory(viewModel.paths.documentsDirectory, createIfMissing: false)
                }

                folderButton(
                    title: "App Store 游戏原件",
                    subtitle: viewModel.snapshot?.appStoreGame?.outerAppPath.lastPathComponent ?? "/Applications",
                    icon: "bag"
                ) {
                    if let app = viewModel.snapshot?.appStoreGame {
                        viewModel.revealFile(app.outerAppPath)
                    } else {
                        viewModel.openDirectory(viewModel.paths.applicationsDirectory)
                    }
                }
            }
        }
    }

    private func folderButton(
        title: String,
        subtitle: String,
        icon: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(R1999Palette.champagneGold)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(R1999Font.body(12.5, weight: .semibold))
                        .foregroundStyle(R1999Palette.ivoryPrimary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(R1999Font.mono(10))
                        .foregroundStyle(R1999Palette.ivoryMuted)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(R1999Palette.glassInset)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(R1999Palette.brassHairline, lineWidth: 0.9)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. Granular Safe Uninstall (Trash Only)

    private var safeUninstallCard: some View {
        SmokedGlassCard(
            eyebrow: "REVERSIBLE TRASH CLEANUP",
            title: "精细化安全清理与卸载",
            subtitle: "仅移入 macOS 废纸篓（FileManager.trashItem），绝不使用永久删除，也不会改动 App Store 原版游戏。"
        ) {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(viewModel.cleanupItems) { item in
                    let isSelected = viewModel.selectedCleanupIDs.contains(item.id)

                    HStack(alignment: .top, spacing: 12) {
                        Button {
                            if item.exists {
                                viewModel.toggleCleanupSelection(item.id)
                            }
                        } label: {
                            Image(systemName: item.exists ? (isSelected ? "checkmark.square.fill" : "square") : "minus.square")
                                .font(.system(size: 16))
                                .foregroundStyle(
                                    !item.exists
                                    ? R1999Palette.ivoryMuted.opacity(0.45)
                                    : (isSelected ? R1999Palette.vermilionBright : R1999Palette.ivorySecondary)
                                )
                        }
                        .buttonStyle(.plain)
                        .disabled(!item.exists)
                        .padding(.top, 2)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(item.title)
                                    .font(R1999Font.body(13, weight: .semibold))
                                    .foregroundStyle(item.exists ? R1999Palette.ivoryPrimary : R1999Palette.ivoryMuted)

                                if item.exists {
                                    StatusPill(item.sizeBytes > 0 ? formatByteSize(item.sizeBytes) : "符号链接", tone: .gold)
                                } else {
                                    StatusPill("当前不存在", tone: .neutral)
                                }
                            }

                            Text(item.description)
                                .font(R1999Font.body(11.5))
                                .foregroundStyle(R1999Palette.ivorySecondary)

                            if !item.paths.isEmpty {
                                Text(item.paths.map(\.path).joined(separator: "  ·  "))
                                    .font(R1999Font.mono(10.5))
                                    .foregroundStyle(R1999Palette.ivoryMuted)
                                    .lineLimit(2)
                                    .textSelection(.enabled)
                            }
                        }

                        Spacer()
                    }
                    .padding(11)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(item.exists && isSelected ? R1999Palette.statusDanger.opacity(0.12) : R1999Palette.glassInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(
                                item.exists && isSelected ? R1999Palette.statusDanger.opacity(0.48) : R1999Palette.brassHairline,
                                lineWidth: 0.9
                            )
                    )
                }

                OrnamentalDivider(showCenterDiamond: false)

                HStack {
                    if viewModel.selectedCleanupItems.isEmpty {
                        Text("未勾选任何可清理项目。")
                            .font(R1999Font.body(12))
                            .foregroundStyle(R1999Palette.ivoryMuted)
                    } else {
                        Text("已选 \(viewModel.selectedCleanupItems.count) 项 · 预计释放 \(formatByteSize(viewModel.selectedCleanupTotalBytes))（可从废纸篓还原）")
                            .font(R1999Font.body(12, weight: .medium))
                            .foregroundStyle(R1999Palette.ivoryPrimary)
                    }

                    Spacer()

                    Button {
                        Task { await viewModel.refreshAll() }
                    } label: {
                        Label("重新扫描大小", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(SmokedGlassButtonStyle())

                    Button {
                        viewModel.showTrashConfirmation = true
                    } label: {
                        Label("移入废纸篓", systemImage: "trash")
                    }
                    .buttonStyle(CrimsonDestructiveButtonStyle())
                    .disabled(viewModel.selectedCleanupItems.isEmpty || viewModel.isBusy)
                }
            }
        }
    }
}
