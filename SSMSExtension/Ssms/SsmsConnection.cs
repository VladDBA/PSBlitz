using System;
using Microsoft.SqlServer.Management.Common;
using Microsoft.SqlServer.Management.UI.ConnectionDlg;
using Microsoft.SqlServer.Management.UI.VSIntegration;
using Microsoft.VisualStudio;
using Microsoft.VisualStudio.Shell;
using Microsoft.VisualStudio.Shell.Interop;
using PSBlitzSsms.Launcher;
using AuthenticationMethod = Microsoft.SqlServer.Management.Common.SqlConnectionInfo.AuthenticationMethod;

namespace PSBlitzSsms.Ssms;

/// <summary>
/// Reads SSMS's connections. These are undocumented SSMS internals, so "not available" is a
/// normal outcome. The password of a connection is never read.
/// </summary>
internal static class SsmsConnection
{
    public static PsBlitzTarget ToTarget(SqlConnectionInfo info, string? database)
    {
        if (info.StrictEncryption)
        {
            throw new InvalidOperationException("PSBlitz can't connect using Strict encryption.");
        }

        var auth = GetAuth(info);
        return new PsBlitzTarget
        {
            ServerName = info.ServerName,
            Database = database,
            Auth = auth,
            Login = auth == PsBlitzAuth.Windows ? null : info.UserName,
            // PSBlitz always validates the certificate when it asks for encryption.
            Encrypt = info.EncryptConnection && !info.TrustServerCertificate,
        };
    }

    public static bool IsQueryWindowActive
    {
        get
        {
            ThreadHelper.ThrowIfNotOnUIThread();
            return ActiveDocumentView()?.GetType().Name.IndexOf("SqlScriptEditorControl", StringComparison.Ordinal) >= 0;
        }
    }

    /// <summary>Cheap enough for a menu's status query.</summary>
    public static bool IsQueryWindowConnected
    {
        get
        {
            ThreadHelper.ThrowIfNotOnUIThread();
            return !string.IsNullOrEmpty(
                ServiceCache.ScriptFactory?.CurrentlyActiveWndConnectionInfo?.UIConnectionInfo?.ServerName);
        }
    }

    /// <summary>
    /// The connection of the active query window, or null when there is no connected Database
    /// Engine query window. The database is the one the window connected to; a later USE
    /// statement is not reflected.
    /// </summary>
    public static PsBlitzTarget? FromActiveQueryWindow()
    {
        ThreadHelper.ThrowIfNotOnUIThread();
        if (!IsQueryWindowActive)
        {
            return null;
        }

        var info = ServiceCache.ScriptFactory?.CurrentlyActiveWndConnectionInfo?.UIConnectionInfo;
        if (info is null || string.IsNullOrEmpty(info.ServerName) ||
            UIConnectionInfoUtil.GetCoreConnectionInfo(info) is not SqlConnectionInfo core)
        {
            return null;
        }

        return ToTarget(core, UIConnectionInfoUtil.GetDatabaseName(info));
    }

    private static PsBlitzAuth GetAuth(SqlConnectionInfo info)
    {
        if (info.Authentication == AuthenticationMethod.SqlPassword)
        {
            return PsBlitzAuth.SqlLogin;
        }

        // Every other explicit method is a Microsoft Entra one.
        if (info.Authentication != AuthenticationMethod.NotSpecified || info.AccessToken is not null)
        {
            return PsBlitzAuth.Entra;
        }

        return info.UseIntegratedSecurity ? PsBlitzAuth.Windows : PsBlitzAuth.SqlLogin;
    }

    private static object? ActiveDocumentView()
    {
        ThreadHelper.ThrowIfNotOnUIThread();
        if (Package.GetGlobalService(typeof(SVsShellMonitorSelection)) is not IVsMonitorSelection selection ||
            selection.GetCurrentElementValue((uint)VSConstants.VSSELELEMID.SEID_DocumentFrame, out var frameObject) != VSConstants.S_OK ||
            frameObject is not IVsWindowFrame frame ||
            frame.GetProperty((int)__VSFPROPID.VSFPROPID_DocView, out var view) != VSConstants.S_OK)
        {
            return null;
        }

        return view;
    }
}
