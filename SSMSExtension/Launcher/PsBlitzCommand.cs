using System;
using System.Text;

namespace PSBlitzSsms.Launcher;

internal enum PsBlitzAuth
{
    Windows,
    SqlLogin,
    Entra,
}

internal enum PsBlitzRun
{
    Gui,
    QuickSnapshot,
}

/// <summary>What SSMS knows about the connection PSBlitz should check. Passwords are never part of it.</summary>
internal sealed class PsBlitzTarget
{
    public string ServerName { get; set; } = string.Empty;

    public string? Database { get; set; }

    public PsBlitzAuth Auth { get; set; }

    public string? Login { get; set; }

    public bool Encrypt { get; set; }

    /// <summary>Whether SSMS skips validating the server certificate for this connection.</summary>
    public bool SsmsTrustsCertificate { get; set; }
}

/// <summary>The extension's options that affect the command.</summary>
internal sealed class LaunchSettings
{
    public bool TrustCertificateIfSsmsDoes { get; set; }

    /// <summary>Only used for <see cref="PsBlitzRun.QuickSnapshot"/>.</summary>
    public bool SnapshotAsHtml { get; set; }

    /// <summary>Only used for <see cref="PsBlitzRun.QuickSnapshot"/>. Empty for PSBlitz's default.</summary>
    public string SnapshotFolder { get; set; } = string.Empty;

    /// <summary>Only used for <see cref="PsBlitzRun.QuickSnapshot"/>. Seconds between session captures.</summary>
    public int SnapshotInterval { get; set; } = 10;

    /// <summary>Only used for <see cref="PsBlitzRun.QuickSnapshot"/>.</summary>
    public bool ZipSnapshot { get; set; }

    /// <summary>Only used for <see cref="PsBlitzRun.QuickSnapshot"/>.</summary>
    public bool OpenSnapshotReport { get; set; }
}

/// <summary>Turns a target into the PowerShell command that runs PSBlitz or its GUI.</summary>
internal static class PsBlitzCommand
{
    private const string AzureSuffix = ".database.windows.net";

    /// <param name="scriptPath">PSBlitzGUI.ps1 for <see cref="PsBlitzRun.Gui"/>, otherwise PSBlitz.ps1.</param>
    /// <param name="run">What to run.</param>
    /// <param name="target">Null opens the script without a connection.</param>
    /// <param name="settings">The extension's options.</param>
    public static string Build(string scriptPath, PsBlitzRun run, PsBlitzTarget? target, LaunchSettings settings)
    {
        var command = new StringBuilder("& ").Append(Quote(scriptPath));
        if (target is null)
        {
            return command.ToString();
        }

        var server = target.ServerName.Trim();
        var database = IsUserDatabase(target.Database) ? target.Database : null;

        // PSBlitz takes an Azure SQL DB database as part of the server name. Without it,
        // it treats a database.windows.net server as a Managed Instance.
        if (IsAzureSqlDb(server))
        {
            if (database is null)
            {
                throw new InvalidOperationException(
                    "Azure SQL DB is checked one database at a time. Run PSBlitz from a user database.");
            }

            server = $"{server}:{database}";
            database = null;
        }

        command.Append(" -ServerName ").Append(Quote(server));
        if (database is not null)
        {
            command.Append(" -CheckDB ").Append(Quote(database));
        }

        var login = target.Login ?? string.Empty;
        switch (target.Auth)
        {
            case PsBlitzAuth.SqlLogin:
                if (login.Length == 0)
                {
                    throw new InvalidOperationException("SSMS did not report the SQL login name of this connection.");
                }

                // PSBlitz prompts for the password in its console.
                command.Append(" -SQLLogin ").Append(Quote(login));
                break;

            case PsBlitzAuth.Entra:
                command.Append(" -AADAuth");

                // Service principals and managed identities have an id here instead of a UPN.
                if (login.IndexOf('@') >= 0)
                {
                    command.Append(" -AADLogin ").Append(Quote(login));
                }

                break;
        }

        var trustCertificate = TrustsCertificate(target, settings);
        if (trustCertificate)
        {
            command.Append(" -TrustServerCertificate");
        }

        // PSBlitz always encrypts Microsoft Entra connections. Unless told to trust the certificate
        // it validates it, so encryption isn't requested where SSMS had to skip validation.
        if (target.Encrypt && (trustCertificate || !target.SsmsTrustsCertificate) && target.Auth != PsBlitzAuth.Entra)
        {
            command.Append(" -Encrypt");
        }

        if (run == PsBlitzRun.QuickSnapshot)
        {
            command.Append(" -Now -KeepPSOpen");
            if (settings.SnapshotAsHtml)
            {
                command.Append(" -ToHTML");
            }

            if (settings.SnapshotFolder.Length > 0)
            {
                command.Append(" -OutputDir ").Append(Quote(settings.SnapshotFolder));
            }

            command.Append(" -BlitzWhoDelay ").Append(settings.SnapshotInterval);
            if (settings.ZipSnapshot)
            {
                command.Append(" -ZipOutput");
            }

            if (settings.OpenSnapshotReport)
            {
                command.Append(" -OpenReport");
            }
        }

        return command.ToString();
    }

    /// <summary>The certificate is only trusted when the option is on and SSMS trusts it too.</summary>
    public static bool TrustsCertificate(PsBlitzTarget? target, LaunchSettings settings) =>
        settings.TrustCertificateIfSsmsDoes && target?.SsmsTrustsCertificate == true;

    private static bool IsUserDatabase(string? database) =>
        !string.IsNullOrEmpty(database) &&
        database!.ToLowerInvariant() is not ("master" or "model" or "msdb" or "tempdb");

    /// <summary>
    /// Azure SQL DB servers are "name.database.windows.net". Managed Instance names have at
    /// least one more label before the suffix.
    /// </summary>
    private static bool IsAzureSqlDb(string server)
    {
        var host = server.StartsWith("tcp:", StringComparison.OrdinalIgnoreCase) ? server.Substring(4) : server;
        var comma = host.IndexOf(',');
        if (comma >= 0)
        {
            host = host.Substring(0, comma);
        }

        return host.EndsWith(AzureSuffix, StringComparison.OrdinalIgnoreCase) &&
            host.IndexOf('.') == host.Length - AzureSuffix.Length;
    }

    /// <summary>
    /// A PowerShell single-quoted literal. Names come from the server, so this has to cover the
    /// typographic quotes too: PowerShell ends a single-quoted string at any of them.
    /// </summary>
    private static string Quote(string value)
    {
        var quoted = new StringBuilder("'");
        foreach (var c in value)
        {
            quoted.Append(c);
            if (c is '\'' or '\u2018' or '\u2019' or '\u201A' or '\u201B')
            {
                quoted.Append(c);
            }
        }

        return quoted.Append('\'').ToString();
    }
}
