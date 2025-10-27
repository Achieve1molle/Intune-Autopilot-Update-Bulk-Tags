<#
.SYNOPSIS
Bulk add/update Windows Autopilot Group Tags from a CSV (PowerShell 5.1 or 7+).

.DESCRIPTION
- Ensures TLS 1.2, NuGet provider, and PowerShell Gallery availability/trust.
- Ensures modules Microsoft.Graph & WindowsAutopilotIntune are installed/imported.
- Prompts for CSV file if -CsvFile not provided (GUI picker on Windows PowerShell 5.1).
- Connects to Microsoft Graph with required scopes.
- Updates Group Tag for each Serial in CSV with detailed logging.
- CSV must contain headers: Serial,GroupTag

.PARAMETER CsvFile
Full path to the CSV (e.g., C:\Staging\tags.csv). If omitted, prompts.

.PARAMETER LogPath
Transcript log path. Default: C:\Staging\AutopilotGroupTagUpdate.log

.PARAMETER InstallScope
Install scope for modules: 'AllUsers' or 'CurrentUser'. Defaults to 'AllUsers' if
running elevated; otherwise 'CurrentUser'.

.EXAMPLE
.\AutopilotGroupTags.ps1 -CsvFile C:\Staging\tags.csv
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)]
    [string]$CsvFile,

    [Parameter(Mandatory = $false)]
    [string]$LogPath = "C:\Staging\AutopilotGroupTagUpdate.log",

    [Parameter(Mandatory = $false)]
    [ValidateSet('AllUsers','CurrentUser')]
    [string]$InstallScope
)

# ----------------- Helpers -----------------
function Test-IsElevated {
    try {
        if ($PSVersionTable.PSEdition -eq 'Desktop' -or ($PSVersionTable.Platform -eq 'Win32NT')) {
            $currentIdentity = [Security.Principal.WindowsIdentity]::GetCurrent()
            $principal = New-Object Security.Principal.WindowsPrincipal($currentIdentity)
            return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
        } else {
            return $false
        }
    } catch { return $false }
}

function Ensure-Tls12 {
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}
}

function Ensure-NuGetProvider {
    param([string]$Scope)
    try {
        $prov = Get-PackageProvider -Name NuGet -ErrorAction SilentlyContinue
        if (-not $prov) {
            Write-Host "Installing NuGet package provider ($Scope) ..."
            if ($PSVersionTable.PSVersion.Major -ge 5) {
                Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -Scope $Scope -ErrorAction Stop | Out-Null
            } else {
                Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Force -ErrorAction Stop | Out-Null
            }
        }
        Import-PackageProvider -Name NuGet -Force -ErrorAction SilentlyContinue | Out-Null
    } catch {
        Write-Warning "NuGet provider install failed (often proxy or permissions). Continuing if already present. Details: $($_.Exception.Message)"
    }
}

function Ensure-PSGalleryTrusted {
    try {
        if (-not (Get-Module -ListAvailable -Name PowerShellGet)) {
            Import-Module PowerShellGet -ErrorAction SilentlyContinue | Out-Null
        }
        $repo = Get-PSRepository -Name 'PSGallery' -ErrorAction SilentlyContinue
        if (-not $repo) {
            Write-Host "Registering default PowerShell Gallery ..."
            Register-PSRepository -Default
            $repo = Get-PSRepository -Name 'PSGallery' -ErrorAction SilentlyContinue
        }
        if ($repo -and $repo.InstallationPolicy -ne 'Trusted') {
            Write-Host "Trusting PowerShell Gallery ..."
            Set-PSRepository -Name 'PSGallery' -InstallationPolicy Trusted
        }
    } catch {
        Write-Warning "Could not validate or trust PSGallery: $($_.Exception.Message)"
    }
}

function Ensure-Module {
    param(
        [Parameter(Mandatory=$true)][string]$Name,
        [Parameter(Mandatory=$true)][string]$Scope
    )
    if (-not (Get-Module -ListAvailable -Name $Name)) {
        Write-Host "Installing module: $Name ($Scope) ..."
        try {
            Install-Module -Name $Name -Scope $Scope -Force -ErrorAction Stop
        } catch {
            Write-Warning "Failed to install module '$Name'. Error: $($_.Exception.Message)"
        }
    }
    try {
        Import-Module -Name $Name -ErrorAction Stop | Out-Null
    } catch {
        Write-Warning "Module '$Name' is installed but failed to import: $($_.Exception.Message)"
    }
}

function Get-CsvFilePath {
    param([string]$Incoming)

    if ($Incoming -and (Test-Path -LiteralPath $Incoming)) {
        return (Resolve-Path -LiteralPath $Incoming).Path
    }

    # Determine Windows platform without touching $IsWindows (read-only in PS7+)
    $OnWindows = ($PSVersionTable.PSEdition -eq 'Desktop') -or ($PSVersionTable.Platform -eq 'Win32NT') -or ($env:OS -like '*Windows*')

    # GUI picker only on Windows PowerShell (Desktop) where WinForms is available
    if ($OnWindows -and ($PSVersionTable.PSEdition -eq 'Desktop')) {
        try {
            Add-Type -AssemblyName System.Windows.Forms
            $dlg = New-Object System.Windows.Forms.OpenFileDialog
            $dlg.Title = "Select Autopilot Tags CSV"
            $dlg.Filter = "CSV files (*.csv)|*.csv|All files (*.*)|*.*"
            $dlg.InitialDirectory = "C:\Staging"
            if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
                return $dlg.FileName
            }
        } catch {
            Write-Verbose "OpenFileDialog unavailable: $($_.Exception.Message)"
        }
    }

    # Fallback: prompt for path
    do {
        $path = Read-Host "Enter full path to CSV (e.g., C:\Staging\tags.csv)"
        if (-not $path) { Write-Host "Path cannot be empty." -ForegroundColor Yellow }
    } while (-not $path -or -not (Test-Path -LiteralPath $path))
    return (Resolve-Path -LiteralPath $path).Path
}

# ----------------- Main -----------------

# Compute platform flag without assigning to $IsWindows
$OnWindows = ($PSVersionTable.PSEdition -eq 'Desktop') -or ($PSVersionTable.Platform -eq 'Win32NT') -or ($env:OS -like '*Windows*')
$Elevated  = Test-IsElevated
if (-not $InstallScope) { $InstallScope = $(if ($Elevated) {'AllUsers'} else {'CurrentUser'}) }

# Ensure log directory exists and start transcript
try {
    $logDir = Split-Path -Path $LogPath -Parent
    if ($logDir -and -not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
    Start-Transcript -Path $LogPath -Append | Out-Null
} catch {}

try {
    Ensure-Tls12
    Ensure-NuGetProvider -Scope $InstallScope
    Ensure-PSGalleryTrusted

    # Core modules
    Ensure-Module -Name Microsoft.Graph -Scope $InstallScope
    Ensure-Module -Name WindowsAutopilotIntune -Scope $InstallScope

    # Connect to Graph with required scopes
    $requiredScopes = @(
        "Device.ReadWrite.All",
        "DeviceManagementServiceConfig.ReadWrite.All",
        "DeviceManagementManagedDevices.ReadWrite.All",
        "Group.ReadWrite.All",
        "GroupMember.ReadWrite.All"
    )

    try {
        $ctx = $null
        if (Get-Command -Name Get-MgContext -ErrorAction SilentlyContinue) {
            $ctx = Get-MgContext -ErrorAction SilentlyContinue
        }

        if (-not $ctx -or -not $ctx.Account) {
            Write-Host "Connecting to Microsoft Graph ..."
            Connect-MgGraph -Scopes ($requiredScopes -join ",") -NoWelcome
        } else {
            $missing = $requiredScopes | Where-Object { $_ -notin $ctx.Scopes }
            if ($missing) {
                Write-Host "Reconnecting to Microsoft Graph to add missing scopes: $($missing -join ', ')"
                Connect-MgGraph -Scopes ($requiredScopes -join ",") -NoWelcome
            }
        }
    } catch {
        throw "Failed to connect to Microsoft Graph: $($_.Exception.Message)"
    }

    # CSV handling
    $CsvFile = Get-CsvFilePath -Incoming $CsvFile
    if (-not (Test-Path -LiteralPath $CsvFile)) { throw "CSV not found at '$CsvFile'." }

    $csv = Import-Csv -Path $CsvFile
    if (-not $csv -or $csv.Count -eq 0) { throw "CSV is empty: '$CsvFile'." }

    # Validate required headers exactly
    $requiredHeaders = @('Serial','GroupTag')
    $headers = $csv[0].PsObject.Properties.Name
    $missingHeaders = $requiredHeaders | Where-Object { $_ -notin $headers }
    if ($missingHeaders) { throw "CSV missing required header(s): $($missingHeaders -join ', ')." }

    Write-Host ("Loaded {0} device record(s) from '{1}'." -f $csv.Count, $CsvFile)

    $success = 0; $fail = 0; $rowNum = 0
    foreach ($row in $csv) {
        $rowNum++
        $serial = ($row.Serial).ToString().Trim()
        $tag    = ($row.GroupTag).ToString().Trim()

        if ([string]::IsNullOrWhiteSpace($serial)) { Write-Warning "Row $rowNum skipped: empty Serial"; $fail++; continue }
        if ([string]::IsNullOrWhiteSpace($tag))    { Write-Warning "Row $rowNum skipped: empty GroupTag (Serial='$serial')"; $fail++; continue }

        Write-Host "[$rowNum/$($csv.Count)] Serial: $serial -> Tag: '$tag' ..."
        try {
            $ap = Get-AutopilotDevice -serial $serial -ErrorAction Stop
            if (-not $ap) { throw "Device not found in Autopilot." }

            Set-AutopilotDevice -id $ap.Id -groupTag $tag -ErrorAction Stop
            Write-Host "   ✓ Updated" -ForegroundColor Green
            $success++
        } catch {
            Write-Warning "   ✗ Failed for Serial '$serial' : $($_.Exception.Message)"
            $fail++
        }
    }

    Write-Host ("Completed. Success: {0}  Failed: {1}" -f $success, $fail)
}
catch {
    Write-Error $_
}
finally {
    try { Stop-Transcript | Out-Null } catch {}
}

# Optional proxy helper:
# [System.Net.WebRequest]::DefaultWebProxy.Credentials = [System.Net.CredentialCache]::DefaultCredentials