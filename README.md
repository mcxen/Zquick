# Zquick

轻量快速的跨平台文件整理与右键菜单工具箱（支持 **Windows Explorer** 与 **macOS Finder**），将目录结构查看、按文件夹名重命名子文件、批量加/去前缀、7z/ZIP 批量压缩、FFmpeg 视频无损旋转、自定义脚本与组合流水线整合到一个可扩展的二级折叠右键菜单中，支持可视化菜单管理、重命名预览确认（Windows 默认免确认直接执行）与一键逆序撤销。

---

## 一、下载与安装

前往 [GitHub Releases](https://github.com/mcxen/Zquick/releases) 下载对应平台安装包：

### Windows（Win10 / Win11 零运行库开箱即用，.NET Framework 4.8）
| 分发包 | 体积 | 说明 |
| :--- | :--- | :--- |
| **`Zquick-Setup-v*-win-x64.exe`**（推荐） | ~2 MB | Windows 安装向导，支持安装时自动注册右键菜单、卸载时自动清理注册表 |
| **`Zquick-Portable-v*-win-x64.zip`** | ~86 KB | 绿色单文件便携版，解压 `Zquick.exe` 即用 |

### macOS（macOS 13+，Apple Silicon & Intel 通用二进制）
| 分发包 | 体积 | 说明 |
| :--- | :--- | :--- |
| **`Zquick-v*-macOS-universal.dmg`**（推荐） | ~1.9 MB | 磁盘镜像安装包，打开后将 `Zquick.app` 拖入「应用程序」 |
| **`Zquick-v*-macOS-universal.zip`** | ~1.4 MB | App 压缩包，解压后放入「应用程序」 |

> **macOS 首次打开提示说明**：开源构建暂未购买 Apple 开发者公证，如首次启动系统提示「无法验证开发者 / 已损坏」，在终端执行一次：
> ```bash
> xattr -cr /Applications/Zquick.app
> ```
> 打开后点击主界面右上角 **「启用并同步右键菜单」**（或在「系统设置 → 通用 → 登录项与扩展 → 访达扩展」勾选 **Zquick**），即可在 Finder 右键文件夹或空白处一级菜单看到 **`Zquick ▶`**。

---

## 二、内置功能与安全机制

| 菜单功能 | 说明 | 安全与体验改进 |
| :--- | :--- | :--- |
| **1. 目录结构概览** | 统计直接子文件夹数、文件数与总体积，弹窗展示目录树并支持一键复制 | 超大目录（>2000行）自动截断防卡死 |
| **2. 子文件夹批量加前缀...** | 弹窗输入前缀（记住历史常用前缀），为直接子文件夹批量添加前缀 | 跳过已包含该前缀或目标冲突项；Windows 输入前缀后直接执行，支持撤销 |
| **3a. 用当前文件夹名重命名子文件** | 将当前文件夹内的子文件按当前文件夹名重命名 | 按扩展名分组，单文件直接命名为 `文件夹名.ext`，多文件自动补零 `文件夹名_01.ext`，跳过隐藏/系统文件，重复运行幂等 |
| **3b. 各子文件夹内文件按文件夹名重命名** | 遍历当前目录下的每个子文件夹，将其内部文件按所属子文件夹名重命名 | 自动补零防排序错乱；彻底避免脚本特殊字符转义坑 |
| **清理指定前缀（可在设置自定义）** | 递归移除子文件与子文件夹名称前匹配的垃圾前缀列表 | 按路径由深到浅安全改名；规则可在界面多行自由配置 |
| **4a. 批量压缩子文件夹（含外层+移入回收站/废纸篓）** | 逐个将子文件夹打包为 `.zip`（压缩包内包含外层文件夹） | 严格校验退出码 `0` 后才将源文件夹**移入回收站/废纸篓** |
| **4b. 批量压缩子文件夹（平铺+移入回收站/废纸篓）** | 逐个将子文件夹内部文件平铺打包为 `.zip` | 严格校验退出码 `0` 后将源文件夹**移入回收站/废纸篓** |
| **4c. 批量加密压缩子文件夹（AES256+保留源）** | 使用 AES-256 加密打包并保留源文件夹 | 不硬编码密码：默认弹窗输入，保存密码由 Windows DPAPI / macOS Keychain 加密存盘 |
| **批量无损旋转视频 90° / 270°** | 调用 FFmpeg `-c copy` 无损旋转目录内视频并输出到 `newfiles/` | 自动建输出目录，支持自定义扩展名及 `Metadata` / `DisplayRotation` 模式 |
| **自定义脚本与组合流水线** | 挂载任意外部脚本（Win `.bat/.ps1`，Mac `.sh/.zsh/.py`），或串联多个动作一键执行 | 流水线任意步取消时立即中止后续步骤，防止误打包 |

> **外部依赖提示**：
> - Windows：可在界面「全局设置」指定 `7z.exe` 与 `ffmpeg.exe` 路径（支持自动检测）。
> - macOS：支持自动探测 Homebrew 工具链（`brew install sevenzip ffmpeg`）；若未安装 `7zz`/`7z`，无密码 `.zip` 会自动使用系统内置 `/usr/bin/zip`。

---

## 三、右键菜单管理说明

### Windows
- 写入当前用户 `HKCU\Software\Classes`，**无需管理员权限**；在 Win10 中直接出现在一级右键菜单，在 Win11 中位于「显示更多选项」（`Shift + 右键`）。
- 命令行支持：`Zquick.exe --install` / `Zquick.exe --uninstall`。
- **重命名默认免确认、静默完成**：从右键菜单执行重命名类动作（加前缀、按文件夹名重命名、清理前缀）时不弹预览确认、不打开进度结果窗口，完成后也不弹出结果汇总；**仅在出现重命名失败项时提示一次错误原因**。若动作本身需要输入前缀，仅保留输入框。
- **仍可撤销与恢复确认**：所有实际改名都会写入本地 `history.json`，可在管理界面「撤销历史」中批量还原。如需改回先预览再执行，双击对应动作勾选「重命名前弹窗预览并确认」即可（升级旧配置时会一次性切换为免确认默认，之后以手动设置为准）。

### macOS
- 基于 **Finder Sync Extension (`ZquickFinderSync.appex`)** 实现访达一级右键 **`Zquick ▶`** 二级折叠菜单，点击后通过 `zquick://` 唤起非沙盒主 App 执行。
- 命令行支持：`Zquick.app/Contents/MacOS/Zquick --install` / `--uninstall`。

---

## 四、本地编译与发版

### Windows 本地编译
```bat
build.bat              :: 编译 .NET 4.8 单文件版 (publish\Zquick.exe)
build.bat installer    :: 编译并生成 Inno Setup 安装包 (dist\)
```

### macOS 本地编译与测试
```bash
bash macos/Tests/run_tests.sh                      # 运行核心功能自动化测试
bash macos/build.sh --version 1.1.1 --arch universal  # 编译通用二进制并生成 .dmg/.zip
```

### GitHub 自动构建双平台 Release
```bash
git tag -a v1.1.1 -m "Release v1.1.1"
git push origin v1.1.1
```

---

## License

[MIT](LICENSE)
