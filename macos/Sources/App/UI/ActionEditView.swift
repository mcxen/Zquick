import Cocoa
import SwiftUI

public struct ActionEditView: View {
    @Environment(\.dismiss) private var dismiss

    private let isNew: Bool
    private let allActions: [MenuAction]
    private let onSave: (MenuAction) -> Void

    @State private var draft: MenuAction
    @State private var removePrefixesText: String
    @State private var archivePassword: String
    @State private var showPlainPassword: Bool = false
    @State private var validationError: String?

    public init(
        existingAction: MenuAction?,
        allActions: [MenuAction],
        defaultConfirm: Bool,
        onSave: @escaping (MenuAction) -> Void
    ) {
        self.isNew = existingAction == nil
        self.allActions = allActions
        self.onSave = onSave

        let initial = existingAction ?? MenuAction(confirmBeforeRun: defaultConfirm)
        _draft = State(initialValue: initial)
        _removePrefixesText = State(initialValue: initial.removePrefixes.joined(separator: "\n"))
        let savedPwd = existingAction.flatMap { KeychainHelper.loadPassword(forActionId: $0.id) } ?? ""
        _archivePassword = State(initialValue: savedPwd)
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(isNew ? "新增右键动作" : "编辑右键动作 - \(draft.title)")
                    .font(.headline)
                Spacer()
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 8)

            Form {
                Section("基本菜单信息") {
                    TextField("菜单显示名称", text: $draft.title)
                    HStack {
                        TextField("动作唯一 ID", text: $draft.id)
                            .disabled(!isNew)
                            .font(.system(.body, design: .monospaced))
                    }
                    Picker("动作类型", selection: $draft.kind) {
                        ForEach(ActionKind.allCases, id: \.self) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    Toggle("启用（显示在访达右键菜单中）", isOn: $draft.enabled)
                    Toggle("在此菜单项上方显示分割线", isOn: $draft.separatorBefore)
                    if isRenameKind(draft.kind) {
                        Toggle("重命名前弹窗预览并确认", isOn: $draft.confirmBeforeRun)
                    }
                }

                Section("动作专属参数") {
                    kindSpecificSection
                }
            }
            .formStyle(.grouped)

            if let err = validationError {
                Text(err)
                    .foregroundColor(.red)
                    .font(.callout)
                    .padding(.horizontal, 18)
                    .padding(.bottom, 4)
            }

            HStack {
                Spacer()
                Button("取消") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("确定保存") {
                    saveAction()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: 620, height: 600)
    }

    @ViewBuilder
    private var kindSpecificSection: some View {
        switch draft.kind {
        case .listFolder:
            Text("统计当前文件夹内的直接子文件夹数量、文件数量与总大小，并在弹窗中生成完整目录树，支持一键复制。")
                .foregroundColor(.secondary)

        case .addFolderPrefix:
            Toggle("执行前弹窗输入前缀（支持历史前缀选择）", isOn: $draft.promptForInput)
            TextField("默认 / 固定前缀", text: $draft.defaultPrefix)
            Toggle("跳过隐藏文件和系统目录", isOn: $draft.skipHiddenAndSystem)

        case .renameFilesByFolder:
            Picker("重命名范围", selection: $draft.renameScope) {
                Text("当前文件夹的直接子文件（用当前文件夹名命名）").tag(RenameScope.currentFolder)
                Text("所有子文件夹内的文件（用各自所属子文件夹名命名）").tag(RenameScope.subFolders)
            }
            TextField("序号分隔符", text: $draft.numberSeparator)
            Stepper("序号最小位数：\(draft.padDigits) 位", value: $draft.padDigits, in: 1...6)
            Toggle("按扩展名分别分组编号（例如视频与字幕分别命名）", isOn: $draft.groupByExtension)
            Toggle("某分组仅含 1 个文件时不加序号（直接 文件夹名.扩展名）", isOn: $draft.singleFileNoNumber)
            Toggle("跳过隐藏文件与 .DS_Store", isOn: $draft.skipHiddenAndSystem)

        case .removePrefix:
            VStack(alignment: .leading, spacing: 6) {
                Text("要移除的前缀列表（每行一个，不区分大小写）：")
                    .font(.callout)
                TextEditor(text: $removePrefixesText)
                    .font(.system(.body, design: .monospaced))
                    .frame(height: 110)
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(Color.gray.opacity(0.3), lineWidth: 1)
                    )
            }
            Toggle("递归处理所有子文件夹和深层文件", isOn: $draft.recursive)
            Toggle("跳过隐藏文件与 .DS_Store", isOn: $draft.skipHiddenAndSystem)

        case .compressSubFolders:
            Picker("压缩格式", selection: $draft.archiveFormat) {
                Text("zip").tag("zip")
                Text("7z").tag("7z")
            }
            Toggle("压缩包内保留子文件夹外层目录（不选则平铺内部文件）", isOn: $draft.includeRootFolder)
            Toggle("严格验证压缩成功后清理源文件夹", isOn: $draft.deleteSourceAfterSuccess)
            if draft.deleteSourceAfterSuccess {
                Toggle("清理时移入废纸篓（推荐，更安全）", isOn: $draft.moveDeletedToRecycleBin)
            }
            Toggle("启用密码加密（AES-256，需本机装有 7zz/7z）", isOn: $draft.usePassword)
            if draft.usePassword {
                HStack {
                    if showPlainPassword {
                        TextField("预设密码（存入 macOS Keychain，可留空）", text: $archivePassword)
                    } else {
                        SecureField("预设密码（存入 macOS Keychain，可留空）", text: $archivePassword)
                    }
                    Toggle("显示", isOn: $showPlainPassword)
                        .toggleStyle(.checkbox)
                }
                Toggle("若预设密码留空，运行前弹窗输入密码", isOn: $draft.promptPasswordIfEmpty)
            }

        case .rotateVideos:
            Picker("顺时针旋转角度", selection: $draft.rotationAngle) {
                Text("顺时针 90°").tag(90)
                Text("旋转 180°").tag(180)
                Text("顺时针 270°").tag(270)
            }
            TextField("匹配扩展名（分号分隔）", text: $draft.videoExtensions)
            TextField("输出子文件夹", text: $draft.outputSubFolder)
            Picker("FFmpeg 参数模式", selection: $draft.rotationMethod) {
                Text("Metadata 模式（兼容原脚本与旧版 FFmpeg）").tag(VideoRotationMethod.metadata)
                Text("DisplayRotation 模式（推荐 FFmpeg 5+/7+）").tag(VideoRotationMethod.displayRotation)
            }

        case .customScript:
            HStack {
                TextField("脚本路径（.sh / .zsh / .py / 可执行文件）", text: $draft.scriptPath)
                Button("浏览...") {
                    let panel = NSOpenPanel()
                    panel.title = "选择自定义脚本或程序"
                    panel.canChooseFiles = true
                    panel.canChooseDirectories = false
                    if panel.runModal() == .OK, let url = panel.url {
                        draft.scriptPath = url.path
                    }
                }
            }
            TextField("附加启动参数（可用 {dir} 代表目标目录）", text: $draft.scriptArguments)
            Toggle("在「终端.app」窗口中启动（适合交互式脚本）", isOn: $draft.showTerminalWindow)

        case .pipeline:
            pipelineEditor
        }
    }

    private var pipelineEditor: some View {
        let candidates = allActions.filter { $0.kind != .pipeline && $0.id != draft.id }
        return VStack(alignment: .leading, spacing: 8) {
            Text("勾选并调整串联步骤顺序（自上而下执行）：")
                .font(.callout)

            ForEach(candidates) { act in
                let isIncluded = draft.stepActionIds.contains(act.id)
                HStack {
                    Toggle(isOn: Binding(
                        get: { draft.stepActionIds.contains(act.id) },
                        set: { checked in
                            if checked {
                                if !draft.stepActionIds.contains(act.id) {
                                    draft.stepActionIds.append(act.id)
                                }
                            } else {
                                draft.stepActionIds.removeAll { $0 == act.id }
                            }
                        }
                    )) {
                        Text("\(act.title)  [\(act.id)]")
                    }
                    Spacer()
                    if isIncluded, let idx = draft.stepActionIds.firstIndex(of: act.id) {
                        Text("#\(idx + 1)")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.secondary)
                    }
                }
            }

            if !draft.stepActionIds.isEmpty {
                Divider()
                Text("当前执行顺序：")
                    .font(.caption.bold())
                    .foregroundColor(.secondary)
                ForEach(Array(draft.stepActionIds.enumerated()), id: \.offset) { idx, stepId in
                    HStack {
                        Text("\(idx + 1). \(candidates.first(where: { $0.id == stepId })?.title ?? stepId)")
                        Spacer()
                        Button("↑") {
                            moveStep(at: idx, delta: -1)
                        }
                        .disabled(idx == 0)
                        Button("↓") {
                            moveStep(at: idx, delta: 1)
                        }
                        .disabled(idx == draft.stepActionIds.count - 1)
                    }
                }
            }
        }
    }

    private func moveStep(at index: Int, delta: Int) {
        let target = index + delta
        guard target >= 0 && target < draft.stepActionIds.count else { return }
        let item = draft.stepActionIds.remove(at: index)
        draft.stepActionIds.insert(item, at: target)
    }

    private func isRenameKind(_ kind: ActionKind) -> Bool {
        kind == .addFolderPrefix || kind == .renameFilesByFolder || kind == .removePrefix
    }

    private func saveAction() {
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let id = draft.id.trimmingCharacters(in: .whitespacesAndNewlines)

        if title.isEmpty {
            validationError = "请填写菜单显示名称。"
            return
        }
        if id.isEmpty {
            validationError = "请填写动作唯一 ID。"
            return
        }
        if isNew && allActions.contains(where: { $0.id.caseInsensitiveCompare(id) == .orderedSame }) {
            validationError = "动作 ID「\(id)」已存在，请更换唯一 ID。"
            return
        }

        draft.title = title
        draft.id = id

        if draft.kind == .removePrefix {
            var unique = [String]()
            for rawLine in removePrefixesText.components(separatedBy: .newlines) {
                let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
                if !line.isEmpty && !unique.contains(where: { $0.caseInsensitiveCompare(line) == .orderedSame }) {
                    unique.append(line)
                }
            }
            draft.removePrefixes = unique
        }

        if draft.kind == .compressSubFolders {
            if draft.usePassword {
                KeychainHelper.savePassword(archivePassword, forActionId: draft.id)
            } else {
                KeychainHelper.deletePassword(forActionId: draft.id)
            }
        }

        if draft.kind == .customScript && draft.scriptPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            validationError = "请选择自定义脚本路径。"
            return
        }

        if draft.kind == .pipeline && draft.stepActionIds.isEmpty {
            validationError = "请至少勾选一个流水线步骤。"
            return
        }

        validationError = nil
        onSave(draft)
        dismiss()
    }
}
