#Requires -Version 5.0
<#
.SYNOPSIS
 Graphical user interface for PSBlitz.ps1.

.DESCRIPTION
 Provides a Windows Forms GUI for configuring and launching PSBlitz.ps1.
 Must reside in the same directory as PSBlitz.ps1.

.PARAMETER ServerName
 Pre-fills the Server field. When provided, all the connection fields are set from the parameters below,
 replacing any remembered connection settings. Used by the PSBlitz SSMS extension.

.PARAMETER CheckDB
 Pre-fills the Database field. Only used with -ServerName.

.PARAMETER SQLLogin
 Pre-fills the SQL Login field. Only used with -ServerName.

.PARAMETER AADAuth
 Ticks the Microsoft Entra ID (Azure AD) authentication box. Only used with -ServerName.

.PARAMETER AADLogin
 Pre-fills the AAD Login field. Only used with -ServerName and -AADAuth.

.PARAMETER Encrypt
 Ticks the Encrypt SQL connection box. Only used with -ServerName.

.PARAMETER TrustServerCertificate
 Ticks the Trust server certificate box. Only used with -ServerName.

.NOTES
 Author: Vlad Drumea (VladDBA)
 Website: https://vladdba.com/

 Copyright (c) 2026 Vlad Drumea, licensed under MIT
 License: MIT https://opensource.org/licenses/MIT

.LINK
 https://github.com/VladDBA/PSBlitz
#>
[CmdletBinding()]
param(
    [string]$ServerName,
    [string]$CheckDB,
    [string]$SQLLogin,
    [switch]$AADAuth,
    [string]$AADLogin,
    [switch]$Encrypt,
    [switch]$TrustServerCertificate)

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

if (-not ([System.Management.Automation.PSTypeName]'User32Msg').Type) {
    Add-Type -Namespace '' -Name 'User32Msg' -MemberDefinition @'
        [DllImport("user32.dll")]
        public static extern IntPtr SendMessage(IntPtr hWnd, int Msg, IntPtr wParam, IntPtr lParam);
'@
}

###Locate PSBlitz.ps1
$ScriptPath = Split-Path -Parent $MyInvocation.MyCommand.Definition
$PSBlitzScript = Join-Path -Path $ScriptPath -ChildPath "PSBlitz.ps1"

if (-not (Test-Path -Path $PSBlitzScript)) {
    [System.Windows.Forms.MessageBox]::Show(
        "PSBlitz.ps1 was not found at:`n$PSBlitzScript`n`nEnsure PSBlitzGUI.ps1 is in the same directory as PSBlitz.ps1.",
        "PSBlitz GUI - Error",
        [System.Windows.Forms.MessageBoxButtons]::OK,
        [System.Windows.Forms.MessageBoxIcon]::Error
    ) | Out-Null
    exit 1
}

###Read PSBlitz version
$PSBlitzVersion = ""
$versionLine = Select-String -Path $PSBlitzScript -Pattern '^\$Vers\s*=\s*"([^"]+)"' |
Select-Object -First 1
if ($versionLine -and $versionLine.Matches[0].Groups[1].Success) {
    $PSBlitzVersion = $versionLine.Matches[0].Groups[1].Value
}

###Saved GUI settings location
$SettingsDir = Join-Path -Path ([Environment]::GetFolderPath("ApplicationData")) -ChildPath "PSBlitz"
$SettingsFile = Join-Path -Path $SettingsDir -ChildPath "gui.json"

###Use the same PowerShell executable that launched this GUI
$PSExe = if ($PSVersionTable.PSVersion.Major -ge 7) { "pwsh" } else { "powershell" }

###Helper: escape single quotes for embedding in PS single-quoted strings
###PowerShell also treats the typographic single quotes as string delimiters
function EscSQ {
    param([string]$s)
    return [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($s)
}

###Shared fonts and colours
$MainFont = New-Object System.Drawing.Font("Segoe UI", 9)
$SmallFont = New-Object System.Drawing.Font("Segoe UI", 8)
$BoldFont = New-Object System.Drawing.Font("Segoe UI", 9, [System.Drawing.FontStyle]::Bold)
$GrayColor = [System.Drawing.Color]::FromArgb(100, 100, 100)
$BlueColor = [System.Drawing.Color]::FromArgb(0, 120, 215)

###Control factory helpers
function New-Lbl {
    param([string]$Text, [int]$X, [int]$Y, [int]$W = 150, [int]$H = 22)
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $Text
    $l.Location = [System.Drawing.Point]::new($X, $Y)
    $l.Size = [System.Drawing.Size]::new($W, $H)
    $l.TextAlign = [System.Drawing.ContentAlignment]::MiddleLeft
    return $l
}

function New-Txt {
    param([int]$X, [int]$Y, [int]$W = 340, [string]$Default = "")
    $t = New-Object System.Windows.Forms.TextBox
    $t.Location = [System.Drawing.Point]::new($X, $Y)
    $t.Size = [System.Drawing.Size]::new($W, 24)
    $t.Add_HandleCreated({
            # EM_SETMARGINS = 0xD3, EC_LEFTMARGIN = 0x0001, 4px left margin
            [User32Msg]::SendMessage($this.Handle, 0x00D3, [IntPtr]1, [IntPtr]4) | Out-Null
        })
    $t.Text = $Default
    return $t
}

function New-Chk {
    param([string]$Text, [int]$X, [int]$Y, [int]$W = 360, [bool]$Chk = $false)
    $c = New-Object System.Windows.Forms.CheckBox
    $c.Text = $Text
    $c.Location = [System.Drawing.Point]::new($X, $Y)
    $c.Size = [System.Drawing.Size]::new($W, 22)
    $c.Checked = $Chk
    return $c
}

function New-Num {
    param([int]$X, [int]$Y, [int]$W = 90, [int]$Lo = 0, [int]$Hi = 99999, [int]$Val = 0)
    $n = New-Object System.Windows.Forms.NumericUpDown
    $n.Location = [System.Drawing.Point]::new($X, $Y)
    $n.Size = [System.Drawing.Size]::new($W, 24)
    $n.Minimum = $Lo
    $n.Maximum = $Hi
    $n.Value = $Val
    return $n
}

function New-Dtp {
    param([int]$X, [int]$Y, [int]$W = 180, [datetime]$Val = (Get-Date))
    $d = New-Object System.Windows.Forms.DateTimePicker
    $d.Location = [System.Drawing.Point]::new($X, $Y)
    $d.Size = [System.Drawing.Size]::new($W, 24)
    $d.Format = [System.Windows.Forms.DateTimePickerFormat]::Custom
    $d.CustomFormat = "yyyy-MM-dd HH:mm"
    $d.ShowUpDown = $true
    $d.Value = $Val
    $d.Enabled = $false
    return $d
}

###Main form
$form = New-Object System.Windows.Forms.Form
$form.SuspendLayout()
$form.Text = "PSBlitz $PSBlitzVersion"
$form.Size = [System.Drawing.Size]::new(560, 675)
$form.StartPosition = [System.Windows.Forms.FormStartPosition]::CenterScreen
$form.FormBorderStyle = [System.Windows.Forms.FormBorderStyle]::FixedDialog
$form.MaximizeBox = $false
$form.Font = $MainFont

###Tab control
$tabs = New-Object System.Windows.Forms.TabControl
$tabs.Location = [System.Drawing.Point]::new(10, 10)
$tabs.Size = [System.Drawing.Size]::new(524, 555)

$tabConn = New-Object System.Windows.Forms.TabPage; $tabConn.Text = "Connection"
$tabOpts = New-Object System.Windows.Forms.TabPage; $tabOpts.Text = "Options"
$tabAdv = New-Object System.Windows.Forms.TabPage; $tabAdv.Text = "Advanced"

$tabs.TabPages.AddRange(@($tabConn, $tabOpts, $tabAdv))
$form.Controls.Add($tabs)

# ---------------------------------------------------------------------------
# Tab: Connection
# ---------------------------------------------------------------------------
$y = 15
$tServer = New-Txt 155 $y 340
$tabConn.Controls.AddRange(@((New-Lbl "Server *" 10 $y), $tServer))

$y += 35
$tLogin = New-Txt 155 $y 340
$tabConn.Controls.AddRange(@((New-Lbl "SQL Login" 10 $y), $tLogin))

$noteLogin = New-Lbl "Leave blank to use Windows authentication" 155 ($y + 26) 340 16
$noteLogin.Font = $SmallFont
$noteLogin.ForeColor = $GrayColor
$tabConn.Controls.Add($noteLogin)

$y += 55
$notePassword = New-Lbl "For SQL Login, PSBlitz prompts for the password in the console after launch." 10 $y 485 22
$notePassword.Font = $SmallFont
$notePassword.ForeColor = $GrayColor
$tabConn.Controls.Add($notePassword)

$y += 35
$cEncrypt = New-Chk "Encrypt SQL connection" 10 $y 490
$tabConn.Controls.Add($cEncrypt)

$y += 28
$cTrustCert = New-Chk "Trust server certificate (don't validate it)" 10 $y 490
$tabConn.Controls.Add($cTrustCert)

$y += 35
$cAADAuth = New-Chk "Use Azure AD (MFA) authentication" 10 $y 490
$tabConn.Controls.Add($cAADAuth)
$noteAAD = New-Lbl "Requires the Az PowerShell module (Install-Module Az)" 30 ($y + 22) 460 16
$noteAAD.Font = $SmallFont
$noteAAD.ForeColor = $GrayColor
$tabConn.Controls.Add($noteAAD)

$y += 44
$tAADLogin = New-Txt 155 $y 340
$tAADLogin.Enabled = $false
$lblAADLogin = New-Lbl "AAD Login" 10 $y
$noteAADLogin = New-Lbl "UPN of the Azure AD account (e.g. user@domain.com)" 155 ($y + 26) 340 16
$noteAADLogin.Font = $SmallFont
$noteAADLogin.ForeColor = $GrayColor
$tabConn.Controls.AddRange(@($lblAADLogin, $tAADLogin, $noteAADLogin))

$y += 35
$tTenantId = New-Txt 155 $y 340
$tTenantId.Enabled = $false
$lblTenantId = New-Lbl "Tenant" 10 $y
$noteTenantId = New-Lbl "Tenant ID or domain (e.g. contoso.com) - leave blank to auto-detect" 155 ($y + 26) 340 16
$noteTenantId.Font = $SmallFont
$noteTenantId.ForeColor = $GrayColor
$tabConn.Controls.AddRange(@($lblTenantId, $tTenantId, $noteTenantId))

$cAADAuth.Add_CheckedChanged({
        $tLogin.Enabled = -not $cAADAuth.Checked
        $cEncrypt.Enabled = -not $cAADAuth.Checked
        $tAADLogin.Enabled = $cAADAuth.Checked
        $tTenantId.Enabled = $cAADAuth.Checked
        if ($cAADAuth.Checked) {
            $tLogin.Text = ""
        } else {
            $tAADLogin.Text = ""
            $tTenantId.Text = ""
        }
    })

$y += 52
$tDB = New-Txt 155 $y 340
$tabConn.Controls.AddRange(@((New-Lbl "Database" 10 $y), $tDB))

$noteDB = New-Lbl "Leave blank to check the whole instance" 155 ($y + 26) 340 16
$noteDB.Font = $SmallFont
$noteDB.ForeColor = $GrayColor
$tabConn.Controls.Add($noteDB)

$y += 58
$sep1 = New-Object System.Windows.Forms.Label
$sep1.Location = [System.Drawing.Point]::new(10, $y)
$sep1.Size = [System.Drawing.Size]::new(490, 1)
$sep1.BorderStyle = [System.Windows.Forms.BorderStyle]::Fixed3D
$tabConn.Controls.Add($sep1)

$y += 8
$hdr = New-Lbl "Connection string examples:" 10 $y 490 18
$hdr.Font = $BoldFont
$tabConn.Controls.Add($hdr)

$y += 22
foreach ($note in @(
        "Named instance       Server01\InstanceName",
        "Port-based           Server01,1433",
        "Default instance     Server01",
        "Azure SQL DB         server.database.windows.net,1433:DatabaseName",
        "Azure SQL MI         server.database.windows.net")) {
    $n = New-Lbl $note 10 $y 490 17
    $n.Font = $SmallFont
    $n.ForeColor = $GrayColor
    $tabConn.Controls.Add($n)
    $y += 18
}

# ---------------------------------------------------------------------------
# Tab: Options
# ---------------------------------------------------------------------------
$y = 15
$cInDepth = New-Chk "In-depth check" 10 $y
$tabOpts.Controls.Add($cInDepth)

$y += 28
$cNow = New-Chk "Quick snapshot of what's happening now" 10 $y 490
$tabOpts.Controls.Add($cNow)
$noteNow = New-Lbl "Skips instance health, index, Query Store, backup, and security checks; plan cache limited to 30 minutes." 30 ($y + 22) 470 16
$noteNow.Font = $SmallFont
$noteNow.ForeColor = $GrayColor
$tabOpts.Controls.Add($noteNow)

$cNow.Add_CheckedChanged({
        if ($cNow.Checked) { $cInDepth.Checked = $false }
        $cInDepth.Enabled = -not $cNow.Checked
        $nCacheMins.Enabled = -not $cNow.Checked
    })

$y += 44
$cToHTML = New-Chk "Output report as HTML (instead of Excel)" 10 $y
$tabOpts.Controls.Add($cToHTML)

$y += 28
$cZip = New-Chk "Create a zip archive of the output files" 10 $y
$tabOpts.Controls.Add($cZip)

$y += 28
$cOpenReport = New-Chk "Open the report when done" 10 $y
$tabOpts.Controls.Add($cOpenReport)

$y += 28
$cKeepOpen = New-Chk "Keep console window open when done" 10 $y
$cKeepOpen.Checked = $true
$tabOpts.Controls.Add($cKeepOpen)

$y += 35
$nDelay = New-Num 180 $y 80 1 120 10
$tabOpts.Controls.AddRange(@((New-Lbl "Session capture interval (sec)" 10 $y 165), $nDelay))

$y += 35
$tOutDir = New-Txt 180 $y 240
$btnBrowse = New-Object System.Windows.Forms.Button
$btnBrowse.Text = "Browse..."
$btnBrowse.Location = [System.Drawing.Point]::new(426, $y)
$btnBrowse.Size = [System.Drawing.Size]::new(80, 24)
$btnBrowse.Add_Click({
        $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
        $dlg.Description = "Select output directory for PSBlitz results"
        if (-not [string]::IsNullOrWhiteSpace($tOutDir.Text) -and (Test-Path -Path $tOutDir.Text)) {
            $dlg.SelectedPath = $tOutDir.Text
        }
        if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $tOutDir.Text = $dlg.SelectedPath
        }
    })
$tabOpts.Controls.AddRange(@((New-Lbl "Output directory" 10 $y 165), $tOutDir, $btnBrowse))

$y += 40
$grpSkip = New-Object System.Windows.Forms.GroupBox
$grpSkip.Text = "Skip Checks"
$grpSkip.Location = [System.Drawing.Point]::new(10, $y)
$grpSkip.Size = [System.Drawing.Size]::new(490, 145)

$cSkipFrag = New-Chk "Index Fragmentation" 10 22 215
$cSkipStats = New-Chk "Statistics Info" 240 22 215
$cSkipDead = New-Chk "Deadlocks" 10 52 215
$cSkipCache = New-Chk "Plan Cache" 240 52 215
$cSkipQS = New-Chk "Query Store" 10 82 215
$cSkipSec = New-Chk "Security" 240 82 215
$grpSkip.Controls.AddRange(@($cSkipFrag, $cSkipStats, $cSkipDead, $cSkipCache, $cSkipQS, $cSkipSec))
$tabOpts.Controls.Add($grpSkip)

$y += 155
$cRemember = New-Chk "Remember settings for next time" 10 $y 490
$tabOpts.Controls.Add($cRemember)
$noteRemember = New-Lbl "Saved to %APPDATA%\PSBlitz\gui.json on launch. Passwords are never saved." 30 ($y + 22) 470 16
$noteRemember.Font = $SmallFont
$noteRemember.ForeColor = $GrayColor
$tabOpts.Controls.Add($noteRemember)

# ---------------------------------------------------------------------------
# Tab: Advanced
# ---------------------------------------------------------------------------
$y = 15
$nCacheTop = New-Num 200 $y 90 0 100 10
$hCacheTop = New-Lbl "(0 = skip plan cache)" 295 $y 200 22
$hCacheTop.Font = $SmallFont
$hCacheTop.ForeColor = $GrayColor
$tabAdv.Controls.AddRange(@((New-Lbl "Cache top N queries" 10 $y 185), $nCacheTop, $hCacheTop))

$y += 35
$nCacheMins = New-Num 200 $y 90 0 2880 0
$hCacheMins = New-Lbl "(0 = entire plan cache)" 295 $y 200 22
$hCacheMins.Font = $SmallFont
$hCacheMins.ForeColor = $GrayColor
$tabAdv.Controls.AddRange(@((New-Lbl "Cache minutes back" 10 $y 185), $nCacheMins, $hCacheMins))

$y += 35
$nQSTop = New-Num 200 $y 90 0 100 20
$hQSTop = New-Lbl "(0 = skip Query Store)" 295 $y 200 22
$hQSTop.Font = $SmallFont
$hQSTop.ForeColor = $GrayColor
$tabAdv.Controls.AddRange(@((New-Lbl "Query Store top N" 10 $y 185), $nQSTop, $hQSTop))

$y += 35
$cQSInterval = New-Chk "Use Query Store interval (default: last 7 days)" 10 $y 490
$tabAdv.Controls.Add($cQSInterval)

$y += 28
$dtQSStart = New-Dtp 200 $y 180 (Get-Date).AddDays(-7)
$tabAdv.Controls.AddRange(@((New-Lbl "QS interval start" 10 $y 185), $dtQSStart))

$y += 35
$dtQSEnd = New-Dtp 200 $y 180
$tabAdv.Controls.AddRange(@((New-Lbl "QS interval end" 10 $y 185), $dtQSEnd))

$cQSInterval.Add_CheckedChanged({
        $dtQSStart.Enabled = $cQSInterval.Checked
        $dtQSEnd.Enabled = $cQSInterval.Checked
    })

$y += 34
$nMaxTO = New-Num 200 $y 90 10 3600 1000
$tabAdv.Controls.AddRange(@((New-Lbl "Max timeout (sec)" 10 $y 185), $nMaxTO))

$y += 35
$nConnTO = New-Num 200 $y 90 10 100 45
$tabAdv.Controls.AddRange(@((New-Lbl "Conn timeout (sec)" 10 $y 185), $nConnTO))

$y += 35
$nMaxDBs = New-Num 200 $y 90 50 300 50
$hMaxDBs = New-Lbl "(HTML output only - raise for large instances)" 295 $y 210 22
$hMaxDBs.Font = $SmallFont
$hMaxDBs.ForeColor = $GrayColor
$tabAdv.Controls.AddRange(@((New-Lbl "Max user databases" 10 $y 185), $nMaxDBs, $hMaxDBs))

$y += 35
$cForceExcel = New-Chk "Force Excel app for output (ignore ImportExcel module)" 10 $y 490
$tabAdv.Controls.Add($cForceExcel)

$y += 28
$cRetryTimeout = New-Chk "Retry on timeout (up to 3 retries with 5s delay)" 10 $y 490
$tabAdv.Controls.Add($cRetryTimeout)

$y += 28
$cDebugInfo = New-Chk "Include additional debug information" 10 $y 490
$tabAdv.Controls.Add($cDebugInfo)

# ---------------------------------------------------------------------------
# Remembered settings
# ---------------------------------------------------------------------------
###AADAuth must come before the login fields because its CheckedChanged handler clears them.
###Password, Query Store dates, and DebugInfo are intentionally not persisted.
$PersistedControls = [ordered]@{
    AADAuth          = $cAADAuth
    Server           = $tServer
    SQLLogin         = $tLogin
    Encrypt          = $cEncrypt
    TrustServerCert  = $cTrustCert
    AADLogin         = $tAADLogin
    TenantId         = $tTenantId
    Database         = $tDB
    InDepth          = $cInDepth
    Now              = $cNow
    ToHTML           = $cToHTML
    ZipOutput        = $cZip
    OpenReport       = $cOpenReport
    KeepPSOpen       = $cKeepOpen
    BlitzWhoDelay    = $nDelay
    OutputDir        = $tOutDir
    SkipIndexFrag    = $cSkipFrag
    SkipStatsInfo    = $cSkipStats
    SkipDeadlock     = $cSkipDead
    SkipPlanCache    = $cSkipCache
    SkipQueryStore   = $cSkipQS
    SkipSecurity     = $cSkipSec
    CacheTop         = $nCacheTop
    CacheMinutesBack = $nCacheMins
    QueryStoreTop    = $nQSTop
    UseQSInterval    = $cQSInterval
    MaxTimeout       = $nMaxTO
    ConnTimeout      = $nConnTO
    MaxUsrDBs        = $nMaxDBs
    ForceExcelApp    = $cForceExcel
    RetryOnTimeout   = $cRetryTimeout
}

function Save-GuiSettings {
    $settings = [ordered]@{ SchemaVersion = 1 }
    foreach ($entry in $PersistedControls.GetEnumerator()) {
        $ctl = $entry.Value
        if ($ctl -is [System.Windows.Forms.CheckBox]) {
            $settings[$entry.Key] = $ctl.Checked
        } elseif ($ctl -is [System.Windows.Forms.NumericUpDown]) {
            $settings[$entry.Key] = [int]$ctl.Value
        } else {
            $settings[$entry.Key] = $ctl.Text.Trim()
        }
    }
    if (-not (Test-Path -Path $SettingsDir)) {
        New-Item -ItemType Directory -Path $SettingsDir -Force -ErrorAction Stop | Out-Null
    }
    $splatSaveSettings = @{
        Path        = $SettingsFile
        Value       = ($settings | ConvertTo-Json)
        Encoding    = "UTF8"
        ErrorAction = "Stop"
    }
    Set-Content @splatSaveSettings
}

function Import-GuiSettings {
    if (-not (Test-Path -Path $SettingsFile)) { return $false }
    try {
        $saved = Get-Content -Path $SettingsFile -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
    } catch {
        return $false
    }
    if ($null -eq $saved) { return $false }
    foreach ($entry in $PersistedControls.GetEnumerator()) {
        $prop = $saved.PSObject.Properties[$entry.Key]
        if ($null -eq $prop -or $null -eq $prop.Value) { continue }
        $ctl = $entry.Value
        $val = $prop.Value
        try {
            if ($ctl -is [System.Windows.Forms.CheckBox]) {
                if ($val -is [bool]) { $ctl.Checked = $val }
            } elseif ($ctl -is [System.Windows.Forms.NumericUpDown]) {
                $num = [decimal]$val
                $ctl.Value = [Math]::Min([Math]::Max($num, $ctl.Minimum), $ctl.Maximum)
            } elseif ($val -is [string]) {
                $ctl.Text = $val
            }
        } catch {
            continue
        }
    }
    return $true
}

# ---------------------------------------------------------------------------
# Bottom bar: Help | [status] | Run PSBlitz | Close
# ---------------------------------------------------------------------------
$btnHelp = New-Object System.Windows.Forms.Button
$btnHelp.Text = "Help"
$btnHelp.Location = [System.Drawing.Point]::new(10, 578)
$btnHelp.Size = [System.Drawing.Size]::new(70, 32)
$btnHelp.Add_Click({
        [System.Windows.Forms.MessageBox]::Show(@"
PSBlitz $PSBlitzVersion  |  https://github.com/VladDBA/PSBlitz

CONNECTION TAB
  - Server        Required. Accepts: HostName\Instance, HostName,Port,
                HostName, or an Azure endpoint.
  - SQL Login     Leave blank for Windows integrated security.
                When specified, PSBlitz prompts for the password in the console after launch.
  - Encrypt       Opt in to TLS encryption for SQL/Windows authentication; requires a trusted server
                certificate unless Trust server certificate is ticked.
                Microsoft Entra authentication always encrypts connections.
  - Trust server certificate
                Skips validation of the server's TLS certificate (e.g. self-signed). Only use it with
                servers and networks you trust. Off by default.
  - Database      Leave blank to run against the whole instance.
                Specify a name to focus index, cache, and lock
                checks on one database.

OPTIONS TAB
  - In-depth check        Runs more thorough diagnostics (takes longer).
  - Quick snapshot        Gets a quick snapshot of what's happening now: skips instance health,
                         waits since startup, Query Store, index, backup, and security checks,
                         and only looks 30 minutes back in the plan cache. Stats info is only
                         retrieved if a database is specified. Cannot be combined with In-depth check.
  - HTML output           Use when MS Office is not installed on this machine.
  - Zip archive           Packs all output files into a .zip.
  - Open the report       Opens the HTML index page or the Excel file when PSBlitz is done.
  - Session capture interval    Seconds between session activity snapshots (default 10).
  - Output directory     Where to save the output folder (default: PSBlitz dir).
  - Skip Checks          Exclude specific diagnostic steps from the run.
  - Remember settings    Save the current settings (except the password) after a successful launch.
                         Unticking it deletes the saved settings.

ADVANCED TAB
  - Cache top N          Queries returned from plan cache (default 10).
  - Cache minutes back   Look-back window for plan cache (default: all cache; ignored by Quick snapshot).
  - QS top N             Queries returned from Query Store (default 20).
  - QS interval          Tick "Use Query Store interval" to pick a start/end date and time.
  - Max timeout          Timeout in seconds for long steps (default 1000).
  - Conn timeout         SQL connection timeout in seconds (default 45).
  - Max user databases   Index database limit threshold (default 50, HTML only).
  - Force Excel app      Use Excel app for output even if ImportExcel module is installed.
  - Retry on timeout     Retry timed-out checks up to 3 times with a 5-second delay.
  - Debug information    Include additional information for troubleshooting.
"@,
            "PSBlitz GUI - Help",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Information
        ) | Out-Null
    })
$form.Controls.Add($btnHelp)

$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.Location = [System.Drawing.Point]::new(88, 585)
$lblStatus.Size = [System.Drawing.Size]::new(247, 18)
$lblStatus.Font = $SmallFont
$lblStatus.ForeColor = [System.Drawing.Color]::FromArgb(0, 128, 0)
$form.Controls.Add($lblStatus)

$btnClose = New-Object System.Windows.Forms.Button
$btnClose.Text = "Close"
$btnClose.Location = [System.Drawing.Point]::new(461, 578)
$btnClose.Size = [System.Drawing.Size]::new(80, 32)
$btnClose.Add_Click({ $form.Close() })
$form.CancelButton = $btnClose
$form.Controls.Add($btnClose)

$lblCredit = New-Object System.Windows.Forms.LinkLabel
$lblCredit.Text = "Made by VladDBA"
$lblCredit.Location = [System.Drawing.Point]::new(10, 614)
$lblCredit.Size = [System.Drawing.Size]::new(120, 16)
$lblCredit.Font = $SmallFont
$lblCredit.LinkColor = $BlueColor
$lblCredit.Add_LinkClicked({
        Start-Process "https://vladdba.com/"
    })
$form.Controls.Add($lblCredit)

$btnRun = New-Object System.Windows.Forms.Button
$btnRun.Text = "Run PSBlitz"
$btnRun.Location = [System.Drawing.Point]::new(343, 578)
$btnRun.Size = [System.Drawing.Size]::new(112, 32)
$btnRun.BackColor = $BlueColor
$btnRun.ForeColor = [System.Drawing.Color]::White
$btnRun.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat
$btnRun.Font = $BoldFont
$form.AcceptButton = $btnRun
$form.Controls.Add($btnRun)

# ---------------------------------------------------------------------------
# Run button: build encoded command and launch PSBlitz in a new console
# ---------------------------------------------------------------------------
$btnRun.Add_Click({
        $lblStatus.Text = ""

        $serverVal = $tServer.Text.Trim()
        if ([string]::IsNullOrWhiteSpace($serverVal)) {
            [System.Windows.Forms.MessageBox]::Show(
                "Server name is required.",
                "PSBlitz GUI",
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Warning
            ) | Out-Null
            $tabs.SelectedTab = $tabConn
            $tServer.Focus()
            return
        }

        ###Build the PSBlitz call as a PowerShell expression (single-quoted values)
        ###Using -EncodedCommand avoids all shell-escaping issues for paths and passwords
        ###SQL login passwords are entered in the PSBlitz console, not passed in the command.
        $cmd = [System.Text.StringBuilder]::new()
        [void]$cmd.Append("& '$(EscSQ $PSBlitzScript)'")
        [void]$cmd.Append(" -ServerName '$(EscSQ $serverVal)'")

        if ($cAADAuth.Checked) {
            [void]$cmd.Append(" -AADAuth")
            $aadLoginVal = $tAADLogin.Text.Trim()
            if (-not [string]::IsNullOrWhiteSpace($aadLoginVal)) {
                [void]$cmd.Append(" -AADLogin '$(EscSQ $aadLoginVal)'")
            }
            $tenantVal = $tTenantId.Text.Trim()
            if (-not [string]::IsNullOrWhiteSpace($tenantVal)) {
                [void]$cmd.Append(" -TenantId '$(EscSQ $tenantVal)'")
            }
        } else {
            $loginVal = $tLogin.Text.Trim()
            if (-not [string]::IsNullOrWhiteSpace($loginVal)) {
                [void]$cmd.Append(" -SQLLogin '$(EscSQ $loginVal)'")
            }
        }
        if ($cEncrypt.Checked -and -not $cAADAuth.Checked) {
            [void]$cmd.Append(" -Encrypt")
        }
        if ($cTrustCert.Checked) {
            [void]$cmd.Append(" -TrustServerCertificate")
        }

        $dbVal = $tDB.Text.Trim()
        if (-not [string]::IsNullOrWhiteSpace($dbVal)) {
            [void]$cmd.Append(" -CheckDB '$(EscSQ $dbVal)'")
        }

        if ($cNow.Checked) { [void]$cmd.Append(" -Now") }
        if ($cInDepth.Checked -and -not $cNow.Checked) { [void]$cmd.Append(" -InDepth") }
        if ($cToHTML.Checked) { [void]$cmd.Append(" -ToHTML") }
        if ($cZip.Checked) { [void]$cmd.Append(" -ZipOutput") }
        if ($cOpenReport.Checked) { [void]$cmd.Append(" -OpenReport") }
        if ($cKeepOpen.Checked) { [void]$cmd.Append(" -KeepPSOpen") }

        if ($nDelay.Value -ne 10) {
            [void]$cmd.Append(" -BlitzWhoDelay $([int]$nDelay.Value)")
        }

        $outDirVal = $tOutDir.Text.Trim()
        if (-not [string]::IsNullOrWhiteSpace($outDirVal)) {
            [void]$cmd.Append(" -OutputDir '$(EscSQ $outDirVal)'")
        }

        ###Skip checks: pass as array literal  e.g. -SkipChecks 'IndexFrag','Deadlock'
        $skipItems = [System.Collections.Generic.List[string]]::new()
        if ($cSkipFrag.Checked) { $skipItems.Add("IndexFrag") }
        if ($cSkipStats.Checked) { $skipItems.Add("StatsInfo") }
        if ($cSkipDead.Checked) { $skipItems.Add("Deadlock") }
        if ($cSkipCache.Checked) { $skipItems.Add("PlanCache") }
        if ($cSkipQS.Checked) { $skipItems.Add("QueryStore") }
        if ($cSkipSec.Checked) { $skipItems.Add("Security") }
        if ($skipItems.Count -gt 0) {
            $quotedItems = $skipItems | ForEach-Object { "'$_'" }
            [void]$cmd.Append(" -SkipChecks $($quotedItems -join ',')")
        }

        ###Advanced parameters - only include when they differ from PSBlitz defaults
        if ($nCacheTop.Value -ne 10) {
            [void]$cmd.Append(" -CacheTop $([int]$nCacheTop.Value)")
        }
        if (($nCacheMins.Value -ne 0) -and -not $cNow.Checked) {
            [void]$cmd.Append(" -CacheMinutesBack $([int]$nCacheMins.Value)")
        }
        if ($nQSTop.Value -ne 20) {
            [void]$cmd.Append(" -QueryStoreTop $([int]$nQSTop.Value)")
        }

        if ($cQSInterval.Checked) {
            if ($dtQSEnd.Value -le $dtQSStart.Value) {
                [System.Windows.Forms.MessageBox]::Show(
                    "Query Store interval end must be later than the start.",
                    "PSBlitz GUI",
                    [System.Windows.Forms.MessageBoxButtons]::OK,
                    [System.Windows.Forms.MessageBoxIcon]::Warning
                ) | Out-Null
                $tabs.SelectedTab = $tabAdv
                $dtQSEnd.Focus()
                return
            }
            [void]$cmd.Append(" -QueryStoreIntervalStart '$($dtQSStart.Value.ToString('yyyy-MM-dd HH:mm'))'")
            [void]$cmd.Append(" -QueryStoreIntervalEnd '$($dtQSEnd.Value.ToString('yyyy-MM-dd HH:mm'))'")
        }

        if ($nMaxTO.Value -ne 1000) {
            [void]$cmd.Append(" -MaxTimeout $([int]$nMaxTO.Value)")
        }
        if ($nConnTO.Value -ne 45) {
            [void]$cmd.Append(" -ConnTimeout $([int]$nConnTO.Value)")
        }
        if ($nMaxDBs.Value -ne 50) {
            [void]$cmd.Append(" -MaxUsrDBs $([int]$nMaxDBs.Value)")
        }
        if ($cForceExcel.Checked) { [void]$cmd.Append(" -ForceExcelApp") }
        if ($cRetryTimeout.Checked) { [void]$cmd.Append(" -RetryOnTimeout") }
        if ($cDebugInfo.Checked) { [void]$cmd.Append(" -DebugInfo") }

        ###Encode and launch in a new console window
        $encoded = [Convert]::ToBase64String(
            [System.Text.Encoding]::Unicode.GetBytes($cmd.ToString())
        )

        $splatLaunch = @{
            FilePath     = $PSExe
            ArgumentList = @(
                "-NoProfile",
                "-ExecutionPolicy", "Bypass",
                "-EncodedCommand", $encoded
            )
            ErrorAction  = "Stop"
        }
        try {
            Start-Process @splatLaunch
        } catch {
            $lblStatus.Text = "Failed to launch PSBlitz."
            $lblStatus.ForeColor = [System.Drawing.Color]::FromArgb(192, 0, 0)
            [System.Windows.Forms.MessageBox]::Show(
                "PSBlitz could not be launched:`n$($_.Exception.Message)",
                "PSBlitz GUI - Launch Error",
                [System.Windows.Forms.MessageBoxButtons]::OK,
                [System.Windows.Forms.MessageBoxIcon]::Error
            ) | Out-Null
            return
        }

        $lblStatus.ForeColor = [System.Drawing.Color]::FromArgb(0, 128, 0)
        $lblStatus.Text = "PSBlitz launched - check the new console window."

        if ($cRemember.Checked) {
            try {
                Save-GuiSettings
            } catch {
                $lblStatus.Text = "PSBlitz launched - settings could not be saved."
            }
        }
    })

###Restore remembered settings; the file only exists if "Remember settings" was ticked
if (Import-GuiSettings) {
    $cRemember.Checked = $true
}

###A connection passed as parameters replaces the remembered one
if (-not [string]::IsNullOrWhiteSpace($ServerName)) {
    #Every connection field is set so that values remembered for another server don't carry over
    $cAADAuth.Checked = $AADAuth.IsPresent
    $tServer.Text = $ServerName
    $tLogin.Text = if ($AADAuth) { "" } else { $SQLLogin }
    $tAADLogin.Text = if ($AADAuth) { $AADLogin } else { "" }
    $tTenantId.Text = ""
    $cEncrypt.Checked = $Encrypt.IsPresent
    $cTrustCert.Checked = $TrustServerCertificate.IsPresent
    $tDB.Text = $CheckDB
}

###Unticking "Remember settings" forgets the saved file immediately
$cRemember.Add_CheckedChanged({
        if (-not $cRemember.Checked -and (Test-Path -Path $SettingsFile)) {
            Remove-Item -Path $SettingsFile -Force -ErrorAction SilentlyContinue
        }
    })

$form.ResumeLayout($true)

###Scale once for the display DPI; AutoScaleMode.Dpi scaled nested controls twice
###and clipped the text of textboxes, numeric fields and date pickers
$gfx = $form.CreateGraphics()
$dpiScale = [single]($gfx.DpiX / 96)
$gfx.Dispose()
if ($dpiScale -ne 1) {
    $form.Scale([System.Drawing.SizeF]::new($dpiScale, $dpiScale))
}
[void]$form.ShowDialog()
