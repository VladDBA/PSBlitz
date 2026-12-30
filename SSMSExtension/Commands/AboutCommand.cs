using System;
using System.Diagnostics;
using Microsoft.VisualStudio.Shell;
using Task = System.Threading.Tasks.Task;

namespace PSBlitzSsms.Commands;

/// <summary>
/// Tools > PSBlitz > About. Besides showing the version, it is the quickest proof
/// that the package loaded inside SSMS and its commands are wired up.
/// </summary>
internal static class AboutCommand
{
    public static Task InitializeAsync(AsyncPackage package) =>
        CommandRegistrar.AddAsync(package, PackageIds.AboutCommandId, Execute);

    private static void Execute(AsyncPackage package)
    {
        ThreadHelper.ThrowIfNotOnUIThread();

        var host = Process.GetCurrentProcess().MainModule?.FileVersionInfo;
        new AboutWindow(
            $"{PackageIds.DisplayName} {BuildInfo.Version}",
            PackageIds.Description,
            $"Host: {host?.ProductName} {host?.ProductVersion}{Environment.NewLine}" +
            $"Runtime: .NET Framework {Environment.Version} ({(Environment.Is64BitProcess ? "64-bit" : "32-bit")})")
            .ShowModal();
    }
}
