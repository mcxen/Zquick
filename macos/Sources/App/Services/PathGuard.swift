import Foundation

public enum PathGuard {
    public static func normalizeFolderPath(_ rawPath: String) -> String {
        var cleaned = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("\"") && cleaned.hasSuffix("\"") && cleaned.count >= 2 {
            cleaned = String(cleaned.dropFirst().dropLast())
        }
        if cleaned.hasPrefix("file://"), let url = URL(string: cleaned) {
            cleaned = url.path
        }
        if cleaned.isEmpty {
            return ""
        }
        return URL(fileURLWithPath: cleaned).standardized.path
    }

    public static func isProtectedRoot(_ folderPath: String) -> Bool {
        let normalized = normalizeFolderPath(folderPath)
        guard !normalized.isEmpty else { return false }

        let homePath = URL(fileURLWithPath: SharedPaths.realHomeDirectory.path).standardized.path
        let protectedPaths: Set<String> = [
            "/",
            "/System",
            "/Applications",
            "/Users",
            "/Volumes",
            homePath
        ]
        return protectedPaths.contains(normalized)
    }

    public static func validateFolder(_ folderPath: String, allowProtectedRoot: Bool) -> Result<String, PathValidationError> {
        let normalized = normalizeFolderPath(folderPath)
        if normalized.isEmpty {
            return .failure(.emptyPath)
        }

        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: normalized, isDirectory: &isDir), isDir.boolValue else {
            return .failure(.notFound(normalized))
        }

        if !allowProtectedRoot && isProtectedRoot(normalized) {
            return .failure(.protectedRoot(normalized))
        }

        return .success(normalized)
    }

    public static func containsInvalidFileNameChars(_ name: String) -> Bool {
        if name.isEmpty || name == "." || name == ".." {
            return true
        }
        return name.contains("/") || name.contains("\0")
    }
}

public enum PathValidationError: LocalizedError {
    case emptyPath
    case notFound(String)
    case protectedRoot(String)

    public var errorDescription: String? {
        switch self {
        case .emptyPath:
            return "未提供目标文件夹路径。"
        case .notFound(let path):
            return "目标文件夹不存在：\(path)"
        case .protectedRoot(let path):
            return "安全保护：禁止直接在系统或用户根目录（\(path)）执行批量重命名、压缩或清理操作。"
        }
    }
}
