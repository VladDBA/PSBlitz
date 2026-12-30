using System;

namespace PSBlitzSsms;

/// <summary>
/// GUIDs and command ids shared between code and the .vsct command table.
/// Every value here must match its symbol in PSBlitzSsmsPackage.vsct.
/// </summary>
internal static class PackageIds
{
    public const string DisplayName = "PSBlitz";
    public const string Description = "Run PSBlitz against the server or database you're connected to in SSMS.";

    public const string PackageGuidString = "5a08557f-0b63-4c26-8c67-86e5b6d14f32";
    public const string CommandSetGuidString = "d8f4223d-0aa9-4cab-aaf1-9f4db2bc6840";
    public static readonly Guid CommandSet = new Guid(CommandSetGuidString);

    public const int AboutCommandId = 0x0100;
    public const int RunCommandId = 0x0101;
    public const int QuickSnapshotCommandId = 0x0102;
    public const int OptionsCommandId = 0x0103;
    public const int OpenReportsFolderCommandId = 0x0104;
}
