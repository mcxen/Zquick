import Darwin
import Foundation

public enum ActionKind: String, Codable, CaseIterable, Sendable {
    case listFolder
    case addFolderPrefix
    case renameFilesByFolder
    case removePrefix
    case compressSubFolders
    case rotateVideos
    case customScript
    case pipeline

    public var displayName: String {
        switch self {
        case .listFolder: return "目录概览"
        case .addFolderPrefix: return "文件夹加前缀"
        case .renameFilesByFolder: return "按文件夹名重命名"
        case .removePrefix: return "递归移除前缀"
        case .compressSubFolders: return "批量 7z/ZIP 压缩"
        case .rotateVideos: return "视频无损旋转"
        case .customScript: return "自定义脚本"
        case .pipeline: return "组合流水线"
        }
    }
}

public enum RenameScope: String, Codable, CaseIterable, Sendable {
    case currentFolder
    case subFolders
}

public enum VideoRotationMethod: String, Codable, CaseIterable, Sendable {
    case metadata
    case displayRotation
}

public struct MenuAction: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var enabled: Bool
    public var separatorBefore: Bool
    public var kind: ActionKind
    public var confirmBeforeRun: Bool

    // 前缀与重命名参数
    public var defaultPrefix: String
    public var promptForInput: Bool
    public var removePrefixes: [String]
    public var renameScope: RenameScope
    public var groupByExtension: Bool
    public var singleFileNoNumber: Bool
    public var numberSeparator: String
    public var padDigits: Int
    public var skipHiddenAndSystem: Bool
    public var recursive: Bool

    // 压缩参数
    public var includeRootFolder: Bool
    public var deleteSourceAfterSuccess: Bool
    public var moveDeletedToRecycleBin: Bool
    public var usePassword: Bool
    public var promptPasswordIfEmpty: Bool
    public var archiveFormat: String

    // 视频旋转参数
    public var rotationAngle: Int
    public var videoExtensions: String
    public var outputSubFolder: String
    public var rotationMethod: VideoRotationMethod

    // 自定义脚本参数
    public var scriptPath: String
    public var scriptArguments: String
    public var showTerminalWindow: Bool

    // 组合流水线步骤 ID
    public var stepActionIds: [String]

    public init(
        id: String = "custom-" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(6)).lowercased(),
        title: String = "新菜单动作",
        enabled: Bool = true,
        separatorBefore: Bool = false,
        kind: ActionKind = .renameFilesByFolder,
        confirmBeforeRun: Bool = true,
        defaultPrefix: String = "",
        promptForInput: Bool = true,
        removePrefixes: [String] = [],
        renameScope: RenameScope = .currentFolder,
        groupByExtension: Bool = true,
        singleFileNoNumber: Bool = true,
        numberSeparator: String = "_",
        padDigits: Int = 2,
        skipHiddenAndSystem: Bool = true,
        recursive: Bool = true,
        includeRootFolder: Bool = true,
        deleteSourceAfterSuccess: Bool = false,
        moveDeletedToRecycleBin: Bool = true,
        usePassword: Bool = false,
        promptPasswordIfEmpty: Bool = true,
        archiveFormat: String = "zip",
        rotationAngle: Int = 90,
        videoExtensions: String = ".mp4;.mov;.mkv",
        outputSubFolder: String = "newfiles",
        rotationMethod: VideoRotationMethod = .metadata,
        scriptPath: String = "",
        scriptArguments: String = "",
        showTerminalWindow: Bool = false,
        stepActionIds: [String] = []
    ) {
        self.id = id
        self.title = title
        self.enabled = enabled
        self.separatorBefore = separatorBefore
        self.kind = kind
        self.confirmBeforeRun = confirmBeforeRun
        self.defaultPrefix = defaultPrefix
        self.promptForInput = promptForInput
        self.removePrefixes = removePrefixes
        self.renameScope = renameScope
        self.groupByExtension = groupByExtension
        self.singleFileNoNumber = singleFileNoNumber
        self.numberSeparator = numberSeparator
        self.padDigits = padDigits
        self.skipHiddenAndSystem = skipHiddenAndSystem
        self.recursive = recursive
        self.includeRootFolder = includeRootFolder
        self.deleteSourceAfterSuccess = deleteSourceAfterSuccess
        self.moveDeletedToRecycleBin = moveDeletedToRecycleBin
        self.usePassword = usePassword
        self.promptPasswordIfEmpty = promptPasswordIfEmpty
        self.archiveFormat = archiveFormat
        self.rotationAngle = rotationAngle
        self.videoExtensions = videoExtensions
        self.outputSubFolder = outputSubFolder
        self.rotationMethod = rotationMethod
        self.scriptPath = scriptPath
        self.scriptArguments = scriptArguments
        self.showTerminalWindow = showTerminalWindow
        self.stepActionIds = stepActionIds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? "未命名动作"
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        separatorBefore = try c.decodeIfPresent(Bool.self, forKey: .separatorBefore) ?? false
        kind = try c.decodeIfPresent(ActionKind.self, forKey: .kind) ?? .renameFilesByFolder
        confirmBeforeRun = try c.decodeIfPresent(Bool.self, forKey: .confirmBeforeRun) ?? true

        defaultPrefix = try c.decodeIfPresent(String.self, forKey: .defaultPrefix) ?? ""
        promptForInput = try c.decodeIfPresent(Bool.self, forKey: .promptForInput) ?? true
        removePrefixes = try c.decodeIfPresent([String].self, forKey: .removePrefixes) ?? []
        renameScope = try c.decodeIfPresent(RenameScope.self, forKey: .renameScope) ?? .currentFolder
        groupByExtension = try c.decodeIfPresent(Bool.self, forKey: .groupByExtension) ?? true
        singleFileNoNumber = try c.decodeIfPresent(Bool.self, forKey: .singleFileNoNumber) ?? true
        numberSeparator = try c.decodeIfPresent(String.self, forKey: .numberSeparator) ?? "_"
        padDigits = try c.decodeIfPresent(Int.self, forKey: .padDigits) ?? 2
        skipHiddenAndSystem = try c.decodeIfPresent(Bool.self, forKey: .skipHiddenAndSystem) ?? true
        recursive = try c.decodeIfPresent(Bool.self, forKey: .recursive) ?? true

        includeRootFolder = try c.decodeIfPresent(Bool.self, forKey: .includeRootFolder) ?? true
        deleteSourceAfterSuccess = try c.decodeIfPresent(Bool.self, forKey: .deleteSourceAfterSuccess) ?? false
        moveDeletedToRecycleBin = try c.decodeIfPresent(Bool.self, forKey: .moveDeletedToRecycleBin) ?? true
        usePassword = try c.decodeIfPresent(Bool.self, forKey: .usePassword) ?? false
        promptPasswordIfEmpty = try c.decodeIfPresent(Bool.self, forKey: .promptPasswordIfEmpty) ?? true
        archiveFormat = try c.decodeIfPresent(String.self, forKey: .archiveFormat) ?? "zip"

        rotationAngle = try c.decodeIfPresent(Int.self, forKey: .rotationAngle) ?? 90
        videoExtensions = try c.decodeIfPresent(String.self, forKey: .videoExtensions) ?? ".mp4;.mov;.mkv"
        outputSubFolder = try c.decodeIfPresent(String.self, forKey: .outputSubFolder) ?? "newfiles"
        rotationMethod = try c.decodeIfPresent(VideoRotationMethod.self, forKey: .rotationMethod) ?? .metadata

        scriptPath = try c.decodeIfPresent(String.self, forKey: .scriptPath) ?? ""
        scriptArguments = try c.decodeIfPresent(String.self, forKey: .scriptArguments) ?? ""
        showTerminalWindow = try c.decodeIfPresent(Bool.self, forKey: .showTerminalWindow) ?? false

        stepActionIds = try c.decodeIfPresent([String].self, forKey: .stepActionIds) ?? []
    }

    public var summary: String {
        switch kind {
        case .listFolder:
            return "统计子目录/文件数量并生成目录树"
        case .addFolderPrefix:
            if promptForInput {
                return defaultPrefix.isEmpty ? "运行前弹窗输入前缀" : "弹窗输入前缀 (默认: \(defaultPrefix))"
            }
            return "固定前缀: \(defaultPrefix)"
        case .renameFilesByFolder:
            let scopeText = renameScope == .currentFolder ? "当前目录子文件" : "各子目录内文件"
            let groupText = groupByExtension ? "按扩展名分组" : "统一编号"
            let singleText = singleFileNoNumber ? "单文件不编号" : "总是编号"
            return "\(scopeText) | \(groupText) | \(singleText) | 补零\(padDigits)位"
        case .removePrefix:
            let preview = removePrefixes.prefix(2).joined(separator: ", ") + (removePrefixes.count > 2 ? "..." : "")
            return "移除 \(removePrefixes.count) 条前缀 (\(preview)) | \(recursive ? "递归子目录" : "仅当前层级")"
        case .compressSubFolders:
            let rootText = includeRootFolder ? "含外层目录" : "平铺内容"
            let pwdText = usePassword ? "AES256加密" : "无密码"
            let cleanText = deleteSourceAfterSuccess
                ? (moveDeletedToRecycleBin ? "成功后移入废纸篓" : "成功后永久删除")
                : "保留源目录"
            return "格式:\(archiveFormat) | \(rootText) | \(pwdText) | \(cleanText)"
        case .rotateVideos:
            return "顺时针旋转 \(rotationAngle)° | 扩展名:\(videoExtensions) | 输出至 \(outputSubFolder)/ | \(rotationMethod == .metadata ? "Metadata模式" : "DisplayRotation模式")"
        case .customScript:
            let trimmed = scriptPath.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "未配置脚本路径" : "脚本: \(URL(fileURLWithPath: trimmed).lastPathComponent)"
        case .pipeline:
            return "串联 \(stepActionIds.count) 个动作: \(stepActionIds.joined(separator: " -> "))"
        }
    }
}

public struct AppConfig: Codable, Equatable, Sendable {
    public var rootMenuTitle: String
    public var sevenZipPath: String
    public var ffmpegPath: String
    public var confirmRenameByDefault: Bool
    public var recentPrefixes: [String]
    public var actions: [MenuAction]

    public init(
        rootMenuTitle: String = "Zquick",
        sevenZipPath: String = "",
        ffmpegPath: String = "",
        confirmRenameByDefault: Bool = true,
        recentPrefixes: [String] = [],
        actions: [MenuAction] = []
    ) {
        self.rootMenuTitle = rootMenuTitle
        self.sevenZipPath = sevenZipPath
        self.ffmpegPath = ffmpegPath
        self.confirmRenameByDefault = confirmRenameByDefault
        self.recentPrefixes = recentPrefixes
        self.actions = actions
    }
}

public enum DefaultConfigFactory {
    public static func createDefault() -> AppConfig {
        AppConfig(
            rootMenuTitle: "Zquick",
            sevenZipPath: "",
            ffmpegPath: "",
            confirmRenameByDefault: true,
            recentPrefixes: [],
            actions: [
                MenuAction(
                    id: "list-folder",
                    title: "1. 目录结构概览",
                    enabled: true,
                    kind: .listFolder,
                    confirmBeforeRun: false
                ),
                MenuAction(
                    id: "add-folder-prefix",
                    title: "2. 子文件夹批量加前缀...",
                    enabled: true,
                    kind: .addFolderPrefix,
                    confirmBeforeRun: true,
                    promptForInput: true
                ),
                MenuAction(
                    id: "rename-current-files",
                    title: "3a. 用当前文件夹名重命名子文件",
                    enabled: true,
                    kind: .renameFilesByFolder,
                    confirmBeforeRun: true,
                    renameScope: .currentFolder,
                    groupByExtension: true,
                    singleFileNoNumber: true,
                    numberSeparator: "_",
                    padDigits: 2,
                    skipHiddenAndSystem: true
                ),
                MenuAction(
                    id: "rename-subfolders-files",
                    title: "3b. 各子文件夹内文件按文件夹名重命名",
                    enabled: true,
                    kind: .renameFilesByFolder,
                    confirmBeforeRun: true,
                    renameScope: .subFolders,
                    groupByExtension: false,
                    singleFileNoNumber: false,
                    numberSeparator: "_",
                    padDigits: 2,
                    skipHiddenAndSystem: true
                ),
                MenuAction(
                    id: "remove-prefix",
                    title: "清理指定前缀（可在设置自定义）",
                    enabled: true,
                    kind: .removePrefix,
                    confirmBeforeRun: true,
                    removePrefixes: ["[广告]_"],
                    skipHiddenAndSystem: true,
                    recursive: true
                ),
                MenuAction(
                    id: "compress-with-root-clean",
                    title: "4a. 批量压缩子文件夹(含外层+移入废纸篓)",
                    enabled: true,
                    separatorBefore: true,
                    kind: .compressSubFolders,
                    confirmBeforeRun: false,
                    includeRootFolder: true,
                    deleteSourceAfterSuccess: true,
                    moveDeletedToRecycleBin: true,
                    usePassword: false,
                    archiveFormat: "zip"
                ),
                MenuAction(
                    id: "compress-flat-clean",
                    title: "4b. 批量压缩子文件夹(平铺+移入废纸篓)",
                    enabled: true,
                    kind: .compressSubFolders,
                    confirmBeforeRun: false,
                    includeRootFolder: false,
                    deleteSourceAfterSuccess: true,
                    moveDeletedToRecycleBin: true,
                    usePassword: false,
                    archiveFormat: "zip"
                ),
                MenuAction(
                    id: "compress-pwd-keep",
                    title: "4c. 批量加密压缩子文件夹(AES256+保留源)",
                    enabled: true,
                    kind: .compressSubFolders,
                    confirmBeforeRun: false,
                    includeRootFolder: false,
                    deleteSourceAfterSuccess: false,
                    moveDeletedToRecycleBin: true,
                    usePassword: true,
                    promptPasswordIfEmpty: true,
                    archiveFormat: "zip"
                ),
                MenuAction(
                    id: "rotate-video-90",
                    title: "批量无损旋转视频 90°",
                    enabled: true,
                    separatorBefore: true,
                    kind: .rotateVideos,
                    confirmBeforeRun: false,
                    rotationAngle: 90,
                    videoExtensions: ".mp4;.mov;.mkv",
                    outputSubFolder: "newfiles",
                    rotationMethod: .metadata
                ),
                MenuAction(
                    id: "rotate-video-270",
                    title: "批量无损旋转视频 270°",
                    enabled: true,
                    kind: .rotateVideos,
                    confirmBeforeRun: false,
                    rotationAngle: 270,
                    videoExtensions: ".mp4;.mov;.mkv",
                    outputSubFolder: "newfiles",
                    rotationMethod: .metadata
                ),
                MenuAction(
                    id: "pipeline-organize",
                    title: "一键流水线 (去前缀→重命名→平铺压缩)",
                    enabled: false,
                    separatorBefore: true,
                    kind: .pipeline,
                    confirmBeforeRun: false,
                    stepActionIds: [
                        "remove-prefix",
                        "rename-subfolders-files",
                        "compress-flat-clean"
                    ]
                )
            ]
        )
    }
}

public struct MenuSnapshotItem: Codable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var separatorBefore: Bool

    public init(id: String, title: String, separatorBefore: Bool) {
        self.id = id
        self.title = title
        self.separatorBefore = separatorBefore
    }
}

public struct MenuSnapshot: Codable, Equatable, Sendable {
    public var rootMenuTitle: String
    public var items: [MenuSnapshotItem]

    public init(rootMenuTitle: String, items: [MenuSnapshotItem]) {
        self.rootMenuTitle = rootMenuTitle
        self.items = items
    }

    public static func fromConfig(_ config: AppConfig) -> MenuSnapshot {
        let title = config.rootMenuTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return MenuSnapshot(
            rootMenuTitle: title.isEmpty ? "Zquick" : title,
            items: config.actions.filter(\.enabled).map {
                MenuSnapshotItem(id: $0.id, title: $0.title, separatorBefore: $0.separatorBefore)
            }
        )
    }
}

public struct RenameRecord: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var oldPath: String
    public var newPath: String
    public var isDirectory: Bool

    public init(id: String = UUID().uuidString, oldPath: String, newPath: String, isDirectory: Bool) {
        self.id = id
        self.oldPath = oldPath
        self.newPath = newPath
        self.isDirectory = isDirectory
    }
}

public struct RenameBatch: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var createdAt: String
    public var actionTitle: String
    public var targetDirectory: String
    public var undone: Bool
    public var undoneAt: String
    public var records: [RenameRecord]

    public init(
        id: String = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)),
        createdAt: String? = nil,
        actionTitle: String,
        targetDirectory: String,
        undone: Bool = false,
        undoneAt: String = "",
        records: [RenameRecord] = []
    ) {
        self.id = id
        if let createdAt {
            self.createdAt = createdAt
        } else {
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd HH:mm:ss"
            self.createdAt = df.string(from: Date())
        }
        self.actionTitle = actionTitle
        self.targetDirectory = targetDirectory
        self.undone = undone
        self.undoneAt = undoneAt
        self.records = records
    }
}

public struct RenamePlanItem: Identifiable, Equatable, Sendable {
    public let id = UUID()
    public var oldPath: String
    public var newPath: String
    public var isDirectory: Bool
    public var selected: Bool
    public var skipped: Bool
    public var skipReason: String

    public init(
        oldPath: String,
        newPath: String,
        isDirectory: Bool,
        selected: Bool = true,
        skipped: Bool = false,
        skipReason: String = ""
    ) {
        self.oldPath = oldPath
        self.newPath = newPath
        self.isDirectory = isDirectory
        self.selected = selected
        self.skipped = skipped
        self.skipReason = skipReason
    }

    public var oldName: String { URL(fileURLWithPath: oldPath).lastPathComponent }
    public var newName: String { URL(fileURLWithPath: newPath).lastPathComponent }
    public var parentFolder: String { URL(fileURLWithPath: oldPath).deletingLastPathComponent().path }
}

public enum SharedPaths {
    public static var realHomeDirectory: URL {
        if let pw = getpwuid(getuid()), let dirPtr = pw.pointee.pw_dir {
            let path = String(cString: dirPtr)
            if !path.isEmpty {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    public static var appSupportDirectory: URL {
        realHomeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Application Support", isDirectory: true)
            .appendingPathComponent("Zquick", isDirectory: true)
    }

    public static var configURL: URL {
        appSupportDirectory.appendingPathComponent("config.json")
    }

    public static var menuSnapshotURL: URL {
        appSupportDirectory.appendingPathComponent("menu.json")
    }

    public static var historyURL: URL {
        appSupportDirectory.appendingPathComponent("history.json")
    }
}
