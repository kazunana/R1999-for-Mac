import AppKit
import SwiftUI

final class R1999AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.appearance = NSAppearance(named: .darkAqua)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async {
            if let window = NSApp.windows.first {
                window.appearance = NSAppearance(named: .darkAqua)
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.styleMask.insert(.fullSizeContentView)
                window.isMovableByWindowBackground = true
                window.backgroundColor = NSColor(srgbRed: 0.043, green: 0.041, blue: 0.055, alpha: 1.0)
                window.center()
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct R1999MacApp: App {
    @NSApplicationDelegateAdaptor(R1999AppDelegate.self) private var appDelegate
    @StateObject private var viewModel: AppViewModel

    init() {
        let initialTab = Self.parseInitialTabFromArguments()
        _viewModel = StateObject(wrappedValue: AppViewModel(initialTab: initialTab))
    }

    var body: some Scene {
        WindowGroup("重返未来：1999 Mac 助手") {
            MainWindowView(viewModel: viewModel)
                .frame(minWidth: 1080, minHeight: 700)
                .preferredColorScheme(.dark)
                .task {
                    await viewModel.initialLoad()
                    if let outPath = Self.parseSnapshotPathFromArguments() {
                        try? await Task.sleep(for: .milliseconds(500))
                        Self.captureMainWindowSnapshot(to: outPath)
                        NSApp.terminate(nil)
                    }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 750)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}

            CommandMenu("箱中操作") {
                Button("刷新环境检测") {
                    Task { await viewModel.refreshAll() }
                }
                .keyboardShortcut("r", modifiers: .command)

                Button("校验动态特征码与部署") {
                    viewModel.verifyInstallation()
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])

                Divider()

                Button("启动游戏") {
                    viewModel.launchGame()
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])
            }

            CommandMenu("页面切换") {
                Button("箱中总览") { viewModel.selectedTab = .dashboard }
                    .keyboardShortcut("1", modifiers: .command)
                Button("安装向导") { viewModel.selectedTab = .wizard }
                    .keyboardShortcut("2", modifiers: .command)
                Button("画面与输入") { viewModel.selectedTab = .settings }
                    .keyboardShortcut("3", modifiers: .command)
                Button("诊断与日志") { viewModel.selectedTab = .diagnostics }
                    .keyboardShortcut("4", modifiers: .command)
                Button("维护与卸载") { viewModel.selectedTab = .maintenance }
                    .keyboardShortcut("5", modifiers: .command)
            }
        }
    }

    private static func parseInitialTabFromArguments() -> SidebarTab {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--tab"), idx + 1 < args.count {
            let value = args[idx + 1].lowercased()
            if let tab = SidebarTab(rawValue: value) {
                return tab
            }
        }
        return .dashboard
    }

    private static func parseSnapshotPathFromArguments() -> String? {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--snapshot"), idx + 1 < args.count {
            return args[idx + 1]
        }
        return nil
    }

    @MainActor
    private static func captureMainWindowSnapshot(to path: String) {
        guard let window = NSApp.windows.first,
              let contentView = window.contentView else {
            return
        }
        contentView.layoutSubtreeIfNeeded()
        let bounds = contentView.bounds
        guard bounds.width > 0, bounds.height > 0,
              let rep = contentView.bitmapImageRepForCachingDisplay(in: bounds) else {
            return
        }
        contentView.cacheDisplay(in: bounds, to: rep)
        if let pngData = rep.representation(using: .png, properties: [:]) {
            try? pngData.write(to: URL(fileURLWithPath: path))
        }
    }
}
