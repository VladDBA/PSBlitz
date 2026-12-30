using System;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.VisualStudio.Shell;
using PSBlitzSsms.Options;

namespace PSBlitzSsms.Launcher;

/// <summary>Starts PSBlitz in its own PowerShell process, so none of it runs inside SSMS.</summary>
internal static class PsBlitzLauncher
{
    private const string OptionsPath = "Tools > Options > PSBlitz > General";

    public static void Launch(AsyncPackage package, PsBlitzRun run, PsBlitzTarget? target)
    {
        ThreadHelper.ThrowIfNotOnUIThread();
        var options = GeneralOptionsPage.Get(package);

        var folder = options.PSBlitzFolder.Trim().Trim('"');
        if (folder.Length == 0)
        {
            throw new InvalidOperationException($"Set the PSBlitz folder under {OptionsPath}.");
        }

        var isGui = run == PsBlitzRun.Gui;
        var script = Path.Combine(folder, isGui ? "PSBlitzGUI.ps1" : "PSBlitz.ps1");
        if (!File.Exists(script))
        {
            throw new FileNotFoundException($"{script} was not found. Check the PSBlitz folder under {OptionsPath}.");
        }

        // Older releases either reject these parameters or, in the GUI's case, silently ignore them.
        var requiredParameter = isGui ? @"\[string\]\s*\$ServerName\b" : @"\[switch\]\s*\$Now\b";
        if ((target is not null || !isGui) && !Regex.IsMatch(File.ReadAllText(script), requiredParameter))
        {
            throw new InvalidOperationException($"This PSBlitz version is too old. Update the copy in {folder}.");
        }

        var snapshotFolder = options.QuickSnapshotFolder.Trim().Trim('"');
        // PSBlitz silently saves to its own folder when the one it's given doesn't exist.
        if (run == PsBlitzRun.QuickSnapshot && snapshotFolder.Length > 0 &&
            (!Path.IsPathRooted(snapshotFolder) || !Directory.Exists(snapshotFolder)))
        {
            throw new DirectoryNotFoundException(
                $"The quick snapshot output folder {snapshotFolder} was not found. Check it under {OptionsPath}.");
        }

        var command = PsBlitzCommand.Build(
            script, run, target, options.QuickSnapshotOutput == SnapshotOutput.Html, snapshotFolder,
            options.QuickSnapshotInterval);
        var startInfo = new ProcessStartInfo
        {
            FileName = FindPowerShell(options.PowerShellPath),
            Arguments = "-NoProfile -ExecutionPolicy Bypass -EncodedCommand " +
                Convert.ToBase64String(Encoding.Unicode.GetBytes(command)),
            WorkingDirectory = folder,
            UseShellExecute = false,
            // The GUI needs no console of its own; it opens one for PSBlitz when Run is clicked.
            CreateNoWindow = isGui,
        };

        using (Process.Start(startInfo))
        {
        }

        Log.Info($"Started {Path.GetFileName(script)}" + (target is null ? "." : $" for {target.ServerName}."));
    }

    /// <summary>Always a full path, so that nothing in SSMS's own folder can be picked up instead.</summary>
    private static string FindPowerShell(string configured)
    {
        var path = configured.Trim().Trim('"');
        if (path.Length > 0)
        {
            return path;
        }

        var pwsh = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), @"PowerShell\7\pwsh.exe");
        return File.Exists(pwsh)
            ? pwsh
            : Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
    }
}
