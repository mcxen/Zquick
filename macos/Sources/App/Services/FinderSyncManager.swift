import Cocoa
import CoreServices
import Foundation

public struct ExtensionStatus: Equatable {
    public var isRegistered: Bool
    public var isEnabled: Bool
    public var registeredPath: String
    public var matchesCurrentApp: Bool
    public var rawSummary: String

    public init(
        isRegistered: Bool = false,
        isEnabled: Bool = false,
        registeredPath: String = "",
        matchesCurrentApp: Bool = false,
        rawSummary: String = ""
    ) {
        self.isRegistered = isRegistered
        self.isEnabled = isEnabled
        self.registeredPath = registeredPath
        self.matchesCurrentApp = matchesCurrentApp
        self.rawSummary = rawSummary
    }
}

public enum FinderSyncManager {
    public static let extensionBundleId = "com.mcxen.zquick.FinderSync"

    public static func currentAppexURL() -> URL? {
        guard let plugInsURL = Bundle.main.builtInPlugInsURL else {
            return nil
        }
        let appex = plugInsURL.appendingPathComponent("ZquickFinderSync.appex")
        return FileManager.default.fileExists(atPath: appex.path) ? appex : nil
    }

    public static func registerMainAppWithLaunchServices() {
        let bundleURL = Bundle.main.bundleURL
        if bundleURL.pathExtension == "app" {
            LSRegisterURL(bundleURL as CFURL, true)
        }
    }

    public static func getStatus() -> ExtensionStatus {
        let output = runPluginkit(["-m", "-v", "-i", extensionBundleId])
        let lines = output.stdout
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.contains(extensionBundleId) }

        guard let line = lines.first else {
            return ExtensionStatus(
                isRegistered: false,
                isEnabled: false,
                registeredPath: "",
                matchesCurrentApp: false,
                rawSummary: "未在系统扩展列表注册"
            )
        }

        let isEnabled = line.hasPrefix("+")
        var regPath = ""
        let tabParts = line.components(separatedBy: "\t").map { $0.trimmingCharacters(in: .whitespaces) }
        if let pathPart = tabParts.last(where: { $0.hasPrefix("/") }) {
            regPath = pathPart
        } else if let range = line.range(of: "/.*\\.appex", options: .regularExpression) {
            regPath = String(line[range])
        }

        let currentPath = currentAppexURL()?.standardizedFileURL.path ?? ""
        let regNormalized = regPath.isEmpty ? "" : URL(fileURLWithPath: regPath).standardizedFileURL.path
        let matches = !currentPath.isEmpty && !regNormalized.isEmpty && currentPath == regNormalized

        return ExtensionStatus(
            isRegistered: true,
            isEnabled: isEnabled,
            registeredPath: regPath,
            matchesCurrentApp: matches,
            rawSummary: line
        )
    }

    public static func installAndEnable(configService: ConfigService, config: AppConfig) -> (ok: Bool, message: String) {
        do {
            try configService.save(config)
        } catch {
            return (false, "保存配置文件失败：\(error.localizedDescription)")
        }

        registerMainAppWithLaunchServices()

        guard let appexURL = currentAppexURL() else {
            return (false, "未找到内置访达扩展（ZquickFinderSync.appex）。请打开打包后的 Zquick.app 再点击同步。")
        }

        let addRes = runPluginkit(["-a", appexURL.path])
        let useRes = runPluginkit(["-e", "use", "-i", extensionBundleId])

        if addRes.exitCode != 0 && useRes.exitCode != 0 {
            let errText = [addRes.stderr, useRes.stderr].filter { !$0.isEmpty }.joined(separator: "\n")
            return (false, "pluginkit 注册失败：\(errText)")
        }

        let status = getStatus()
        if status.isEnabled {
            return (true, "已成功启用 Zquick 访达右键扩展并同步最新菜单配置！\n在访达中右键任意文件夹或空白处即可看到「\(config.rootMenuTitle)」。")
        }

        return (
            true,
            "扩展已添加到系统（若访达内尚未出现，请点击「系统扩展设置」，在「访达扩展」中勾选 Zquick 即可立即生效）。"
        )
    }

    public static func disable() -> (ok: Bool, message: String) {
        let res = runPluginkit(["-e", "ignore", "-i", extensionBundleId])
        if res.exitCode != 0 {
            return (false, "停用扩展失败：\(res.stderr)")
        }
        return (true, "已停用 Zquick 访达右键菜单扩展。")
    }

    public static func openSystemExtensionsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.ExtensionsPreferences") {
            NSWorkspace.shared.open(url)
        }
    }

    private static func runPluginkit(_ arguments: [String]) -> (exitCode: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        process.arguments = arguments

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
            process.waitUntilExit()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            return (
                process.terminationStatus,
                String(data: outData, encoding: .utf8) ?? "",
                String(data: errData, encoding: .utf8) ?? ""
            )
        } catch {
            return (-1, "", error.localizedDescription)
        }
    }
}
