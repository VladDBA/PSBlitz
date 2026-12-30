using System;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using Microsoft.VisualStudio;
using Microsoft.VisualStudio.Shell;
using Microsoft.VisualStudio.Shell.Interop;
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
            OfferOptions(package, "The PSBlitz folder isn't set.");
            return;
        }

        var isGui = run == PsBlitzRun.Gui;
        var script = Path.Combine(folder, isGui ? "PSBlitzGUI.ps1" : "PSBlitz.ps1");
        if (!File.Exists(script))
        {
            OfferOptions(package, $"{script} was not found.");
            return;
        }

        var settings = new LaunchSettings
        {
            TrustCertificateIfSsmsDoes = options.TrustServerCertificate,
            SnapshotAsHtml = options.QuickSnapshotOutput == SnapshotOutput.Html,
            SnapshotFolder = options.QuickSnapshotFolder.Trim().Trim('"'),
            SnapshotInterval = options.QuickSnapshotInterval,
            ZipSnapshot = options.ZipQuickSnapshot,
            OpenSnapshotReport = options.OpenQuickSnapshotReport,
        };

        // Older releases either reject these parameters or, in the GUI's case, silently ignore them.
        var requiredParameter = isGui ? @"\[string\]\s*\$ServerName\b" : @"\[switch\]\s*\$Now\b";
        var content = File.ReadAllText(script);
        if (((target is not null || !isGui) && !Regex.IsMatch(content, requiredParameter)) ||
            (PsBlitzCommand.TrustsCertificate(target, settings) &&
                !Regex.IsMatch(content, @"\[switch\]\s*\$TrustServerCertificate\b")) ||
            (run == PsBlitzRun.QuickSnapshot && settings.OpenSnapshotReport &&
                !Regex.IsMatch(content, @"\[switch\]\s*\$OpenReport\b")))
        {
            throw new InvalidOperationException($"This PSBlitz version is too old. Update the copy in {folder}.");
        }

        var snapshotFolder = settings.SnapshotFolder;
        // PSBlitz silently saves to its own folder when the one it's given doesn't exist.
        if (run == PsBlitzRun.QuickSnapshot && snapshotFolder.Length > 0 &&
            (!Path.IsPathRooted(snapshotFolder) || !Directory.Exists(snapshotFolder)))
        {
            throw new DirectoryNotFoundException(
                $"The quick snapshot output folder {snapshotFolder} was not found. Check it under {OptionsPath}.");
        }

        var command = PsBlitzCommand.Build(script, run, target, settings);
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

    /// <summary>
    /// Opens the folder quick snapshot reports are saved to. A different output folder chosen
    /// in the PSBlitz GUI is not known here.
    /// </summary>
    public static void OpenReportsFolder(AsyncPackage package)
    {
        ThreadHelper.ThrowIfNotOnUIThread();
        var options = GeneralOptionsPage.Get(package);

        var folder = options.QuickSnapshotFolder.Trim().Trim('"');
        if (folder.Length == 0)
        {
            folder = options.PSBlitzFolder.Trim().Trim('"');
        }

        if (folder.Length == 0)
        {
            OfferOptions(package, "The PSBlitz folder isn't set.");
            return;
        }

        if (!Path.IsPathRooted(folder) || !Directory.Exists(folder))
        {
            OfferOptions(package, $"The folder {folder} was not found.");
            return;
        }

        // The trailing separator stops the shell from running a "<folder>.exe" or ".bat" next to it.
        var path = folder.TrimEnd(Path.DirectorySeparatorChar) + Path.DirectorySeparatorChar;
        using (Process.Start(new ProcessStartInfo(path) { UseShellExecute = true }))
        {
        }
    }

    private static void OfferOptions(AsyncPackage package, string problem)
    {
        var answer = VsShellUtilities.ShowMessageBox(
            package,
            $"{problem}{Environment.NewLine}{Environment.NewLine}Open {OptionsPath} to set the folder?",
            PackageIds.DisplayName,
            OLEMSGICON.OLEMSGICON_QUERY,
            OLEMSGBUTTON.OLEMSGBUTTON_YESNO,
            OLEMSGDEFBUTTON.OLEMSGDEFBUTTON_FIRST);
        if (answer == (int)VSConstants.MessageBoxResult.IDYES)
        {
            package.ShowOptionPage(typeof(GeneralOptionsPage));
        }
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
