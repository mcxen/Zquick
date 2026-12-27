using System.Text;
using Zquick.Models;
using Zquick.Services;

namespace Zquick.UI;

/// <summary>
/// Windows 右键菜单直接触发的重命名执行器：
/// 不打开进度结果窗口，默认免确认直接执行；成功或无需改名时完全静默，仅在出现失败项时提示错误。
/// </summary>
public static class RenameDirectRunner
{
    public static bool IsRenameKind(ActionKind kind) => kind is ActionKind.AddFolderPrefix
        or ActionKind.RenameFilesByFolder
        or ActionKind.RemovePrefix;

    public static void Run(
        ConfigService configService,
        HistoryService historyService,
        AppConfig config,
        MenuAction action,
        string folderPath)
    {
        if (!PathGuard.ValidateFolder(folderPath, allowDriveRoot: false, out string pathError))
        {
            MessageBox.Show(pathError, "路径校验失败", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            return;
        }

        try
        {
            string? runtimePrefix = null;
            if (action.Kind == ActionKind.AddFolderPrefix && action.PromptForInput)
            {
                // 加前缀动作仅保留「前缀参数输入」，不再追加二次确认弹窗
                runtimePrefix = InputDialog.ShowTextPrompt(
                    null,
                    action.Title,
                    "请输入要添加到所有子文件夹名称前面的前缀：",
                    action.DefaultPrefix,
                    config.RecentPrefixes);

                if (string.IsNullOrEmpty(runtimePrefix))
                {
                    return;
                }

                if (PathGuard.ContainsInvalidFileNameChars(runtimePrefix!))
                {
                    MessageBox.Show(
                        "前缀包含 Windows 非法文件名字符（如 \\ / : * ? \" < > |）。",
                        "无效前缀",
                        MessageBoxButtons.OK,
                        MessageBoxIcon.Warning);
                    return;
                }

                try
                {
                    configService.RecordRecentPrefix(config, runtimePrefix!);
                }
                catch
                {
                    // 常用前缀记忆失败不影响重命名本身
                }
            }

            List<RenamePlanItem> plan = ActionExecutor.BuildRenamePlan(action, folderPath, runtimePrefix);

            if (action.ConfirmBeforeRun)
            {
                if (!plan.Any(p => p.Selected && !p.Skipped))
                {
                    return;
                }

                using var preview = new RenamePreviewForm(action.Title, folderPath, plan);
                if (preview.ShowDialog() != DialogResult.OK)
                {
                    return;
                }
            }

            RenameExecutionResult result = ActionExecutor.ExecuteRenamePlan(
                plan,
                action.Title,
                folderPath,
                historyService,
                log: null,
                progress: null,
                cancellationToken: CancellationToken.None,
                verboseLog: false);

            if (result.FailedCount > 0)
            {
                ShowFailureSummary(result);
            }
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                $"重命名执行出错：\n{ex.Message}",
                "Zquick 错误",
                MessageBoxButtons.OK,
                MessageBoxIcon.Error);
        }
    }

    private static void ShowFailureSummary(RenameExecutionResult result)
    {
        var sb = new StringBuilder();
        sb.AppendLine($"成功重命名 {result.RenamedCount} 项，失败 {result.FailedCount} 项：");
        sb.AppendLine();

        int shown = Math.Min(10, result.Errors.Count);
        for (int i = 0; i < shown; i++)
        {
            sb.AppendLine("• " + result.Errors[i]);
        }

        if (result.FailedCount > shown)
        {
            sb.AppendLine($"……另有 {result.FailedCount - shown} 项失败未列出。");
        }

        MessageBox.Show(
            sb.ToString(),
            "重命名部分失败",
            MessageBoxButtons.OK,
            MessageBoxIcon.Warning);
    }
}
