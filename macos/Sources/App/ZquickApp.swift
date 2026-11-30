import Cocoa
import SwiftUI

private func displayVersionString() -> String {
    if let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, !v.isEmpty {
        return v
    }
    return "1.1.0"
}

private func handleCliFlagsIfAny() -> (shouldLaunchGUI: Bool, initialRunRequest: (actionId: String, path: String)?) {
    let args = Array(CommandLine.arguments.dropFirst())
    guard let first = args.first else {
        return (true, nil)
    }

    if first == "--version" {
        print(displayVersionString())
        return (false, nil)
    }

    if first == "--install" {
        let configService = ConfigService()
        let cfg = configService.load()
        let res = FinderSyncManager.installAndEnable(configService: configService, config: cfg)
        print(res.message)
        exit(res.ok ? 0 : 1)
    }

    if first == "--uninstall" {
        let res = FinderSyncManager.disable()
        print(res.message)
        exit(res.ok ? 0 : 1)
    }

    if first == "run", args.count >= 3 {
        let actionId = args[1]
        let folderPath = args.dropFirst(2).joined(separator: " ")
        return (true, (actionId, folderPath))
    }

    return (true, nil)
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let appState = AppState()
    private var mainWindow: NSWindow?
    private var taskWindows: [ObjectIdentifier: NSWindow] = [:]
    var pendingInitialRun: (actionId: String, path: String)?
    private var launchedViaURL = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupAppMenus()
        FinderSyncManager.registerMainAppWithLaunchServices()

        if let initial = pendingInitialRun {
            pendingInitialRun = nil
            launchTask(actionId: initial.actionId, folderPath: initial.path)
            return
        }

        // 若是通过 URL Scheme 唤起的，application(_:open:) 会打开对应窗口，避免弹出多余空主窗
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if !self.launchedViaURL && self.taskWindows.isEmpty {
                self.showMainWindow()
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        launchedViaURL = true
        for url in urls {
            handleIncomingURL(url)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }

    private func handleIncomingURL(_ url: URL) {
        guard url.scheme?.lowercased() == "zquick" else { return }
        let host = url.host?.lowercased() ?? ""

        if host == "settings" {
            showMainWindow()
            return
        }

        if host == "run", let components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            let queryItems = components.queryItems ?? []
            let actionId = queryItems.first(where: { $0.name == "id" })?.value ?? ""
            let path = queryItems.first(where: { $0.name == "path" })?.value ?? ""
            if !actionId.isEmpty && !path.isEmpty {
                launchTask(actionId: actionId, folderPath: path)
            }
        }
    }

    func showMainWindow() {
        appState.refreshExtensionStatus()
        appState.refreshHistory()

        if let mainWindow {
            mainWindow.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let rootView = MainView(appState: appState) { [weak self] action, path in
            self?.openTaskWindow(action: action, folderPath: path)
        }
        let hosting = NSHostingController(rootView: rootView)
        let win = NSWindow(contentViewController: hosting)
        win.title = "Zquick v\(displayVersionString()) - 访达右键工具箱"
        win.setContentSize(NSSize(width: 980, height: 660))
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        win.center()
        win.delegate = self
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        mainWindow = win
    }

    private func launchTask(actionId: String, folderPath: String) {
        appState.reloadConfig()
        guard let action = appState.config.actions.first(where: { $0.id.caseInsensitiveCompare(actionId) == .orderedSame }) else {
            let alert = NSAlert()
            alert.messageText = "未找到右键动作"
            alert.informativeText = "未在配置中找到动作「\(actionId)」，请打开 Zquick 管理界面确认。"
            alert.alertStyle = .warning
            alert.runModal()
            showMainWindow()
            return
        }

        openTaskWindow(action: action, folderPath: folderPath)
    }

    private func openTaskWindow(action: MenuAction, folderPath: String) {
        var windowRef: NSWindow?
        let session = RunTaskSession(
            configService: appState.configService,
            historyService: appState.historyService,
            config: appState.config,
            action: action,
            folderPath: folderPath,
            onHistoryChanged: { [weak self] in
                self?.appState.refreshHistory()
            },
            onCloseWindow: {
                windowRef?.close()
            }
        )

        let hosting = NSHostingController(rootView: RunTaskView(session: session))
        let win = NSWindow(contentViewController: hosting)
        windowRef = win
        win.title = "Zquick - \(action.title)"
        win.setContentSize(NSSize(width: 780, height: 540))
        win.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        win.center()
        win.delegate = self
        taskWindows[ObjectIdentifier(win)] = win
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        guard let win = notification.object as? NSWindow else { return }
        if win == mainWindow {
            mainWindow = nil
        }
        taskWindows.removeValue(forKey: ObjectIdentifier(win))
    }

    private func setupAppMenus() {
        let mainMenu = NSMenu()

        // 应用菜单
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 Zquick", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "隐藏 Zquick", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "全部显示", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "退出 Zquick", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        // 编辑菜单（保障 TextField / TextEditor 支持 Cmd+C/V/X/A/Z）
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        NSApp.mainMenu = mainMenu
    }
}

@main
enum ZquickLauncher {
    @MainActor
    static func main() {
        let cliResult = handleCliFlagsIfAny()
        guard cliResult.shouldLaunchGUI else { return }

        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = AppDelegate()
        delegate.pendingInitialRun = cliResult.initialRunRequest
        app.delegate = delegate
        app.run()
    }
}
