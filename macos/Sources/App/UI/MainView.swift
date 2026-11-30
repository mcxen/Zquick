import Cocoa
import SwiftUI

public struct MainView: View {
    @ObservedObject var appState: AppState
    let onRunTaskWindow: (MenuAction, String) -> Void

    @State private var selectedTab = 0
    @State private var selectedActionId: String?
    @State private var editingSheetItem: ActionEditSheetPayload?
    @State private var selectedHistoryBatchId: String?
    @State private var showRestoreAlert = false
    @State private var showClearHistoryAlert = false
    @State private var deleteCandidate: MenuAction?

    private struct ActionEditSheetPayload: Identifiable {
        let id = UUID()
        let action: MenuAction?
    }

    public init(appState: AppState, onRunTaskWindow: @escaping (MenuAction, String) -> Void) {
        self.appState = appState
        self.onRunTaskWindow = onRunTaskWindow
    }

    public var body: some View {
        VStack(spacing: 0) {
            statusHeader
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 10)

            if let msg = appState.bannerMessage {
                bannerView(message: msg, isError: appState.bannerIsError)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }

            TabView(selection: $selectedTab) {
                actionsTab
                    .tabItem { Label("右键菜单管理", systemImage: "list.bullet.rectangle") }
                    .tag(0)

                settingsTab
                    .tabItem { Label("全局设置", systemImage: "gearshape") }
                    .tag(1)

                historyTab
                    .tabItem { Label("撤销历史", systemImage: "arrow.uturn.backward.circle") }
                    .tag(2)
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
            .onChange(of: selectedTab) { newVal in
                if newVal == 2 {
                    appState.refreshHistory()
                    if selectedHistoryBatchId == nil {
                        selectedHistoryBatchId = appState.historyBatches.first?.id
                    }
                }
            }
        }
        .frame(minWidth: 920, minHeight: 620)
        .sheet(item: $editingSheetItem) { payload in
            ActionEditView(
                existingAction: payload.action,
                allActions: appState.config.actions,
                defaultConfirm: appState.config.confirmRenameByDefault
            ) { saved in
                if payload.action == nil {
                    appState.addAction(saved)
                    selectedActionId = saved.id
                } else {
                    appState.updateAction(saved)
                }
            }
        }
        .alert("恢复默认菜单列表", isPresented: $showRestoreAlert) {
            Button("取消", role: .cancel) {}
            Button("恢复默认", role: .destructive) {
                appState.restoreDefaultActions()
            }
        } message: {
            Text("确定将动作列表恢复为初始默认配置吗？自定义的动作将会丢失（全局工具路径保留）。")
        }
        .alert("清空撤销历史", isPresented: $showClearHistoryAlert) {
            Button("取消", role: .cancel) {}
            Button("确定清空", role: .destructive) {
                appState.clearHistory()
                selectedHistoryBatchId = nil
            }
        } message: {
            Text("清空后将无法一键还原历史重命名记录。")
        }
        .alert(item: $deleteCandidate) { candidate in
            Alert(
                title: Text("删除动作"),
                message: Text("确定删除菜单动作「\(candidate.title)」吗？"),
                primaryButton: .destructive(Text("删除")) {
                    appState.deleteAction(id: candidate.id)
                    if selectedActionId == candidate.id {
                        selectedActionId = nil
                    }
                },
                secondaryButton: .cancel(Text("取消"))
            )
        }
    }

    private var statusHeader: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Zquick 文件夹快捷整理与访达右键管理")
                    .font(.headline)

                HStack(spacing: 6) {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 9, height: 9)
                    Text(statusSummaryText)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer()

            HStack(spacing: 8) {
                Button("启用并同步右键菜单") {
                    appState.syncAndEnableExtension()
                }
                .buttonStyle(.borderedProminent)

                Button("停用扩展") {
                    appState.disableExtension()
                }
                .buttonStyle(.bordered)

                Button("系统扩展设置") {
                    FinderSyncManager.openSystemExtensionsSettings()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.gray.opacity(0.22), lineWidth: 1)
        )
    }

    private var statusDotColor: Color {
        let st = appState.extensionStatus
        if !st.isRegistered { return .orange }
        if !st.isEnabled { return .orange }
        return st.matchesCurrentApp ? .green : .red
    }

    private var statusSummaryText: String {
        let st = appState.extensionStatus
        if !st.isRegistered {
            return "访达右键扩展状态：未注册（点击右侧「启用并同步右键菜单」即可启用）"
        }
        if !st.isEnabled {
            return "访达右键扩展状态：已注册但未启用（请点击「启用并同步右键菜单」或在系统扩展设置中勾选）"
        }
        if st.matchesCurrentApp {
            return "访达右键扩展状态：已启用且匹配当前 App（\(appState.config.actions.filter(\.enabled).count) 项启用）"
        }
        return "访达右键扩展状态：已启用但指向其他路径（\(st.registeredPath)），建议点击重新同步"
    }

    private func bannerView(message: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundColor(isError ? .red : .green)
            Text(message)
                .font(.callout)
                .textSelection(.enabled)
            Spacer()
            Button("关闭") {
                appState.setBanner(nil, isError: false)
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isError ? Color.red.opacity(0.1) : Color.green.opacity(0.1))
        )
    }

    private var actionsTab: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button("新增动作") {
                    editingSheetItem = ActionEditSheetPayload(action: nil)
                }
                Button("编辑") {
                    if let act = selectedAction {
                        editingSheetItem = ActionEditSheetPayload(action: act)
                    }
                }
                .disabled(selectedAction == nil)

                Button("删除") {
                    if let act = selectedAction {
                        deleteCandidate = act
                    }
                }
                .disabled(selectedAction == nil)

                Divider().frame(height: 18)

                Button("上移") {
                    if let id = selectedActionId {
                        appState.moveAction(id: id, delta: -1)
                    }
                }
                .disabled(!canMoveSelected(-1))

                Button("下移") {
                    if let id = selectedActionId {
                        appState.moveAction(id: id, delta: 1)
                    }
                }
                .disabled(!canMoveSelected(1))

                Divider().frame(height: 18)

                Button("测试运行...") {
                    testRunSelectedAction()
                }
                .disabled(selectedAction == nil)

                Spacer()

                Button("恢复默认列表") {
                    showRestoreAlert = true
                }
            }
            .padding(.top, 6)

            // 表头
            HStack(spacing: 8) {
                Text("启用").frame(width: 44, alignment: .center)
                Text("分割").frame(width: 44, alignment: .center)
                Text("菜单名称").frame(width: 240, alignment: .leading)
                Text("类型").frame(width: 115, alignment: .leading)
                Text("参数摘要").frame(maxWidth: .infinity, alignment: .leading)
                Text("ID").frame(width: 150, alignment: .leading)
            }
            .font(.caption.bold())
            .foregroundColor(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(Color(nsColor: .controlBackgroundColor))
            .cornerRadius(4)

            List(selection: $selectedActionId) {
                ForEach(Array(appState.config.actions.enumerated()), id: \.element.id) { index, action in
                    HStack(spacing: 8) {
                        Toggle("", isOn: Binding(
                            get: { appState.config.actions[index].enabled },
                            set: { newVal in
                                appState.config.actions[index].enabled = newVal
                                appState.saveConfig()
                            }
                        ))
                        .labelsHidden()
                        .frame(width: 44, alignment: .center)

                        Toggle("", isOn: Binding(
                            get: { appState.config.actions[index].separatorBefore },
                            set: { newVal in
                                appState.config.actions[index].separatorBefore = newVal
                                appState.saveConfig()
                            }
                        ))
                        .labelsHidden()
                        .frame(width: 44, alignment: .center)

                        Text(action.title)
                            .fontWeight(.medium)
                            .frame(width: 240, alignment: .leading)
                            .lineLimit(1)

                        Text(action.kind.displayName)
                            .foregroundColor(.secondary)
                            .frame(width: 115, alignment: .leading)
                            .lineLimit(1)

                        Text(action.summary)
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .lineLimit(1)

                        Text(action.id)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundColor(.secondary)
                            .frame(width: 150, alignment: .leading)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                    .tag(action.id)
                    .onTapGesture(count: 2) {
                        editingSheetItem = ActionEditSheetPayload(action: action)
                    }
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))

            HStack {
                Text("共 \(appState.config.actions.count) 个动作，已启用 \(appState.config.actions.filter(\.enabled).count) 项。双击某行可编辑参数；修改后扩展会自动热加载最新菜单。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
            }
        }
    }

    private var selectedAction: MenuAction? {
        guard let id = selectedActionId else { return nil }
        return appState.config.actions.first { $0.id == id }
    }

    private func canMoveSelected(_ delta: Int) -> Bool {
        guard let id = selectedActionId,
              let idx = appState.config.actions.firstIndex(where: { $0.id == id }) else {
            return false
        }
        let target = idx + delta
        return target >= 0 && target < appState.config.actions.count
    }

    private func testRunSelectedAction() {
        guard let action = selectedAction else { return }
        let panel = NSOpenPanel()
        panel.title = "选择要运行「\(action.title)」的目标文件夹"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            onRunTaskWindow(action, url.path)
        }
    }

    private var settingsTab: some View {
        VStack(alignment: .leading, spacing: 0) {
            Form {
                Section("右键菜单外观") {
                    TextField("一级折叠菜单名称", text: $appState.config.rootMenuTitle)
                }

                Section("外部工具路径（留空则自动探测 Homebrew 与系统 PATH）") {
                    HStack {
                        TextField("7-Zip (7zz / 7z) 路径", text: $appState.config.sevenZipPath)
                        Button("浏览...") {
                            if let chosen = chooseExecutable(title: "选择 7zz 或 7z") {
                                appState.config.sevenZipPath = chosen
                            }
                        }
                        Button("自动检测") {
                            if let found = ProcessRunner.resolveToolPath(
                                configuredPath: appState.config.sevenZipPath,
                                candidates: ["/opt/homebrew/bin/7zz", "/opt/homebrew/bin/7z", "/usr/local/bin/7zz", "/usr/local/bin/7z", "7zz", "7z"]
                            ) {
                                appState.config.sevenZipPath = found
                                appState.setBanner("已检测到 7-Zip：\(found)", isError: false)
                            } else {
                                appState.setBanner("未找到 7zz/7z（无密码 .zip 可直接使用系统自带 zip；如需 .7z/加密请运行 brew install sevenzip）。", isError: true)
                            }
                        }
                    }

                    HStack {
                        TextField("FFmpeg 路径", text: $appState.config.ffmpegPath)
                        Button("浏览...") {
                            if let chosen = chooseExecutable(title: "选择 ffmpeg") {
                                appState.config.ffmpegPath = chosen
                            }
                        }
                        Button("自动检测") {
                            if let found = ProcessRunner.resolveToolPath(
                                configuredPath: appState.config.ffmpegPath,
                                candidates: ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "ffmpeg"]
                            ) {
                                appState.config.ffmpegPath = found
                                appState.setBanner("已检测到 FFmpeg：\(found)", isError: false)
                            } else {
                                appState.setBanner("未找到 ffmpeg（可通过 brew install ffmpeg 安装）。", isError: true)
                            }
                        }
                    }
                }

                Section("安全与配置") {
                    Toggle("新建重命名动作默认开启「执行前预览确认」", isOn: $appState.config.confirmRenameByDefault)

                    HStack {
                        Text("配置与历史目录")
                        Spacer()
                        Text(appState.configService.dataDirectory.path)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundColor(.secondary)
                            .textSelection(.enabled)
                        Button("在访达中打开") {
                            NSWorkspace.shared.open(appState.configService.dataDirectory)
                        }
                    }
                }

                Section("使用说明") {
                    Text("macOS 版使用 Finder Sync Extension 实现访达一级右键「\(appState.config.rootMenuTitle) ▶」级联菜单。首次安装如访达未出现菜单，请点击上方「启用并同步右键菜单」，或在「系统设置 -> 通用 -> 登录项与扩展 -> 访达扩展」中勾选 Zquick。")
                        .font(.callout)
                        .foregroundColor(.secondary)
                }
            }
            .formStyle(.grouped)

            HStack(spacing: 10) {
                Button("保存设置") {
                    if appState.config.rootMenuTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        appState.config.rootMenuTitle = "Zquick"
                    }
                    appState.saveConfig(showBanner: true)
                }

                Button("保存并同步访达扩展") {
                    if appState.config.rootMenuTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        appState.config.rootMenuTitle = "Zquick"
                    }
                    appState.syncAndEnableExtension()
                }
                .buttonStyle(.borderedProminent)

                Spacer()
            }
            .padding(12)
        }
    }

    private func chooseExecutable(title: String) -> String? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    private var historyTab: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button("刷新") {
                    appState.refreshHistory()
                }
                Button("撤销选中批次") {
                    if let id = selectedHistoryBatchId {
                        appState.undoBatch(id: id)
                    }
                }
                .disabled(selectedHistoryBatch == nil || selectedHistoryBatch?.undone == true)

                Button("清空历史") {
                    showClearHistoryAlert = true
                }
                .disabled(appState.historyBatches.isEmpty)

                Spacer()
            }
            .padding(.top, 6)

            VSplitView {
                List(selection: $selectedHistoryBatchId) {
                    ForEach(appState.historyBatches) { batch in
                        HStack(spacing: 10) {
                            Text(batch.createdAt)
                                .font(.system(.caption, design: .monospaced))
                                .frame(width: 150, alignment: .leading)
                            Text(batch.actionTitle)
                                .fontWeight(.medium)
                                .frame(width: 210, alignment: .leading)
                                .lineLimit(1)
                            Text(batch.targetDirectory)
                                .foregroundColor(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .lineLimit(1)
                            Text("\(batch.records.count) 项")
                                .frame(width: 60, alignment: .trailing)
                            Text(batch.undone ? "已撤销" : "可撤销")
                                .foregroundColor(batch.undone ? .secondary : .green)
                                .frame(width: 60, alignment: .center)
                        }
                        .tag(batch.id)
                    }
                }
                .listStyle(.bordered(alternatesRowBackgrounds: true))
                .frame(minHeight: 160)

                VStack(alignment: .leading, spacing: 4) {
                    Text("批次明细（原路径 -> 新路径）")
                        .font(.caption.bold())
                        .foregroundColor(.secondary)
                        .padding(.top, 4)

                    List {
                        if let batch = selectedHistoryBatch {
                            ForEach(batch.records) { rec in
                                HStack(spacing: 10) {
                                    Text(rec.isDirectory ? "文件夹" : "文件")
                                        .foregroundColor(.secondary)
                                        .frame(width: 48, alignment: .leading)
                                    Text(rec.oldPath)
                                        .font(.system(.caption, design: .monospaced))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .lineLimit(1)
                                    Image(systemName: "arrow.right")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Text(rec.newPath)
                                        .font(.system(.caption, design: .monospaced))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                    .listStyle(.bordered(alternatesRowBackgrounds: true))
                    .frame(minHeight: 140)
                }
            }
        }
    }

    private var selectedHistoryBatch: RenameBatch? {
        guard let id = selectedHistoryBatchId else { return nil }
        return appState.historyBatches.first { $0.id == id }
    }
}
