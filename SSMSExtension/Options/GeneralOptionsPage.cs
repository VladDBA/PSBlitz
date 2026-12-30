using System.ComponentModel;
using System.Runtime.InteropServices;
using Microsoft.VisualStudio.Shell;

namespace PSBlitzSsms.Options;

public enum SnapshotOutput
{
    Html,
    Excel,
}

/// <summary>
/// Tools > Options > PSBlitz > General. Every public read/write property becomes a
/// row in a property grid and is saved by SSMS in its own settings store; no file handling is
/// needed. Supported property types are those with a string TypeConverter (bool, int, string,
/// enums, ...).
/// </summary>
[Guid("602cf6a3-929e-4ec0-9a6c-d364f22e8aa9")]
[ComVisible(true)]
public sealed class GeneralOptionsPage : DialogPage
{
    [Category("General")]
    [DisplayName("PSBlitz folder")]
    [Description("The folder that contains PSBlitz.ps1 and PSBlitzGUI.ps1.")]
    [DefaultValue("")]
    [Editor(typeof(System.Windows.Forms.Design.FolderNameEditor), typeof(System.Drawing.Design.UITypeEditor))]
    public string PSBlitzFolder { get; set; } = string.Empty;

    [Category("General")]
    [DisplayName("Quick snapshot format")]
    [Description("Report format of the quick snapshot menu items. The PSBlitz GUI has its own setting.")]
    [DefaultValue(SnapshotOutput.Html)]
    public SnapshotOutput QuickSnapshotOutput { get; set; } = SnapshotOutput.Html;

    [Category("General")]
    [DisplayName("Quick snapshot output folder")]
    [Description("Existing folder in which quick snapshot reports are saved. Leave empty for the PSBlitz folder. The PSBlitz GUI has its own setting.")]
    [DefaultValue("")]
    [Editor(typeof(System.Windows.Forms.Design.FolderNameEditor), typeof(System.Drawing.Design.UITypeEditor))]
    public string QuickSnapshotFolder { get; set; } = string.Empty;

    private int _quickSnapshotInterval = 10;

    [Category("General")]
    [DisplayName("Quick snapshot capture interval")]
    [Description("Seconds between session activity captures during a quick snapshot (1-120). The PSBlitz GUI has its own setting.")]
    [DefaultValue(10)]
    public int QuickSnapshotInterval
    {
        get => _quickSnapshotInterval;
        // The range PSBlitz accepts for -BlitzWhoDelay.
        set => _quickSnapshotInterval = value < 1 ? 1 : value > 120 ? 120 : value;
    }

    [Category("General")]
    [DisplayName("Zip quick snapshot output")]
    [Description("Also create a zip archive of the quick snapshot's output files, saved next to the output folder of the run. The PSBlitz GUI has its own setting.")]
    [DefaultValue(false)]
    public bool ZipQuickSnapshot { get; set; }

    [Category("General")]
    [DisplayName("Open quick snapshot report when done")]
    [Description("Open the HTML index page or the Excel file once a quick snapshot finishes. The PSBlitz GUI has its own setting.")]
    [DefaultValue(false)]
    public bool OpenQuickSnapshotReport { get; set; }

    [Category("General")]
    [DisplayName("Trust server certificate if SSMS does")]
    [Description("When SSMS trusts the server certificate for a connection, have PSBlitz trust it too and keep the connection encrypted. The certificate is then not validated.")]
    [DefaultValue(false)]
    public bool TrustServerCertificate { get; set; }

    [Category("General")]
    [DisplayName("PowerShell executable")]
    [Description("Full path of the PowerShell to run PSBlitz with. Leave empty to use PowerShell 7 if it's installed, otherwise Windows PowerShell.")]
    [DefaultValue("")]
    public string PowerShellPath { get; set; } = string.Empty;

    /// <summary>The current settings. Call on the UI thread.</summary>
    public static GeneralOptionsPage Get(AsyncPackage package)
    {
        ThreadHelper.ThrowIfNotOnUIThread();
        return (GeneralOptionsPage)package.GetDialogPage(typeof(GeneralOptionsPage));
    }
}
