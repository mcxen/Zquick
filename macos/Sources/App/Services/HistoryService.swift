import Foundation

public final class HistoryService {
    private static let maxBatches = 50

    public let dataDirectory: URL
    public let historyFileURL: URL

    public init(dataDirectory: URL = SharedPaths.appSupportDirectory) {
        self.dataDirectory = dataDirectory
        self.historyFileURL = dataDirectory.appendingPathComponent("history.json")
    }

    public func loadAll() -> [RenameBatch] {
        guard FileManager.default.fileExists(atPath: historyFileURL.path),
              let data = try? Data(contentsOf: historyFileURL),
              let batches = try? JSONDecoder().decode([RenameBatch].self, from: data) else {
            return []
        }
        return batches
    }

    public func saveAll(_ batches: [RenameBatch]) throws {
        try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        let data = try encoder.encode(batches)
        let tempURL = historyFileURL.appendingPathExtension("tmp.\(UUID().uuidString)")
        try data.write(to: tempURL, options: .atomic)
        let fm = FileManager.default
        if fm.fileExists(atPath: historyFileURL.path) {
            _ = try? fm.replaceItemAt(historyFileURL, withItemAt: tempURL)
        } else {
            try fm.moveItem(at: tempURL, to: historyFileURL)
        }
        if fm.fileExists(atPath: tempURL.path) {
            try? fm.removeItem(at: tempURL)
        }
    }

    public func addBatch(_ batch: RenameBatch) {
        guard !batch.records.isEmpty else { return }
        var batches = loadAll()
        batches.insert(batch, at: 0)
        if batches.count > Self.maxBatches {
            batches = Array(batches.prefix(Self.maxBatches))
        }
        try? saveAll(batches)
    }

    public func clearHistory() {
        try? saveAll([])
    }

    public func undoBatch(id: String, log: (String) -> Void) -> (restored: Int, skipped: Int) {
        var batches = loadAll()
        guard let batchIndex = batches.firstIndex(where: { $0.id == id }) else {
            log("未找到批次 \(id)。")
            return (0, 0)
        }

        if batches[batchIndex].undone {
            log("该批次已经被撤销过。")
            return (0, 0)
        }

        let fm = FileManager.default
        var restored = 0
        var skipped = 0

        for record in batches[batchIndex].records.reversed() {
            do {
                let caseOnly = record.newPath.caseInsensitiveCompare(record.oldPath) == .orderedSame &&
                    record.newPath != record.oldPath

                guard fm.fileExists(atPath: record.newPath) else {
                    log("[跳过] \(record.isDirectory ? "目录" : "文件")已不存在：\(record.newPath)")
                    skipped += 1
                    continue
                }

                if !caseOnly && fm.fileExists(atPath: record.oldPath) {
                    log("[跳过] 原路径已被占用：\(record.oldPath)")
                    skipped += 1
                    continue
                }

                try Self.moveSafe(from: record.newPath, to: record.oldPath, caseOnly: caseOnly)
                let newName = URL(fileURLWithPath: record.newPath).lastPathComponent
                let oldName = URL(fileURLWithPath: record.oldPath).lastPathComponent
                log("[撤销] \(newName) -> \(oldName)")
                restored += 1
            } catch {
                log("[失败] \(record.newPath) : \(error.localizedDescription)")
                skipped += 1
            }
        }

        if restored > 0 || skipped == 0 {
            batches[batchIndex].undone = true
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd HH:mm:ss"
            batches[batchIndex].undoneAt = df.string(from: Date())
            try? saveAll(batches)
        }

        return (restored, skipped)
    }

    public static func moveSafe(from sourcePath: String, to destPath: String, caseOnly: Bool) throws {
        let fm = FileManager.default
        if !caseOnly {
            try fm.moveItem(atPath: sourcePath, toPath: destPath)
            return
        }

        let parentURL = URL(fileURLWithPath: sourcePath).deletingLastPathComponent()
        let tempPath = parentURL.appendingPathComponent(".zquick_tmp_\(UUID().uuidString)").path
        try fm.moveItem(atPath: sourcePath, toPath: tempPath)
        try fm.moveItem(atPath: tempPath, toPath: destPath)
    }
}
