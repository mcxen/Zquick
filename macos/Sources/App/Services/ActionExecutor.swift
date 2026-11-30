import Foundation

public struct FolderOverviewResult: Sendable {
    public var directFolderCount: Int
    public var directFileCount: Int
    public var directFilesTotalBytes: Int64
    public var reportText: String
}

public enum ActionExecutor {
    private static let maxTreeLines = 2000

    public static func buildFolderOverview(folderPath: String) -> FolderOverviewResult {
        let dirURL = URL(fileURLWithPath: folderPath, isDirectory: true)
        let directDirs = safeGetDirectories(in: dirURL, skipHiddenSystem: false)
        let directFiles = safeGetFiles(in: dirURL, skipHiddenSystem: false)
        let totalBytes = directFiles.reduce(Int64(0)) { $0 + safeFileSize($1) }

        var lines = [String]()
        lines.append("目标路径：\(dirURL.path)")
        lines.append("直接子文件夹：\(directDirs.count) 个")
        lines.append("直接子文件：\(directFiles.count) 个（合计 \(formatBytes(totalBytes))）")
        lines.append(String(repeating: "-", count: 60))
        lines.append(dirURL.lastPathComponent)

        var lineCount = 0
        var truncated = false
        appendTreeRecursive(dirURL, indent: "", lines: &lines, lineCount: &lineCount, truncated: &truncated)

        if truncated {
            lines.append("")
            lines.append("... 目录条目超过 \(maxTreeLines) 行，已截断显示。")
        }

        return FolderOverviewResult(
            directFolderCount: directDirs.count,
            directFileCount: directFiles.count,
            directFilesTotalBytes: totalBytes,
            reportText: lines.joined(separator: "\n")
        )
    }

    private static func appendTreeRecursive(
        _ current: URL,
        indent: String,
        lines: inout [String],
        lineCount: inout Int,
        truncated: inout Bool
    ) {
        if truncated { return }

        let dirs = safeGetDirectories(in: current, skipHiddenSystem: false)
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
        let files = safeGetFiles(in: current, skipHiddenSystem: false)
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }

        let totalEntries = dirs.count + files.count
        var idx = 0

        for sub in dirs {
            if lineCount >= maxTreeLines {
                truncated = true
                return
            }
            idx += 1
            let isLast = idx == totalEntries
            let branch = isLast ? "└── " : "├── "
            lines.append("\(indent)\(branch)[\(sub.lastPathComponent)]")
            lineCount += 1

            let childIndent = indent + (isLast ? "    " : "│   ")
            appendTreeRecursive(sub, indent: childIndent, lines: &lines, lineCount: &lineCount, truncated: &truncated)
        }

        for file in files {
            if lineCount >= maxTreeLines {
                truncated = true
                return
            }
            idx += 1
            let isLast = idx == totalEntries
            let branch = isLast ? "└── " : "├── "
            lines.append("\(indent)\(branch)\(file.lastPathComponent)")
            lineCount += 1
        }
    }

    public static func buildRenamePlan(action: MenuAction, folderPath: String, runtimePrefix: String?) -> [RenamePlanItem] {
        switch action.kind {
        case .addFolderPrefix:
            return buildAddPrefixPlan(action: action, folderPath: folderPath, runtimePrefix: runtimePrefix)
        case .renameFilesByFolder:
            return buildRenameFilesByFolderPlan(action: action, folderPath: folderPath)
        case .removePrefix:
            return buildRemovePrefixPlan(action: action, folderPath: folderPath)
        default:
            return []
        }
    }

    private static func buildAddPrefixPlan(action: MenuAction, folderPath: String, runtimePrefix: String?) -> [RenamePlanItem] {
        let prefix = runtimePrefix ?? action.defaultPrefix
        guard !prefix.isEmpty else { return [] }

        let folderURL = URL(fileURLWithPath: folderPath, isDirectory: true)
        let subDirs = safeGetDirectories(in: folderURL, skipHiddenSystem: action.skipHiddenAndSystem)
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }

        var reserved = Set(subDirs.map { $0.path.lowercased() })
        let fm = FileManager.default
        var plan = [RenamePlanItem]()

        for sub in subDirs {
            let oldName = sub.lastPathComponent
            let newName = prefix + oldName
            let newPath = folderURL.appendingPathComponent(newName).path

            if oldName.lowercased().hasPrefix(prefix.lowercased()) {
                plan.append(RenamePlanItem(
                    oldPath: sub.path,
                    newPath: sub.path,
                    isDirectory: true,
                    selected: false,
                    skipped: true,
                    skipReason: "已包含该前缀"
                ))
                continue
            }

            if PathGuard.containsInvalidFileNameChars(newName) {
                plan.append(RenamePlanItem(
                    oldPath: sub.path,
                    newPath: newPath,
                    isDirectory: true,
                    selected: false,
                    skipped: true,
                    skipReason: "新名称含非法字符"
                ))
                continue
            }

            if reserved.contains(newPath.lowercased()) || fm.fileExists(atPath: newPath) {
                plan.append(RenamePlanItem(
                    oldPath: sub.path,
                    newPath: newPath,
                    isDirectory: true,
                    selected: false,
                    skipped: true,
                    skipReason: "目标已存在"
                ))
                continue
            }

            reserved.insert(newPath.lowercased())
            plan.append(RenamePlanItem(
                oldPath: sub.path,
                newPath: newPath,
                isDirectory: true,
                selected: true
            ))
        }

        return plan
    }

    private static func buildRenameFilesByFolderPlan(action: MenuAction, folderPath: String) -> [RenamePlanItem] {
        let rootURL = URL(fileURLWithPath: folderPath, isDirectory: true)
        var targetDirs = [URL]()
        if action.renameScope == .currentFolder {
            targetDirs.append(rootURL)
        } else {
            let subs = safeGetDirectories(in: rootURL, skipHiddenSystem: action.skipHiddenAndSystem)
                .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
            targetDirs.append(contentsOf: subs)
        }

        let sep = action.numberSeparator
        let minPad = max(1, min(6, action.padDigits))
        let fm = FileManager.default
        var plan = [RenamePlanItem]()

        for targetDir in targetDirs {
            let baseName = targetDir.lastPathComponent
            let files = safeGetFiles(in: targetDir, skipHiddenSystem: action.skipHiddenAndSystem)
                .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
            if files.isEmpty { continue }

            var occupied = Set<String>()
            for f in files { occupied.insert(f.path.lowercased()) }
            for d in safeGetDirectories(in: targetDir, skipHiddenSystem: false) { occupied.insert(d.path.lowercased()) }

            let groups: [[URL]]
            if action.groupByExtension {
                let dict = Dictionary(grouping: files) { $0.pathExtension.lowercased() }
                groups = dict.keys.sorted().compactMap { dict[$0] }
            } else {
                groups = [files]
            }

            let escapedBase = NSRegularExpression.escapedPattern(for: baseName)
            let escapedSep = NSRegularExpression.escapedPattern(for: sep)
            let regex = try? NSRegularExpression(pattern: "^\(escapedBase)\(escapedSep)\\d+$", options: [.caseInsensitive])

            for groupItems in groups {
                if action.singleFileNoNumber && groupItems.count == 1 {
                    let file = groupItems[0]
                    let ext = file.pathExtension.isEmpty ? "" : ".\(file.pathExtension)"
                    let targetName = baseName + ext
                    let targetURL = targetDir.appendingPathComponent(targetName)

                    if file.lastPathComponent == targetName {
                        plan.append(RenamePlanItem(
                            oldPath: file.path,
                            newPath: targetURL.path,
                            isDirectory: false,
                            selected: false,
                            skipped: true,
                            skipReason: "已是目标名称"
                        ))
                        continue
                    }

                    let isCaseOnly = file.path.caseInsensitiveCompare(targetURL.path) == .orderedSame
                    if !isCaseOnly && (occupied.contains(targetURL.path.lowercased()) || fm.fileExists(atPath: targetURL.path)) {
                        plan.append(RenamePlanItem(
                            oldPath: file.path,
                            newPath: targetURL.path,
                            isDirectory: false,
                            selected: false,
                            skipped: true,
                            skipReason: "目标已存在"
                        ))
                        continue
                    }

                    occupied.insert(targetURL.path.lowercased())
                    plan.append(RenamePlanItem(
                        oldPath: file.path,
                        newPath: targetURL.path,
                        isDirectory: false,
                        selected: true
                    ))
                    continue
                }

                let padWidth = max(minPad, String(groupItems.count).count)
                var index = 1

                for file in groupItems {
                    let stem = file.deletingPathExtension().lastPathComponent
                    if let regex {
                        let range = NSRange(stem.startIndex..<stem.endIndex, in: stem)
                        if regex.firstMatch(in: stem, options: [], range: range) != nil {
                            plan.append(RenamePlanItem(
                                oldPath: file.path,
                                newPath: file.path,
                                isDirectory: false,
                                selected: false,
                                skipped: true,
                                skipReason: "已符合编号规则"
                            ))
                            continue
                        }
                    }

                    let ext = file.pathExtension.isEmpty ? "" : ".\(file.pathExtension)"
                    var candidatePath = ""
                    while true {
                        let numStr = String(format: "%0\(padWidth)d", index)
                        let targetName = "\(baseName)\(sep)\(numStr)\(ext)"
                        candidatePath = targetDir.appendingPathComponent(targetName).path
                        index += 1
                        if !occupied.contains(candidatePath.lowercased()) && !fm.fileExists(atPath: candidatePath) {
                            break
                        }
                    }

                    occupied.insert(candidatePath.lowercased())
                    plan.append(RenamePlanItem(
                        oldPath: file.path,
                        newPath: candidatePath,
                        isDirectory: false,
                        selected: true
                    ))
                }
            }
        }

        return plan
    }

    private static func buildRemovePrefixPlan(action: MenuAction, folderPath: String) -> [RenamePlanItem] {
        let prefixes = action.removePrefixes
            .filter { !$0.isEmpty }
            .sorted { $0.count > $1.count }
        guard !prefixes.isEmpty else { return [] }

        let rootURL = URL(fileURLWithPath: folderPath, isDirectory: true)
        let entries = walkEntriesSafe(root: rootURL, recursive: action.recursive, skipHiddenSystem: action.skipHiddenAndSystem)
            .sorted { $0.url.path.count > $1.url.path.count }

        var plannedTargets = Set<String>()
        let fm = FileManager.default
        var plan = [RenamePlanItem]()

        for entry in entries {
            let name = entry.url.lastPathComponent
            guard let matched = prefixes.first(where: { name.lowercased().hasPrefix($0.lowercased()) }) else {
                continue
            }

            let newName = String(name.dropFirst(matched.count))
            let parentURL = entry.url.deletingLastPathComponent()
            let targetPath = parentURL.appendingPathComponent(newName).path

            if newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                PathGuard.containsInvalidFileNameChars(newName) {
                plan.append(RenamePlanItem(
                    oldPath: entry.url.path,
                    newPath: targetPath,
                    isDirectory: entry.isDirectory,
                    selected: false,
                    skipped: true,
                    skipReason: "移除后名称为空或非法"
                ))
                continue
            }

            let isCaseOnly = entry.url.path.caseInsensitiveCompare(targetPath) == .orderedSame
            if !isCaseOnly && (plannedTargets.contains(targetPath.lowercased()) || fm.fileExists(atPath: targetPath)) {
                plan.append(RenamePlanItem(
                    oldPath: entry.url.path,
                    newPath: targetPath,
                    isDirectory: entry.isDirectory,
                    selected: false,
                    skipped: true,
                    skipReason: "目标已存在"
                ))
                continue
            }

            plannedTargets.insert(targetPath.lowercased())
            plan.append(RenamePlanItem(
                oldPath: entry.url.path,
                newPath: targetPath,
                isDirectory: entry.isDirectory,
                selected: true
            ))
        }

        return plan
    }

    private static func walkEntriesSafe(root: URL, recursive: Bool, skipHiddenSystem: Bool) -> [(url: URL, isDirectory: Bool)] {
        var results = [(url: URL, isDirectory: Bool)]()
        var stack = [root]

        while let current = stack.popLast() {
            for file in safeGetFiles(in: current, skipHiddenSystem: skipHiddenSystem) {
                results.append((file, false))
            }
            for sub in safeGetDirectories(in: current, skipHiddenSystem: skipHiddenSystem) {
                results.append((sub, true))
                if recursive {
                    stack.append(sub)
                }
            }
        }
        return results
    }

    public static func executeRenamePlan(
        plan: [RenamePlanItem],
        actionTitle: String,
        targetDirectory: String,
        historyService: HistoryService,
        log: (String) -> Void,
        progress: (Int, Int) -> Void
    ) throws -> RenameBatch? {
        for skipped in plan where skipped.skipped {
            log("[跳过] \(skipped.oldName) (\(skipped.skipReason))")
        }

        let runnable = plan.filter { $0.selected && !$0.skipped }
        let total = runnable.count
        var current = 0

        if total == 0 {
            log("没有需要执行重命名的项目。")
            progress(1, 1)
            return nil
        }

        let fm = FileManager.default
        var batch = RenameBatch(actionTitle: actionTitle, targetDirectory: targetDirectory)

        for item in runnable {
            try Task.checkCancellation()
            current += 1

            do {
                let caseOnly = item.oldPath.caseInsensitiveCompare(item.newPath) == .orderedSame &&
                    item.oldPath != item.newPath

                guard fm.fileExists(atPath: item.oldPath) else {
                    log("[跳过] \(item.isDirectory ? "目录" : "文件")已不存在：\(item.oldPath)")
                    progress(current, total)
                    continue
                }

                if !caseOnly && fm.fileExists(atPath: item.newPath) {
                    log("[跳过] 目标已存在：\(item.newPath)")
                    progress(current, total)
                    continue
                }

                try HistoryService.moveSafe(from: item.oldPath, to: item.newPath, caseOnly: caseOnly)
                batch.records.append(RenameRecord(
                    oldPath: item.oldPath,
                    newPath: item.newPath,
                    isDirectory: item.isDirectory
                ))
                log("[OK] \(item.oldName) -> \(item.newName)")
            } catch {
                log("[失败] \(item.oldName) -> \(item.newName) : \(error.localizedDescription)")
            }

            progress(current, total)
        }

        if !batch.records.isEmpty {
            historyService.addBatch(batch)
            log("完成：共重命名 \(batch.records.count) 项（已记录撤销历史）。")
            return batch
        }

        log("完成：未修改任何文件或目录。")
        return nil
    }

    public static func executeCompressSubFolders(
        config: AppConfig,
        action: MenuAction,
        folderPath: String,
        runtimePassword: String?,
        log: @escaping @Sendable (String) -> Void,
        progress: @escaping @Sendable (Int, Int) -> Void
    ) async throws {
        let rootURL = URL(fileURLWithPath: folderPath, isDirectory: true)
        let subDirs = safeGetDirectories(in: rootURL, skipHiddenSystem: true)
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }

        if subDirs.isEmpty {
            log("当前目录下没有可压缩的子文件夹。")
            progress(1, 1)
            return
        }

        var password = ""
        if action.usePassword {
            if let runtimePassword, !runtimePassword.isEmpty {
                password = runtimePassword
            } else if let stored = KeychainHelper.loadPassword(forActionId: action.id), !stored.isEmpty {
                password = stored
            }
        }

        let format = action.archiveFormat.lowercased() == "7z" ? "7z" : "zip"
        let sevenZip = ProcessRunner.resolveToolPath(
            configuredPath: config.sevenZipPath,
            candidates: [
                "/opt/homebrew/bin/7zz",
                "/opt/homebrew/bin/7z",
                "/usr/local/bin/7zz",
                "/usr/local/bin/7z",
                "7zz",
                "7z"
            ]
        )

        let useBuiltinZipFallback = (sevenZip == nil)
        if useBuiltinZipFallback {
            if format == "7z" || (action.usePassword && !password.isEmpty) {
                throw NSError(
                    domain: "Zquick",
                    code: 2,
                    userInfo: [NSLocalizedDescriptionKey: "未找到 7zz / 7z（.7z 格式或 AES-256 加密需要安装 7-Zip：请运行 brew install sevenzip，或在全局设置中指定路径）。"]
                )
            }
            log("未检测到 7zz / 7z，已自动使用系统自带 /usr/bin/zip 执行无密码打包。")
        } else if let sevenZip {
            log("使用 7-Zip：\(sevenZip)")
        }

        let pwdDesc = (action.usePassword && !password.isEmpty) ? "AES256 加密" : "不加密"
        let cleanDesc = action.deleteSourceAfterSuccess
            ? (action.moveDeletedToRecycleBin ? "成功后移入废纸篓" : "成功后永久删除")
            : "保留源目录"
        log("压缩模式：.\(format) | \(action.includeRootFolder ? "包含外层文件夹" : "平铺内容") | \(pwdDesc) | \(cleanDesc)")

        let total = subDirs.count
        var current = 0
        var successCount = 0
        var failCount = 0
        let fm = FileManager.default

        for sub in subDirs {
            try Task.checkCancellation()
            current += 1

            let subName = sub.lastPathComponent
            let archiveName = "\(subName).\(format)"
            let archivePath = rootURL.appendingPathComponent(archiveName).path

            let exitCode: Int32
            if let sevenZip {
                let sourcePattern = action.includeRootFolder ? "\(subName)/" : "./\(subName)/*"
                // 平铺内容模式下为了确保包含隐藏文件并去掉子目录层级，将工作目录切换至子文件夹内部输出到上级
                let workDir = action.includeRootFolder ? folderPath : sub.path
                let outputArg = action.includeRootFolder ? archiveName : "../\(archiveName)"
                let targetArg = action.includeRootFolder ? subName : "."

                var args = ["a", "-t\(format)", "-sccUTF-8", "-y"]
                var displayArgs = args

                if action.usePassword && !password.isEmpty {
                    args.append("-p\(password)")
                    displayArgs.append("-p***")
                    if format == "zip" {
                        args.append("-mem=AES256")
                        displayArgs.append("-mem=AES256")
                    } else {
                        args.append("-mhe=on")
                        displayArgs.append("-mhe=on")
                    }
                }
                args.append(outputArg)
                args.append(targetArg)
                displayArgs.append(outputArg)
                displayArgs.append(targetArg)

                _ = sourcePattern
                log("[\(current)/\(total)] 正在压缩：\(subName) -> \(archiveName)")
                log("    命令：\(URL(fileURLWithPath: sevenZip).lastPathComponent) \(displayArgs.joined(separator: " "))")

                exitCode = try await ProcessRunner.runAsync(
                    executablePath: sevenZip,
                    arguments: args,
                    workingDirectory: workDir,
                    onOutput: { line in log("    \(line)") }
                )
            } else {
                // 系统 /usr/bin/zip 回退（非空子文件夹）
                let workDir = action.includeRootFolder ? folderPath : sub.path
                let outputArg = action.includeRootFolder ? archiveName : "../\(archiveName)"
                let targetArg = action.includeRootFolder ? subName : "."
                let args = ["-r", "-q", outputArg, targetArg]

                log("[\(current)/\(total)] 正在压缩：\(subName) -> \(archiveName)")
                exitCode = try await ProcessRunner.runAsync(
                    executablePath: "/usr/bin/zip",
                    arguments: args,
                    workingDirectory: workDir,
                    onOutput: { line in log("    \(line)") }
                )
            }

            if exitCode == 0 && fm.fileExists(atPath: archivePath) {
                successCount += 1
                log("[OK] 压缩成功：\(archiveName)")

                if action.deleteSourceAfterSuccess {
                    do {
                        if action.moveDeletedToRecycleBin {
                            try fm.trashItem(at: sub, resultingItemURL: nil)
                            log("    已移入废纸篓：\(subName)")
                        } else {
                            try fm.removeItem(at: sub)
                            log("    已永久删除源目录：\(subName)")
                        }
                    } catch {
                        log("    [警告] 压缩成功但清理源目录失败：\(error.localizedDescription)")
                    }
                }
            } else {
                failCount += 1
                log("[失败] \(subName) 压缩失败（退出码 \(exitCode)），已保留源文件夹防止数据丢失。")
            }

            progress(current, total)
        }

        log("压缩全部结束：成功 \(successCount) 个，失败 \(failCount) 个。")
    }

    public static func executeRotateVideos(
        config: AppConfig,
        action: MenuAction,
        folderPath: String,
        log: @escaping @Sendable (String) -> Void,
        progress: @escaping @Sendable (Int, Int) -> Void
    ) async throws {
        guard let ffmpeg = ProcessRunner.resolveToolPath(
            configuredPath: config.ffmpegPath,
            candidates: [
                "/opt/homebrew/bin/ffmpeg",
                "/usr/local/bin/ffmpeg",
                "ffmpeg"
            ]
        ) else {
            throw NSError(
                domain: "Zquick",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "未找到 ffmpeg。请通过 brew install ffmpeg 安装或在【全局设置】中配置路径。"]
            )
        }

        let rawExts = action.videoExtensions
            .components(separatedBy: CharacterSet(charactersIn: ";, |"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
            .map { $0.hasPrefix(".") ? String($0.dropFirst()) : $0 }

        let extSet = Set(rawExts.isEmpty ? ["mp4"] : rawExts)
        let rootURL = URL(fileURLWithPath: folderPath, isDirectory: true)
        let videoFiles = safeGetFiles(in: rootURL, skipHiddenSystem: true)
            .filter { extSet.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }

        if videoFiles.isEmpty {
            log("当前目录下未找到匹配的视频文件（扩展名：\(extSet.sorted().joined(separator: ", "))）。")
            progress(1, 1)
            return
        }

        var outputSub = action.outputSubFolder.trimmingCharacters(in: CharacterSet(charactersIn: "/\\ "))
        if outputSub.isEmpty || PathGuard.containsInvalidFileNameChars(outputSub) {
            outputSub = "newfiles"
        }
        let outputDir = rootURL.appendingPathComponent(outputSub, isDirectory: true)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let angle = [90, 180, 270].contains(action.rotationAngle) ? action.rotationAngle : 90
        let total = videoFiles.count
        var current = 0
        var successCount = 0
        var failCount = 0
        let fm = FileManager.default

        log("使用 FFmpeg：\(ffmpeg)")
        log("输出目录：\(outputDir.path) | 旋转角度：\(angle)° | 模式：\(action.rotationMethod.rawValue)")

        for video in videoFiles {
            try Task.checkCancellation()
            current += 1

            let outputURL = outputDir.appendingPathComponent(video.lastPathComponent)
            let args: [String]
            if action.rotationMethod == .displayRotation {
                args = ["-y", "-display_rotation:v:0", "\(-angle)", "-i", video.path, "-c", "copy", outputURL.path]
            } else {
                args = ["-y", "-i", video.path, "-c", "copy", "-metadata:s:v:0", "rotate=\(angle)", outputURL.path]
            }

            log("[\(current)/\(total)] 处理视频：\(video.lastPathComponent)")

            let exitCode = try await ProcessRunner.runAsync(
                executablePath: ffmpeg,
                arguments: args,
                workingDirectory: folderPath,
                onOutput: { line in
                    let lower = line.lowercased()
                    if lower.contains("error") || lower.contains("invalid") || lower.contains("output #0") {
                        log("    \(line)")
                    }
                }
            )

            if exitCode == 0 && fm.fileExists(atPath: outputURL.path) {
                successCount += 1
                log("[OK] 已输出：\(outputSub)/\(video.lastPathComponent)")
            } else {
                failCount += 1
                log("[失败] \(video.lastPathComponent) 退出码 \(exitCode)")
            }

            progress(current, total)
        }

        log("视频旋转完成：成功 \(successCount) 个，失败 \(failCount) 个。")
    }

    public static func executeCustomScript(
        action: MenuAction,
        folderPath: String,
        log: @escaping @Sendable (String) -> Void
    ) async throws {
        let scriptPath = NSString(string: action.scriptPath.trimmingCharacters(in: .whitespacesAndNewlines)).expandingTildeInPath
        guard !scriptPath.isEmpty, FileManager.default.fileExists(atPath: scriptPath) else {
            throw NSError(
                domain: "Zquick",
                code: 4,
                userInfo: [NSLocalizedDescriptionKey: "自定义脚本不存在：\(action.scriptPath)"]
            )
        }

        let extraArgs = action.scriptArguments.replacingOccurrences(of: "{dir}", with: folderPath)
        let ext = URL(fileURLWithPath: scriptPath).pathExtension.lowercased()

        log("执行脚本：\(scriptPath)")
        if !extraArgs.isEmpty {
            log("附加参数：\(extraArgs)")
        }

        if action.showTerminalWindow {
            let quotedDir = shellQuote(folderPath)
            let quotedScript = shellQuote(scriptPath)
            let cmd = extraArgs.isEmpty
                ? "cd \(quotedDir) && \(quotedScript)"
                : "cd \(quotedDir) && \(quotedScript) \(extraArgs)"
            let escapedAppleScript = cmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            let exitCode = try await ProcessRunner.runAsync(
                executablePath: "/usr/bin/osascript",
                arguments: [
                    "-e", "tell application \"Terminal\" to activate",
                    "-e", "tell application \"Terminal\" to do script \"\(escapedAppleScript)\""
                ],
                workingDirectory: folderPath,
                onOutput: log
            )
            log(exitCode == 0 ? "已在终端窗口启动脚本。" : "[警告] 启动终端返回退出码：\(exitCode)")
            return
        }

        let execPath: String
        let args: [String]
        if ext == "sh" || ext == "zsh" || ext == "command" {
            execPath = ext == "zsh" ? "/bin/zsh" : "/bin/bash"
            let quotedScript = shellQuote(scriptPath)
            let fullCmd = extraArgs.isEmpty ? "\(quotedScript)" : "\(quotedScript) \(extraArgs)"
            args = ["-c", fullCmd]
        } else if ext == "py" {
            execPath = "/usr/bin/env"
            args = ["python3", scriptPath] + splitSimpleArgs(extraArgs)
        } else {
            execPath = scriptPath
            args = splitSimpleArgs(extraArgs)
        }

        let exitCode = try await ProcessRunner.runAsync(
            executablePath: execPath,
            arguments: args,
            workingDirectory: folderPath,
            onOutput: log
        )
        log(exitCode == 0 ? "脚本执行完成（退出码 0）。" : "[警告] 脚本已结束，退出码：\(exitCode)")
    }

    private static func shellQuote(_ value: String) -> String {
        return "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }

    private static func splitSimpleArgs(_ raw: String) -> [String] {
        return raw.split(separator: " ").map(String.init).filter { !$0.isEmpty }
    }

    private static func safeGetDirectories(in dirURL: URL, skipHiddenSystem: Bool) -> [URL] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey, .isSymbolicLinkKey],
            options: skipHiddenSystem ? [.skipsHiddenFiles] : []
        ) else {
            return []
        }
        return urls.filter { url in
            let vals = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            // 注意：macOS 上 .app 等 Bundle 也是目录但一般作为文件包对待，不过在文件夹整理时仅把普通文件夹当作文件夹
            return vals?.isDirectory == true && vals?.isPackage != true
        }
    }

    private static func safeGetFiles(in dirURL: URL, skipHiddenSystem: Bool) -> [URL] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isHiddenKey],
            options: skipHiddenSystem ? [.skipsHiddenFiles] : []
        ) else {
            return []
        }
        return urls.filter { url in
            let name = url.lastPathComponent
            if skipHiddenSystem && (name == ".DS_Store" || name.hasPrefix("._")) {
                return false
            }
            let vals = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
            return vals?.isDirectory != true || vals?.isPackage == true
        }
    }

    private static func safeFileSize(_ url: URL) -> Int64 {
        let vals = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(vals?.fileSize ?? 0)
    }

    private static func formatBytes(_ bytes: Int64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(bytes)
        var idx = 0
        while value >= 1024 && idx < units.count - 1 {
            value /= 1024
            idx += 1
        }
        return String(format: "%.2f %@", value, units[idx])
    }
}
