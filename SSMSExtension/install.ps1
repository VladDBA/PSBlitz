<#
.SYNOPSIS
    Installs the extension into SSMS, or removes it, using the VSIX installer that
    ships with SSMS.
.DESCRIPTION
    Works both in a release download, where PSBlitzSsms.vsix is next to this script, and in
    the repository, where the build output is installed.
    SSMS must be closed: it reads its extensions at startup, and the installer waits for
    running instances to exit. The installer refuses a version that is the same as or lower
    than the installed one, so use -Reinstall to install such a version.
.PARAMETER Configuration
    Which build output to install. Only used in the repository.
.PARAMETER Uninstall
    Remove the extension instead of installing it.
.PARAMETER Reinstall
    Uninstall first, then install. Lets you install the same or a lower version.
.PARAMETER SsmsIdeDir
    Common7\IDE folder of the SSMS install, when it is not in the default location.
#>
[CmdletBinding()]
param(
    [ValidateSet('Debug', 'Release')]
    [string]$Configuration = 'Release',
    [switch]$Uninstall,
    [switch]$Reinstall,
    [string]$SsmsIdeDir = (Join-Path $env:ProgramW6432 'Microsoft SQL Server Management Studio 22\Release\Common7\IDE')
)

$ErrorActionPreference = 'Stop'

$installer = Join-Path $SsmsIdeDir 'VSIXInstaller.exe'
if (-not (Test-Path $installer)) {
    throw "VSIXInstaller.exe was not found in '$SsmsIdeDir'. Pass -SsmsIdeDir with the Common7\IDE folder of your SSMS install."
}

if (Get-Process -Name 'SSMS' -ErrorAction SilentlyContinue) {
    throw 'SSMS is running. Close every SSMS window and run this script again.'
}

#Must match the Identity Id in source.extension.vsixmanifest, which never changes
$extensionId = "PSBlitzSsms.b1c8cc94-4e71-483e-a40e-5202155ef71e"

#Only the repository has the project file
if (Test-Path -LiteralPath (Join-Path $PSScriptRoot "PSBlitzSsms.csproj")) {
    $vsix = Join-Path $PSScriptRoot "bin\$Configuration\net48\PSBlitzSsms.vsix"
    $missingVsix = "No VSIX at $vsix. Run .\build.ps1 -Configuration $Configuration first."
} else {
    $vsix = Join-Path $PSScriptRoot "PSBlitzSsms.vsix"
    $missingVsix = "PSBlitzSsms.vsix was not found next to this script."
}
#Checked before anything is uninstalled
if (-not $Uninstall -and -not (Test-Path -LiteralPath $vsix)) {
    throw $missingVsix
}

function Invoke-Installer([string[]]$Arguments, [string]$Action) {
    $process = Start-Process -FilePath $installer -ArgumentList $Arguments -Wait -PassThru
    if ($process.ExitCode -ne 0) {
        # The reason is in the newest dd_VSIXInstaller_*.log in %TEMP%.
        throw "$Action failed with exit code $($process.ExitCode). See the newest dd_VSIXInstaller_*.log in $env:TEMP."
    }
}

if ($Uninstall -or $Reinstall) {
    Write-Host "Uninstalling $extensionId"
    try {
        Invoke-Installer @('/quiet', "/uninstall:$extensionId") 'Uninstall'
    }
    catch {
        if ($Uninstall) { throw }
        Write-Host 'Nothing to uninstall.'
    }
    if ($Uninstall) { return }
}

Write-Host "Installing $vsix"
Invoke-Installer @('/quiet', "`"$vsix`"") 'Install'
Write-Host 'Installed. Start SSMS and look for the extension under the Tools menu.'

$psblitzFolder = Split-Path -Parent $PSScriptRoot
if (Test-Path -LiteralPath (Join-Path $psblitzFolder "PSBlitz.ps1")) {
    Write-Host "Set Tools > Options > PSBlitz > General > PSBlitz folder to: $psblitzFolder"
}
