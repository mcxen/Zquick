import Cocoa
import FinderSync

@objc(ZquickFinderSync)
final class FinderSync: FIFinderSync {
    private let settingsActionId = "__settings__"
    private var cachedMenuMtime: Date?
    private var cachedSnapshot: MenuSnapshot = MenuSnapshot.fromConfig(DefaultConfigFactory.createDefault())
    private var cachedIcon: NSImage?

    override init() {
        super.init()
        updateWatchedDirectories()

        let wsCenter = NSWorkspace.shared.notificationCenter
        wsCenter.addObserver(
            self,
            selector: #selector(volumesChanged(_:)),
            name: NSWorkspace.didMountNotification,
            object: nil
        )
        wsCenter.addObserver(
            self,
            selector: #selector(volumesChanged(_:)),
            name: NSWorkspace.didUnmountNotification,
            object: nil
        )
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func volumesChanged(_ notification: Notification) {
        updateWatchedDirectories()
    }

    private func updateWatchedDirectories() {
        var urls = Set<URL>([URL(fileURLWithPath: "/", isDirectory: true)])
        if let mounted = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [.volumeIsBrowsableKey],
            options: [.skipHiddenVolumes]
        ) {
            for vol in mounted {
                urls.insert(vol)
            }
        }
        FIFinderSyncController.default().directoryURLs = urls
    }

    override var toolbarItemName: String {
        return "Zquick"
    }

    override var toolbarItemToolTip: String {
        return "Zquick 文件夹快捷工具箱"
    }

    override var toolbarItemImage: NSImage {
        return loadMenuIcon() ?? NSImage(named: NSImage.actionTemplateName) ?? NSImage()
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        switch menuKind {
        case .contextualMenuForItems, .contextualMenuForContainer, .toolbarItemMenu:
            break
        default:
            return nil
        }

        let snapshot = loadMenuSnapshot()
        let rootMenu = NSMenu(title: "")
        let parentItem = NSMenuItem(title: snapshot.rootMenuTitle, action: nil, keyEquivalent: "")
        if let icon = loadMenuIcon() {
            parentItem.image = icon
        }

        let subMenu = NSMenu(title: snapshot.rootMenuTitle)
        subMenu.autoenablesItems = false

        for (index, item) in snapshot.items.enumerated() {
            if item.separatorBefore && index > 0 {
                subMenu.addItem(NSMenuItem.separator())
            }

            let menuItem = NSMenuItem(title: item.title, action: #selector(handleAction(_:)), keyEquivalent: "")
            menuItem.target = self
            menuItem.representedObject = item.id
            menuItem.isEnabled = true
            subMenu.addItem(menuItem)
        }

        if !snapshot.items.isEmpty {
            subMenu.addItem(NSMenuItem.separator())
        }

        let settingsItem = NSMenuItem(title: "管理菜单与设置...", action: #selector(handleAction(_:)), keyEquivalent: "")
        settingsItem.target = self
        settingsItem.representedObject = settingsActionId
        settingsItem.isEnabled = true
        subMenu.addItem(settingsItem)

        parentItem.submenu = subMenu
        rootMenu.addItem(parentItem)
        return rootMenu
    }

    @objc private func handleAction(_ sender: NSMenuItem) {
        guard let actionId = sender.representedObject as? String else {
            return
        }

        if actionId == settingsActionId {
            if let url = URL(string: "zquick://settings") {
                NSWorkspace.shared.open(url)
            }
            return
        }

        guard let targetFolder = resolveTargetFolderURL() else {
            return
        }

        var components = URLComponents()
        components.scheme = "zquick"
        components.host = "run"
        components.queryItems = [
            URLQueryItem(name: "id", value: actionId),
            URLQueryItem(name: "path", value: targetFolder.path)
        ]

        if let url = components.url {
            NSWorkspace.shared.open(url)
        }
    }

    private func resolveTargetFolderURL() -> URL? {
        let controller = FIFinderSyncController.default()
        if let selected = controller.selectedItemURLs(), let first = selected.first {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: first.path, isDirectory: &isDir) {
                return isDir.boolValue ? first : first.deletingLastPathComponent()
            }
        }
        return controller.targetedURL()
    }

    private func loadMenuSnapshot() -> MenuSnapshot {
        let url = SharedPaths.menuSnapshotURL
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let mtime = attrs[.modificationDate] as? Date {
            if let cachedMenuMtime, cachedMenuMtime == mtime {
                return cachedSnapshot
            }
            if let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode(MenuSnapshot.self, from: data) {
                cachedMenuMtime = mtime
                cachedSnapshot = decoded
                return decoded
            }
        }
        return cachedSnapshot
    }

    private func loadMenuIcon() -> NSImage? {
        if let cachedIcon {
            return cachedIcon
        }
        let bundle = Bundle(for: FinderSync.self)
        if let imgUrl = bundle.url(forResource: "menu_icon", withExtension: "png"),
           let img = NSImage(contentsOf: imgUrl) {
            img.size = NSSize(width: 16, height: 16)
            img.isTemplate = false
            cachedIcon = img
            return img
        }
        return nil
    }
}
