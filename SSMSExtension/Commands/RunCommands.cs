using Microsoft.VisualStudio.Shell;
using PSBlitzSsms.Launcher;
using PSBlitzSsms.Ssms;
using Task = System.Threading.Tasks.Task;

namespace PSBlitzSsms.Commands;

/// <summary>The commands in Tools > PSBlitz and in the query editor's right-click menu.</summary>
internal static class RunCommands
{
    public static async Task InitializeAsync(AsyncPackage package)
    {
        await CommandRegistrar.AddAsync(package, PackageIds.RunCommandId, OpenGui);
        await CommandRegistrar.AddAsync(package, PackageIds.QuickSnapshotCommandId, QuickSnapshot, UpdateSnapshotStatus);
        await CommandRegistrar.AddAsync(package, PackageIds.OpenReportsFolderCommandId, PsBlitzLauncher.OpenReportsFolder);
    }

    private static void OpenGui(AsyncPackage package)
    {
        ThreadHelper.ThrowIfNotOnUIThread();

        // Without a connected query window the GUI opens with its own saved settings.
        PsBlitzLauncher.Launch(package, PsBlitzRun.Gui, SsmsConnection.FromActiveQueryWindow());
    }

    private static void QuickSnapshot(AsyncPackage package)
    {
        ThreadHelper.ThrowIfNotOnUIThread();
        if (SsmsConnection.FromActiveQueryWindow() is { } target)
        {
            PsBlitzLauncher.Launch(package, PsBlitzRun.QuickSnapshot, target);
        }
    }

    private static void UpdateSnapshotStatus(OleMenuCommand command)
    {
        ThreadHelper.ThrowIfNotOnUIThread();
        command.Visible = SsmsConnection.IsQueryWindowActive;
        command.Enabled = command.Visible && SsmsConnection.IsQueryWindowConnected;
    }
}
