using System;
using System.Reflection;
using System.Runtime.CompilerServices;
using System.Windows.Forms;
using Microsoft.SqlServer.Management.Common;
using Microsoft.SqlServer.Management.Sdk.Sfc;
using Microsoft.SqlServer.Management.SqlMgmt;
using Microsoft.SqlServer.Management.UI.VSIntegration.ObjectExplorer;
using Microsoft.VisualStudio.Shell;
using PSBlitzSsms.Launcher;
using PSBlitzSsms.Ssms;
using Task = System.Threading.Tasks.Task;

namespace PSBlitzSsms.ObjectExplorer;

/// <summary>
/// Adds a "PSBlitz" submenu to the right-click menu of Object Explorer nodes.
///
/// SSMS builds these menus at runtime as WinForms ContextMenuStrips, so the .vsct command table
/// cannot place commands in them. The established technique is to take the tree control out of
/// IObjectExplorerService by reflection, listen for the moment SSMS assigns a new menu to it,
/// and append items to that menu. It relies on a non-public property, so it can break with an
/// SSMS update: every step fails soft, and nothing here may throw into SSMS.
/// </summary>
internal static class ObjectExplorerMenu
{
    // Marks the items added here, so a menu is never extended twice.
    private const string ItemTag = "PSBlitzSsms.ObjectExplorerMenu";

    private static AsyncPackage? s_package;
    private static IObjectExplorerService? s_explorer;
    private static TreeView? s_tree;

    /// <summary>Starts hooking Object Explorer in the background and returns immediately.</summary>
    public static void Start(AsyncPackage package)
    {
        s_package = package;
        Background.Run(package, "Hooking Object Explorer", () => HookWhenAvailableAsync(package));
    }

    private static async Task HookWhenAvailableAsync(AsyncPackage package)
    {
        // Object Explorer may not exist yet when the package loads at startup.
        for (var attempt = 0; attempt < 30; attempt++)
        {
            await package.JoinableTaskFactory.SwitchToMainThreadAsync(package.DisposalToken);
            if (TryHook())
            {
                return;
            }

            await Task.Delay(1000, package.DisposalToken);
        }

        Log.Error("Object Explorer was not found; its context menu was not extended.");
    }

    private static bool TryHook()
    {
        ThreadHelper.ThrowIfNotOnUIThread();

        if (Package.GetGlobalService(typeof(IObjectExplorerService)) is not IObjectExplorerService explorer)
        {
            return false;
        }

        var treeProperty = explorer.GetType().GetProperty(
            "Tree",
            BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.IgnoreCase);
        if (treeProperty?.GetValue(explorer, null) is not TreeView tree)
        {
            return false;
        }

        s_explorer = explorer;
        s_tree = tree;
        tree.ContextMenuStripChanged += OnContextMenuStripChanged;
        return true;
    }

    /// <summary>SSMS assigns a freshly built menu to the tree each time a node is right-clicked.</summary>
    private static void OnContextMenuStripChanged(object sender, EventArgs e)
    {
        try
        {
            ThreadHelper.ThrowIfNotOnUIThread();

            var menu = s_tree?.ContextMenuStrip;
            if (menu is null || s_explorer is null)
            {
                return;
            }

            foreach (ToolStripItem item in menu.Items)
            {
                if (ItemTag.Equals(item.Tag))
                {
                    return;
                }
            }

            s_explorer.GetSelectedNodes(out var count, out var nodes);
            if (count == 0 || nodes is null || nodes.Length == 0)
            {
                return;
            }

            var submenu = BuildSubmenu(nodes[0]);
            if (submenu is null)
            {
                return;
            }

            menu.Items.Add(new ToolStripSeparator { Tag = ItemTag });
            menu.Items.Add(submenu);

            try
            {
                ApplyTheme(submenu);
            }
            catch (Exception ex)
            {
                Log.Error("Theming the Object Explorer menu items failed.", ex);
            }
        }
        catch (Exception ex)
        {
            Log.Error("Extending the Object Explorer menu failed.", ex);
        }
    }

    /// <summary>
    /// WinForms submenus don't pick up the SSMS theme. SSMS's own Object Explorer menus call this
    /// helper for their items. Not inlined, so that if an SSMS update removes it, the failure is
    /// caught by the caller and the menu still works.
    /// </summary>
    [MethodImpl(MethodImplOptions.NoInlining)]
    private static void ApplyTheme(ToolStripMenuItem item) => item.ThemeToolStripItem(true);

    /// <summary>Server and user database nodes of the Database Engine get a submenu; others none.</summary>
    private static ToolStripMenuItem? BuildSubmenu(INodeInformation node)
    {
        ThreadHelper.ThrowIfNotOnUIThread();

        var isServer = node.UrnPath == "Server";
        if ((!isServer && node.UrnPath != "Server/Database") || node.Connection is not SqlConnectionInfo connection)
        {
            return null;
        }

        var database = isServer ? null : new Urn(node.Context).GetNameForType("Database");
        if (database?.ToLowerInvariant() is "master" or "model" or "msdb" or "tempdb")
        {
            return null;
        }

        var subject = isServer ? "Instance" : "This Database";
        var submenu = new ToolStripMenuItem(PackageIds.DisplayName) { Tag = ItemTag };
        AddItem(submenu, $"Check {subject}...", PsBlitzRun.Gui, connection, database);
        AddItem(submenu, $"Quick Snapshot of {subject}", PsBlitzRun.QuickSnapshot, connection, database);
        return submenu;
    }

    private static void AddItem(ToolStripMenuItem parent, string text, PsBlitzRun run, SqlConnectionInfo connection, string? database)
    {
        ThreadHelper.ThrowIfNotOnUIThread();

        var item = new ToolStripMenuItem(text) { Tag = ItemTag };
        item.Click += (_, _) =>
        {
            try
            {
                ThreadHelper.ThrowIfNotOnUIThread();
                PsBlitzLauncher.Launch(s_package!, run, SsmsConnection.ToTarget(connection, database));
            }
            catch (Exception ex)
            {
                Log.Error($"Object Explorer command '{text}' failed.", ex);
                MessageBox.Show(ex.Message, PackageIds.DisplayName, MessageBoxButtons.OK, MessageBoxIcon.Warning);
            }
        };
        parent.DropDownItems.Add(item);
    }
}
