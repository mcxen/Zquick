import Foundation

@main
struct CoreTests {
    static func assertTrue(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            fputs("[FAIL] \(message)\n", stderr)
            exit(1)
        }
    }

    static func runAll() async throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("zquick_test_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        // 1. PathGuard tests
        assertTrue(PathGuard.isProtectedRoot("/"), "Root / must be protected")
        assertTrue(PathGuard.isProtectedRoot("/Users"), "/Users must be protected")
        assertTrue(PathGuard.isProtectedRoot(SharedPaths.realHomeDirectory.path), "Home must be protected")
        assertTrue(!PathGuard.isProtectedRoot(tempRoot.path), "Temp dir should be allowed")
        assertTrue(PathGuard.containsInvalidFileNameChars("bad/name"), "Slash must be invalid")
        assertTrue(PathGuard.containsInvalidFileNameChars(".."), ".. must be invalid")
        if case .failure = PathGuard.validateFolder("/", allowProtectedRoot: false) {
            // expected
        } else {
            assertTrue(false, "validateFolder should block / when allowProtectedRoot=false")
        }
        if case .success = PathGuard.validateFolder("/", allowProtectedRoot: true) {
            // expected for listFolder
        } else {
            assertTrue(false, "validateFolder should allow / when allowProtectedRoot=true")
        }
        print("[PASS] PathGuard tests")

        // 2. ConfigService & MenuSnapshot tests
        let dataDir = tempRoot.appendingPathComponent("AppSupport", isDirectory: true)
        let configService = ConfigService(dataDirectory: dataDir)
        var cfg = configService.load()
        assertTrue(fm.fileExists(atPath: configService.configFileURL.path), "config.json created")
        assertTrue(fm.fileExists(atPath: configService.menuSnapshotFileURL.path), "menu.json created")
        assertTrue(cfg.actions.count == 11, "Default config should contain 11 actions")

        for i in 1...18 {
            configService.recordRecentPrefix(&cfg, prefix: "P\(i)_")
        }
        assertTrue(cfg.recentPrefixes.count == 15, "Recent prefixes capped at 15")
        assertTrue(cfg.recentPrefixes.first == "P18_", "Most recent prefix should be first")
        print("[PASS] ConfigService tests")

        // 3. ActionExecutor: Rename current folder & group by extension & idempotency
        let historyService = HistoryService(dataDirectory: dataDir)
        let albumDir = tempRoot.appendingPathComponent("旅行相册", isDirectory: true)
        try fm.createDirectory(at: albumDir, withIntermediateDirectories: true)
        try Data("v".utf8).write(to: albumDir.appendingPathComponent("clip!1.mp4"))
        try Data("s".utf8).write(to: albumDir.appendingPathComponent("subtitle.srt"))
        try Data("p1".utf8).write(to: albumDir.appendingPathComponent("a.jpg"))
        try Data("p2".utf8).write(to: albumDir.appendingPathComponent("b.jpg"))

        let overview = ActionExecutor.buildFolderOverview(folderPath: albumDir.path)
        assertTrue(overview.directFileCount == 4 && overview.directFolderCount == 0, "Overview counts match")

        let currentRenameAction = cfg.actions.first { $0.id == "rename-current-files" }!
        let plan1 = ActionExecutor.buildRenamePlan(action: currentRenameAction, folderPath: albumDir.path, runtimePrefix: nil)
        assertTrue(plan1.filter { !$0.skipped }.count == 4, "All 4 files should be renamed")
        let batch1 = try ActionExecutor.executeRenamePlan(
            plan: plan1,
            actionTitle: currentRenameAction.title,
            targetDirectory: albumDir.path,
            historyService: historyService,
            log: { _ in },
            progress: { _, _ in }
        )
        assertTrue(batch1?.records.count == 4, "Batch1 recorded 4 changes")
        assertTrue(fm.fileExists(atPath: albumDir.appendingPathComponent("旅行相册.mp4").path), "Single mp4 renamed without number")
        assertTrue(fm.fileExists(atPath: albumDir.appendingPathComponent("旅行相册.srt").path), "Single srt renamed without number")
        assertTrue(fm.fileExists(atPath: albumDir.appendingPathComponent("旅行相册_01.jpg").path), "First jpg padded to 01")
        assertTrue(fm.fileExists(atPath: albumDir.appendingPathComponent("旅行相册_02.jpg").path), "Second jpg padded to 02")

        // Idempotency check
        let plan1Again = ActionExecutor.buildRenamePlan(action: currentRenameAction, folderPath: albumDir.path, runtimePrefix: nil)
        assertTrue(plan1Again.filter { !$0.skipped }.isEmpty, "Running rename again should be idempotent")
        print("[PASS] RenameFilesByFolder (currentFolder) & idempotency tests")

        // 4. AddFolderPrefix + RemovePrefix (deep recursive) + HistoryService Undo
        let workDir = tempRoot.appendingPathComponent("PrefixWork", isDirectory: true)
        let nestedDir = workDir.appendingPathComponent("[广告]_SubA", isDirectory: true)
        try fm.createDirectory(at: nestedDir, withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: nestedDir.appendingPathComponent("[广告]_doc.txt"))

        let removeAction = cfg.actions.first { $0.id == "remove-prefix" }!
        let remPlan = ActionExecutor.buildRenamePlan(action: removeAction, folderPath: workDir.path, runtimePrefix: nil)
        assertTrue(remPlan.count == 2, "Recursive removePrefix should match file and parent folder")
        let remBatch = try ActionExecutor.executeRenamePlan(
            plan: remPlan,
            actionTitle: removeAction.title,
            targetDirectory: workDir.path,
            historyService: historyService,
            log: { _ in },
            progress: { _, _ in }
        )
        assertTrue(remBatch?.records.count == 2, "2 items renamed")
        assertTrue(fm.fileExists(atPath: workDir.appendingPathComponent("SubA/doc.txt").path), "Nested file & dir prefix stripped")

        let undoRes = historyService.undoBatch(id: remBatch!.id) { _ in }
        assertTrue(undoRes.restored == 2 && undoRes.skipped == 0, "Undo should cleanly restore nested dir and file")
        assertTrue(fm.fileExists(atPath: nestedDir.appendingPathComponent("[广告]_doc.txt").path), "Original nested path restored")
        print("[PASS] Recursive RemovePrefix & HistoryService Undo tests")

        // 5. CompressSubFolders (system /usr/bin/zip fallback or 7zz)
        let zipWorkDir = tempRoot.appendingPathComponent("ZipWork", isDirectory: true)
        let packDir = zipWorkDir.appendingPathComponent("SampleFolder", isDirectory: true)
        try fm.createDirectory(at: packDir, withIntermediateDirectories: true)
        try Data("zip payload".utf8).write(to: packDir.appendingPathComponent("note.txt"))

        var compressAction = cfg.actions.first { $0.id == "compress-flat-clean" }!
        compressAction.moveDeletedToRecycleBin = false // keep temp clean during automated test
        try await ActionExecutor.executeCompressSubFolders(
            config: cfg,
            action: compressAction,
            folderPath: zipWorkDir.path,
            runtimePassword: nil,
            log: { _ in },
            progress: { _, _ in }
        )
        assertTrue(fm.fileExists(atPath: zipWorkDir.appendingPathComponent("SampleFolder.zip").path), "SampleFolder.zip created")
        assertTrue(!fm.fileExists(atPath: packDir.path), "Source folder removed after zip success")
        print("[PASS] CompressSubFolders tests")

        print("ALL MACOS CORE TESTS PASSED.")
    }

    static func main() async {
        do {
            try await runAll()
        } catch {
            fputs("[ERROR] \(error)\n", stderr)
            exit(1)
        }
    }
}
