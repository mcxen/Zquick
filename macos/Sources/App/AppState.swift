import Combine
import Foundation

@MainActor
public final class AppState: ObservableObject {
    public let configService: ConfigService
    public let historyService: HistoryService

    @Published public var config: AppConfig
    @Published public var extensionStatus: ExtensionStatus
    @Published public var historyBatches: [RenameBatch]
    @Published public var bannerMessage: String?
    @Published public var bannerIsError: Bool = false

    public init(
        configService: ConfigService = ConfigService(),
        historyService: HistoryService = HistoryService()
    ) {
        self.configService = configService
        self.historyService = historyService
        self.config = configService.load()
        self.extensionStatus = FinderSyncManager.getStatus()
        self.historyBatches = historyService.loadAll()
    }

    public func reloadConfig() {
        config = configService.load()
    }

    public func saveConfig(showBanner: Bool = false) {
        do {
            try configService.save(config)
            if showBanner {
                setBanner("设置已保存并同步菜单快照。", isError: false)
            }
        } catch {
            setBanner("保存配置失败：\(error.localizedDescription)", isError: true)
        }
    }

    public func restoreDefaultActions() {
        let defaults = DefaultConfigFactory.createDefault()
        config.actions = defaults.actions
        saveConfig()
        setBanner("已恢复默认菜单动作列表。", isError: false)
    }

    public func addAction(_ action: MenuAction) {
        config.actions.append(action)
        saveConfig()
    }

    public func updateAction(_ action: MenuAction) {
        if let idx = config.actions.firstIndex(where: { $0.id == action.id }) {
            config.actions[idx] = action
            saveConfig()
        }
    }

    public func deleteAction(id: String) {
        config.actions.removeAll { $0.id == id }
        KeychainHelper.deletePassword(forActionId: id)
        saveConfig()
    }

    public func moveAction(id: String, delta: Int) {
        guard let idx = config.actions.firstIndex(where: { $0.id == id }) else { return }
        let target = idx + delta
        guard target >= 0, target < config.actions.count else { return }
        let item = config.actions.remove(at: idx)
        config.actions.insert(item, at: target)
        saveConfig()
    }

    public func refreshExtensionStatus() {
        extensionStatus = FinderSyncManager.getStatus()
    }

    public func syncAndEnableExtension() {
        let res = FinderSyncManager.installAndEnable(configService: configService, config: config)
        refreshExtensionStatus()
        setBanner(res.message, isError: !res.ok)
    }

    public func disableExtension() {
        let res = FinderSyncManager.disable()
        refreshExtensionStatus()
        setBanner(res.message, isError: !res.ok)
    }

    public func refreshHistory() {
        historyBatches = historyService.loadAll()
    }

    public func undoBatch(id: String) {
        var logs = [String]()
        let result = historyService.undoBatch(id: id) { line in
            logs.append(line)
        }
        refreshHistory()
        setBanner("撤销完成：还原 \(result.restored) 项，跳过 \(result.skipped) 项。", isError: false)
    }

    public func clearHistory() {
        historyService.clearHistory()
        refreshHistory()
        setBanner("已清空历史记录。", isError: false)
    }

    public func setBanner(_ message: String?, isError: Bool) {
        bannerMessage = message
        bannerIsError = isError
    }
}
