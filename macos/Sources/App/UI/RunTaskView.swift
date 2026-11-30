import Cocoa
import SwiftUI

public enum RunPhase: Equatable {
    case preparing
    case needsPrefixInput(prompt: String, defaultValue: String, recentPrefixes: [String])
    case needsPasswordInput(prompt: String)
    case needsRenamePreview(actionTitle: String)
    case showingReport(header: String, text: String)
    case running
    case finished
}

@MainActor
public final class RunTaskSession: ObservableObject {
    public let configService: ConfigService
    public let historyService: HistoryService
    public var config: AppConfig
    public let rootAction: MenuAction
    public let folderPath: String

    @Published public var phase: RunPhase = .preparing
    @Published public var statusText: String = "准备就绪..."
    @Published public var progress: Double = 0
    @Published public var logs: [String] = []
    @Published public var previewItems: [RenamePlanItem] = []
    @Published public var executedBatches: [RenameBatch] = []
    @Published public var prefixInputText: String = ""
    @Published public var passwordInputText: String = ""

    private var promptContinuation: CheckedContinuation<String?, Never>?
    private var previewContinuation: CheckedContinuation<Bool, Never>?
    private var runningTask: Task<Void, Never>?
    private let onCloseWindow: () -> Void
    private let onHistoryChanged: () -> Void

    public init(
        configService: ConfigService,
        historyService: HistoryService,
        config: AppConfig,
        action: MenuAction,
        folderPath: String,
        onHistoryChanged: @escaping () -> Void,
        onCloseWindow: @escaping () -> Void
    ) {
        self.configService = configService
        self.historyService = historyService
        self.config = config
        self.rootAction = action
        self.folderPath = PathGuard.normalizeFolderPath(folderPath)
        self.onHistoryChanged = onHistoryChanged
        self.onCloseWindow = onCloseWindow
    }

    public func start() {
        guard runningTask == nil else { return }

        let allowProtected = rootAction.kind == .listFolder
        if case .failure(let err) = PathGuard.validateFolder(folderPath, allowProtectedRoot: allowProtected) {
            appendLog("[错误] \(err.localizedDescription)")
            statusText = "路径校验失败"
            phase = .finished
            return
        }

        if rootAction.kind == .listFolder {
            let result = ActionExecutor.buildFolderOverview(folderPath: folderPath)
            let header = "子文件夹：\(result.directFolderCount) 个  |  直接文件：\(result.directFileCount) 个"
            statusText = "统计完成"
            phase = .showingReport(header: header, text: result.reportText)
            return
        }

        runningTask = Task { [weak self] in
            guard let self else { return }
            do {
                let completed = try await self.executeAction(self.rootAction, isPipelineStep: false)
                if !completed && self.executedBatches.isEmpty && self.logs.isEmpty {
                    self.onCloseWindow()
                    return
                }
                self.statusText = Task.isCancelled ? "已取消" : "全部任务已结束"
                if !Task.isCancelled {
                    self.progress = 1.0
                }
            } catch is CancellationError {
                self.appendLog("[已取消] 操作已被用户中止。")
                self.statusText = "操作已取消"
            } catch {
                self.appendLog("[错误] \(error.localizedDescription)")
                self.statusText = "执行出错"
            }
            self.phase = .finished
        }
    }

    public func cancelExecution() {
        statusText = "正在取消..."
        promptContinuation?.resume(returning: nil)
        promptContinuation = nil
        previewContinuation?.resume(returning: false)
        previewContinuation = nil
        runningTask?.cancel()
    }

    public func submitPrefixPrompt(_ value: String?) {
        phase = .running
        promptContinuation?.resume(returning: value)
        promptContinuation = nil
    }

    public func submitPasswordPrompt(_ value: String?) {
        phase = .running
        promptContinuation?.resume(returning: value)
        promptContinuation = nil
    }

    public func submitRenamePreview(confirmed: Bool) {
        phase = .running
        previewContinuation?.resume(returning: confirmed)
        previewContinuation = nil
    }

    public func undoExecutedBatches() {
        let undoable = executedBatches.filter { !$0.undone }
        guard !undoable.isEmpty else { return }

        appendLog("")
        appendLog("--- 开始撤销本次重命名 ---")
        var totalRestored = 0
        var totalSkipped = 0

        for idx in (0..<executedBatches.count).reversed() {
            if executedBatches[idx].undone { continue }
            let res = historyService.undoBatch(id: executedBatches[idx].id) { line in
                self.appendLog(line)
            }
            executedBatches[idx].undone = true
            totalRestored += res.restored
            totalSkipped += res.skipped
        }

        appendLog("撤销结束：已还原 \(totalRestored) 项，跳过 \(totalSkipped) 项。")
        onHistoryChanged()
    }

    public var hasUndoableBatches: Bool {
        executedBatches.contains { !$0.undone }
    }

    public func close() {
        cancelExecution()
        onCloseWindow()
    }

    private func executeAction(_ action: MenuAction, isPipelineStep: Bool) async throws -> Bool {
        try Task.checkCancellation()

        if !isPipelineStep {
            if case .failure(let err) = PathGuard.validateFolder(folderPath, allowProtectedRoot: action.kind == .listFolder) {
                throw err
            }
        }

        switch action.kind {
        case .listFolder:
            phase = .running
            let overview = ActionExecutor.buildFolderOverview(folderPath: folderPath)
            appendLog(overview.reportText)
            progress = 1.0
            return true

        case .addFolderPrefix, .renameFilesByFolder, .removePrefix:
            return try await runRenameAction(action)

        case .compressSubFolders:
            var runtimePwd: String?
            if action.usePassword {
                let stored = KeychainHelper.loadPassword(forActionId: action.id) ?? ""
                if stored.isEmpty && action.promptPasswordIfEmpty {
                    passwordInputText = ""
                    let folderName = URL(fileURLWithPath: folderPath).lastPathComponent
                    runtimePwd = await waitForPasswordInput(
                        prompt: "请输入用于加密压缩（\(folderName)）的密码（留空则不加密）："
                    )
                    if runtimePwd == nil {
                        appendLog("[取消] 用户取消了密码输入。")
                        return false
                    }
                }
            }

            phase = .running
            statusText = "正在执行：\(action.title)..."
            try await ActionExecutor.executeCompressSubFolders(
                config: config,
                action: action,
                folderPath: folderPath,
                runtimePassword: runtimePwd,
                log: { line in
                    Task { @MainActor in self.appendLog(line) }
                },
                progress: { current, total in
                    Task { @MainActor in self.updateProgress(current: current, total: total) }
                }
            )
            return true

        case .rotateVideos:
            phase = .running
            statusText = "正在执行：\(action.title)..."
            try await ActionExecutor.executeRotateVideos(
                config: config,
                action: action,
                folderPath: folderPath,
                log: { line in
                    Task { @MainActor in self.appendLog(line) }
                },
                progress: { current, total in
                    Task { @MainActor in self.updateProgress(current: current, total: total) }
                }
            )
            return true

        case .customScript:
            phase = .running
            statusText = "正在运行脚本：\(action.title)..."
            try await ActionExecutor.executeCustomScript(
                action: action,
                folderPath: folderPath,
                log: { line in
                    Task { @MainActor in self.appendLog(line) }
                }
            )
            progress = 1.0
            return true

        case .pipeline:
            phase = .running
            appendLog("=== 开始执行组合流水线：\(action.title)（共 \(action.stepActionIds.count) 步）===")
            for (index, stepId) in action.stepActionIds.enumerated() {
                try Task.checkCancellation()
                let stepNo = index + 1
                guard let stepAction = config.actions.first(where: { $0.id.caseInsensitiveCompare(stepId) == .orderedSame }) else {
                    appendLog("[警告] 第 \(stepNo) 步找不到动作 ID：\(stepId)，已跳过。")
                    continue
                }
                if stepAction.kind == .pipeline {
                    appendLog("[警告] 跳过嵌套流水线：\(stepAction.title)")
                    continue
                }

                appendLog("")
                appendLog("--- 步骤 \(stepNo)/\(action.stepActionIds.count)：\(stepAction.title) ---")
                let ok = try await executeAction(stepAction, isPipelineStep: true)
                if !ok {
                    appendLog("[中止] 步骤 \(stepNo) 已取消，组合流水线停止后续步骤。")
                    return false
                }
            }
            appendLog("=== 组合流水线全部执行完毕 ===")
            return true
        }
    }

    private func runRenameAction(_ action: MenuAction) async throws -> Bool {
        var runtimePrefix: String?
        if action.kind == .addFolderPrefix && action.promptForInput {
            prefixInputText = action.defaultPrefix
            let input = await waitForPrefixInput(
                prompt: "请输入要添加到所有子文件夹名称前面的前缀：",
                defaultValue: action.defaultPrefix,
                recentPrefixes: config.recentPrefixes
            )
            guard let prefix = input, !prefix.isEmpty else {
                appendLog("[取消] 未输入前缀，已取消操作。")
                return false
            }
            if PathGuard.containsInvalidFileNameChars(prefix) {
                appendLog("[错误] 前缀包含 macOS 非法文件名字符（如 / 或空字符）。")
                return false
            }
            runtimePrefix = prefix
            configService.recordRecentPrefix(&config, prefix: prefix)
        }

        phase = .running
        statusText = "正在扫描重命名目标..."

        let capturedPath = folderPath
        let capturedPrefix = runtimePrefix
        let plan = await Task.detached {
            ActionExecutor.buildRenamePlan(action: action, folderPath: capturedPath, runtimePrefix: capturedPrefix)
        }.value

        let runnableCount = plan.filter { !$0.skipped }.count
        if plan.isEmpty || runnableCount == 0 {
            for skipped in plan where skipped.skipped {
                appendLog("[跳过] \(skipped.oldName) (\(skipped.skipReason))")
            }
            appendLog("没有需要重命名的文件或文件夹。")
            progress = 1.0
            return true
        }

        if action.confirmBeforeRun {
            previewItems = plan
            let confirmed = await waitForRenamePreview(actionTitle: action.title)
            if !confirmed {
                appendLog("[取消] 用户取消了「\(action.title)」的重命名确认。")
                return false
            }
        } else {
            previewItems = plan
        }

        statusText = "正在执行重命名：\(action.title)..."
        let currentPlan = previewItems
        let batch = try ActionExecutor.executeRenamePlan(
            plan: currentPlan,
            actionTitle: action.title,
            targetDirectory: folderPath,
            historyService: historyService,
            log: { line in self.appendLog(line) },
            progress: { cur, tot in self.updateProgress(current: cur, total: tot) }
        )

        if let batch {
            executedBatches.append(batch)
            onHistoryChanged()
        }
        return true
    }

    private func waitForPrefixInput(prompt: String, defaultValue: String, recentPrefixes: [String]) async -> String? {
        await withCheckedContinuation { continuation in
            self.promptContinuation = continuation
            self.phase = .needsPrefixInput(prompt: prompt, defaultValue: defaultValue, recentPrefixes: recentPrefixes)
        }
    }

    private func waitForPasswordInput(prompt: String) async -> String? {
        await withCheckedContinuation { continuation in
            self.promptContinuation = continuation
            self.phase = .needsPasswordInput(prompt: prompt)
        }
    }

    private func waitForRenamePreview(actionTitle: String) async -> Bool {
        await withCheckedContinuation { continuation in
            self.previewContinuation = continuation
            self.phase = .needsRenamePreview(actionTitle: actionTitle)
        }
    }

    private func appendLog(_ line: String) {
        logs.append(line)
    }

    private func updateProgress(current: Int, total: Int) {
        guard total > 0 else {
            progress = 0
            return
        }
        let ratio = max(0.0, min(1.0, Double(current) / Double(total)))
        progress = ratio
        statusText = "进度：\(current) / \(total) (\(Int((ratio * 100).rounded()))%)"
    }
}

public struct RunTaskView: View {
    @ObservedObject var session: RunTaskSession
    @State private var showPlainPassword = false
    @State private var showUndoConfirm = false

    public init(session: RunTaskSession) {
        self.session = session
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("动作：\(session.rootAction.title)")
                    .font(.headline)
                Text("目录：\(session.folderPath)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)
            }

            Divider()

            switch session.phase {
            case .needsPrefixInput(let prompt, _, let recent):
                prefixPromptBody(prompt: prompt, recent: recent)
            case .needsPasswordInput(let prompt):
                passwordPromptBody(prompt: prompt)
            case .needsRenamePreview(let title):
                renamePreviewBody(title: title)
            case .showingReport(let header, let reportText):
                reportBody(header: header, reportText: reportText)
            case .preparing, .running, .finished:
                progressAndLogsBody
            }
        }
        .padding(16)
        .frame(minWidth: 740, minHeight: 500)
        .onAppear {
            session.start()
        }
        .alert("确认撤销", isPresented: $showUndoConfirm) {
            Button("取消", role: .cancel) {}
            Button("确定撤销", role: .destructive) {
                session.undoExecutedBatches()
            }
        } message: {
            let count = session.executedBatches.filter { !$0.undone }.reduce(0) { $0 + $1.records.count }
            Text("确定要撤销本次执行产生的 \(count) 条重命名记录吗？")
        }
    }

    private func prefixPromptBody(prompt: String, recent: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(prompt)
                .font(.body)

            HStack {
                TextField("请输入前缀", text: $session.prefixInputText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        session.submitPrefixPrompt(session.prefixInputText)
                    }

                if !recent.isEmpty {
                    Menu("历史前缀") {
                        ForEach(recent, id: \.self) { item in
                            Button(item) {
                                session.prefixInputText = item
                            }
                        }
                    }
                    .frame(width: 110)
                }
            }

            Spacer()

            HStack {
                Spacer()
                Button("取消") {
                    session.submitPrefixPrompt(nil)
                }
                .keyboardShortcut(.cancelAction)

                Button("继续") {
                    session.submitPrefixPrompt(session.prefixInputText)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func passwordPromptBody(prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(prompt)
                .font(.body)

            HStack {
                if showPlainPassword {
                    TextField("压缩密码（可留空）", text: $session.passwordInputText)
                        .textFieldStyle(.roundedBorder)
                } else {
                    SecureField("压缩密码（可留空）", text: $session.passwordInputText)
                        .textFieldStyle(.roundedBorder)
                }
                Toggle("显示密码", isOn: $showPlainPassword)
            }

            Spacer()

            HStack {
                Spacer()
                Button("取消") {
                    session.submitPasswordPrompt(nil)
                }
                .keyboardShortcut(.cancelAction)

                Button("开始压缩") {
                    session.submitPasswordPrompt(session.passwordInputText)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func renamePreviewBody(title: String) -> some View {
        let selectedCount = session.previewItems.filter { $0.selected && !$0.skipped }.count
        let skippedCount = session.previewItems.filter(\.skipped).count

        return VStack(alignment: .leading, spacing: 8) {
            Text("重命名预览确认（\(title)）：将重命名 \(selectedCount) 项，跳过 \(skippedCount) 项")
                .font(.subheadline.bold())

            HStack(spacing: 8) {
                Text("执行").frame(width: 40, alignment: .center)
                Text("类型").frame(width: 52, alignment: .leading)
                Text("原名称").frame(width: 190, alignment: .leading)
                Text("新名称").frame(width: 190, alignment: .leading)
                Text("状态").frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.caption.bold())
            .foregroundColor(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Color(nsColor: .controlBackgroundColor))
            .cornerRadius(4)

            List {
                ForEach(Array(session.previewItems.enumerated()), id: \.element.id) { idx, item in
                    HStack(spacing: 8) {
                        Toggle("", isOn: Binding(
                            get: { session.previewItems[idx].selected },
                            set: { val in
                                if !session.previewItems[idx].skipped {
                                    session.previewItems[idx].selected = val
                                }
                            }
                        ))
                        .labelsHidden()
                        .disabled(item.skipped)
                        .frame(width: 40, alignment: .center)

                        Text(item.isDirectory ? "文件夹" : "文件")
                            .frame(width: 52, alignment: .leading)
                            .foregroundColor(item.skipped ? .secondary : .primary)

                        Text(item.oldName)
                            .frame(width: 190, alignment: .leading)
                            .lineLimit(1)
                            .foregroundColor(item.skipped ? .secondary : .primary)

                        Text(item.skipped ? "-" : item.newName)
                            .frame(width: 190, alignment: .leading)
                            .lineLimit(1)
                            .foregroundColor(item.skipped ? .secondary : .primary)

                        Text(item.skipped ? "跳过：\(item.skipReason)" : "待重命名")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .lineLimit(1)
                            .foregroundColor(item.skipped ? .secondary : .green)
                    }
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))

            HStack {
                Button("全选可改项") {
                    for i in session.previewItems.indices where !session.previewItems[i].skipped {
                        session.previewItems[i].selected = true
                    }
                }
                Button("全部取消") {
                    for i in session.previewItems.indices where !session.previewItems[i].skipped {
                        session.previewItems[i].selected = false
                    }
                }
                Spacer()
                Button("取消") {
                    session.submitRenamePreview(confirmed: false)
                }
                .keyboardShortcut(.cancelAction)

                Button("确认执行重命名") {
                    session.submitRenamePreview(confirmed: true)
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedCount == 0)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func reportBody(header: String, reportText: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(header)
                .font(.subheadline.bold())

            ScrollView([.vertical, .horizontal]) {
                Text(reportText)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.gray.opacity(0.25), lineWidth: 1)
            )

            HStack {
                Spacer()
                Button("复制全部") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(reportText, forType: .string)
                    session.statusText = "已复制到剪贴板"
                }
                Button("关闭") {
                    session.close()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var progressAndLogsBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(session.statusText)
                    .font(.subheadline)
                Spacer()
                Text("\(Int((session.progress * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.secondary)
            }

            ProgressView(value: session.progress, total: 1.0)
                .progressViewStyle(.linear)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(session.logs.enumerated()), id: \.offset) { idx, line in
                            Text(line)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(idx)
                        }
                    }
                    .padding(8)
                }
                .background(Color(nsColor: .textBackgroundColor))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.gray.opacity(0.25), lineWidth: 1)
                )
                .onChange(of: session.logs.count) { count in
                    if count > 0 {
                        proxy.scrollTo(count - 1, anchor: .bottom)
                    }
                }
            }

            HStack {
                Spacer()
                Button("撤销本次重命名") {
                    showUndoConfirm = true
                }
                .disabled(session.phase != .finished || !session.hasUndoableBatches)

                if session.phase == .running || session.phase == .preparing {
                    Button("停止取消") {
                        session.cancelExecution()
                    }
                }

                Button("关闭") {
                    session.close()
                }
                .buttonStyle(.borderedProminent)
                .disabled(session.phase != .finished)
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}
