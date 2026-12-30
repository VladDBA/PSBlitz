# PSBlitz

Run [PSBlitz](../README.md) against the server or database you're connected to in SQL Server Management Studio (SSMS) 22.

The extension only starts PSBlitz in a separate PowerShell process. All the checks are done by the PSBlitz scripts.

## Using it

| Where | Menu items | What gets checked |
| --- | --- | --- |
| Object Explorer, server node | **PSBlitz > Check Instance...**<br>**PSBlitz > Quick Snapshot of Instance** | The whole instance |
| Object Explorer, user database node | **PSBlitz > Check This Database...**<br>**PSBlitz > Quick Snapshot of This Database** | That database |
| Query editor right-click menu, or **Tools > PSBlitz** | **PSBlitz...**<br>**PSBlitz Quick Snapshot** | The query window's connection and database |

- The menu items ending in `...` open the PSBlitz GUI with the connection filled in. You can change anything before running.
- The quick snapshot items run `PSBlitz.ps1` with `-Now` directly. Under **Tools > Options > PSBlitz > General** you can set their **Quick snapshot format** (HTML by default, or Excel), **Quick snapshot output folder** (the PSBlitz folder by default), **Quick snapshot capture interval** (10 seconds between session activity captures by default), **Zip quick snapshot output** (off by default) and **Open quick snapshot report when done** (off by default).
- For a query window, the database is the one the window was connected to. A later `USE` statement isn't picked up.
- **Tools > PSBlitz > PSBlitz...** without a connected query window opens the GUI with your saved settings.
- **Tools > PSBlitz > Open Reports Folder** opens the quick snapshot output folder, or the PSBlitz folder if none is set. It doesn't know about a different output folder chosen in the GUI.

## Authentication

| SSMS connection | PSBlitz is started with |
| --- | --- |
| Windows | Integrated security |
| SQL login | The login name. PSBlitz prompts for the password in its console |
| Microsoft Entra | `-AADAuth`, plus `-AADLogin` when SSMS reports a user name. Needs the Az PowerShell module and may ask you to sign in again |

The extension never reads or passes passwords or access tokens.

- `-Encrypt` is used when SSMS encrypts the connection and does not trust the server certificate.
- If you ticked **Trust server certificate** in SSMS, PSBlitz by default doesn't request encryption, because it would validate the certificate. To keep the connection encrypted, enable **Trust server certificate if SSMS does** under **Tools > Options > PSBlitz > General** (off by default). PSBlitz then gets `-TrustServerCertificate` for connections that SSMS trusts, and only for those.
- Connections using **Strict** encryption are not supported by PSBlitz.
- Azure SQL DB is checked one database at a time, so run it from a user database.

## Requirements

- SSMS 22
- A copy of PSBlitz that includes this extension's support in `PSBlitzGUI.ps1`
- .NET SDK 8 or later, to build

## Build

```powershell
.\build.ps1
```

The package is written to `bin\Release\net48\PSBlitzSsms.vsix`.

## Install

Close SSMS, then either double-click the `.vsix` file or run:

```powershell
.\install.ps1              # install the Release build
.\install.ps1 -Reinstall   # replace an installed build of the same version
.\install.ps1 -Uninstall   # remove the extension
```

Start SSMS and set **Tools > Options > PSBlitz > General > PSBlitz folder** to the folder that contains `PSBlitz.ps1`. If the folder isn't set or doesn't contain the script, running a PSBlitz menu item offers to open that page.

PSBlitz runs with PowerShell 7 if it's installed in its default location, otherwise with Windows PowerShell. To use a different one, set **PowerShell executable** to its full path.

## Releasing a new version

Increase `Version` on the `Identity` element in `source.extension.vsixmanifest`. It is the only
place the version is stored, and the installer will not replace an installed copy with the same
or a lower version.

## Troubleshooting

- Messages from the extension appear in **View > Output**, in the **PSBlitz** pane.
- PSBlitz only finds the ImportExcel module if it's installed for the PowerShell that runs it: Windows PowerShell and PowerShell 7 use separate module folders.
- Start SSMS with `SSMS.exe /log` to have load failures written to
  `%AppData%\Microsoft\SSMS\22.0_<id>\ActivityLog.xml`.

Third-party SSMS extensions are not officially supported by Microsoft, and SSMS updates can
change the internal APIs this extension uses.
