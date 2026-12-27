# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.1.1] - 2026-12-27

### Changed
- **Windows 重命名默认免确认、完成后不展示结果**：内置加前缀、按文件夹名重命名、清理前缀动作默认 `ConfirmBeforeRun = false`，旧配置首次加载自动一次性迁移；右键直接触发重命名时不再打开进度结果窗口，成功或无需修改时完全静默退出，仅在存在失败项时弹出一次错误摘要。前缀输入参数与可选的「重命名前弹窗预览并确认」开关保留。
- 撤销历史 `history.json` 改用紧凑 JSON 写入，减少全量历史序列化与美化格式化的 CPU 和磁盘开销；仅修改大小写的改名优先单次 `MoveFile` 完成。

### Fixed
- 优化 Windows 重命名速度：目录扫描合并为单次枚举，同名冲突检测改用预构建的内存 `HashSet`（涵盖文件、目录与隐藏项）替代逐项 `File.Exists` / `Directory.Exists` 磁盘与网络往返，执行阶段直接原子改名、仅在异常时回查原因。
- 修复大批量重命名或大量跳过项时逐条 `BeginInvoke` + `TextBox.AppendText` 刷屏导致 UI 线程阻塞、进度条卡死的问题：进度窗口日志与进度改为合并批量刷新并对进度回报限流（组合流水线与管理界面测试运行同样受益）。

## [1.1.0] - 2026-11-30

### Added
- **原生 macOS 版 Zquick（`macos/`，Universal 二进制支持 Apple Silicon & Intel）**：
  - 采用 **Swift + SwiftUI 主程序 + `Finder Sync Extension`（路线 3）** 架构，在访达（Finder）一级右键菜单提供 **`Zquick ▶`** 二级折叠子菜单。
  - 主程序与扩展通过受控的只读沙盒路径权限共享 `menu.json` 菜单快照，点击菜单项经由 `zquick://` URL Scheme 立即唤起主程序窗口执行。
  - 完整复刻 Windows 版全部 8 类动作：目录树概览、文件夹加前缀、按文件夹名重命名子文件、递归清理前缀、7zz/7z/系统 zip 批量打包（支持 Keychain 加密存密与安全移入废纸篓）、FFmpeg 无损旋转、自定义脚本以及组合流水线，支持重命名预览确认与逆序撤销。
  - 提供一键构建打包脚本 [macos/build.sh](macos/build.sh)（输出 `.dmg` 与 `.zip`）与核心集成测试 [macos/Tests/run_tests.sh](macos/Tests/run_tests.sh)。
- **双平台 CI / Release 流水线**：GitHub Actions 新增 `macos-latest` 并行构建与测试，推送 `v*` 标签同时自动发布 Windows 与 macOS 安装包。

## [1.0.1] - 2026-11-27

### Changed
- 目标框架切换至 Windows 原生内置的 **.NET Framework 4.8 (`net48`)**，去除庞大的 .NET 8 独立运行库打包，单文件可执行程序缩减至 ~150 KB，安装包瘦身至 ~2 MB，Windows 10/11 零依赖开箱即用。
- 重写 JSON 配置与历史记录序列化层为系统内置 `JavaScriptSerializer`，保持零外部 NuGet 依赖。

### Fixed
- 嵌入 `app.manifest` 启用现代 Windows Common Controls v6 视觉样式，并在程序入口调用 `SetProcessDpiAwarenessContext(PerMonitorV2)`，彻底修复高分辨率/高 DPI（150%–250% 缩放）下界面文字裁切、顶栏按钮遮挡及表格行高与复选框挤压问题。
- 所有窗体按钮与表格列头/行高改为按系统 DPI 缩放并启用 `AutoSize`，保证各缩放比例下清晰完整显示。

## [1.0.0] - 2026-11-27

### Added
- 首个正式版本发布（**Zquick**），支持无管理员权限注册 Explorer 二级级联右键菜单。
- 内置 8 类可扩展动作：目录结构概览、文件夹加前缀、按文件夹名重命名子文件、递归清理前缀、7z/ZIP 批量压缩（含加密及安全移入回收站）、FFmpeg 无损视频旋转、自定义脚本以及组合流水线。
- 提供重命名变更预览确认窗口与本地历史记录（`history.json`）一键逆序撤销功能。
- 提供 Inno Setup Windows 安装包、便携版及 GitHub Actions 自动构建发布流程。
