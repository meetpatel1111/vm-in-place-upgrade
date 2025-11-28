#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Performs Windows Server in-place upgrade
.DESCRIPTION
    Downloads and initiates Windows Server in-place upgrade using setup.exe
    Supports upgrades like 2012 R2 -> 2016, 2016 -> 2019, 2019 -> 2022
.PARAMETER TargetVersion
    Target Windows Server version (2016, 2019, 2022)
.PARAMETER ISOPath
    Path to Windows Server ISO file (must be accessible from VM)
.PARAMETER UpgradeDrive
    Drive letter for upgrade files (default: D:)
.PARAMETER ProductKey
    Windows Server product key (optional, for retail versions)
.PARAMETER AutoUpgrade
    Automatically start upgrade without confirmation
.EXAMPLE
    .\Start-WindowsServerUpgrade.ps1 -TargetVersion 2022 -ISOPath "D:\WS2022.iso"
.EXAMPLE
    .\Start-WindowsServerUpgrade.ps1 -TargetVersion 2019 -ISOPath "D:\WS2019.iso" -AutoUpgrade
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [ValidateSet("2016", "2019", "2022")]
    [string]$TargetVersion,
    
    [Parameter(Mandatory=$true)]
    [string]$ISOPath,
    
    [Parameter(Mandatory=$false)]
    [string]$UpgradeDrive = "D:",
    
    [Parameter(Mandatory=$false)]
    [string]$ProductKey,
    
    [Parameter(Mandatory=$false)]
    [switch]$AutoUpgrade
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Windows Server In-Place Upgrade" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host ""

# Create log directory
$logDir = "C:\WindowsServerUpgrade"
if (-not (Test-Path $logDir)) {
    New-Item -Path $logDir -ItemType Directory -Force | Out-Null
}

$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$logFile = Join-Path $logDir "upgrade-$timestamp.log"

# Start transcript
Start-Transcript -Path $logFile -Append

Write-Host "Log file: $logFile" -ForegroundColor Gray
Write-Host ""

try {
    # Get current OS info
    Write-Host "[INFO] Current System Information" -ForegroundColor Yellow
    $os = Get-CimInstance Win32_OperatingSystem
    Write-Host "  Current OS: $($os.Caption)" -ForegroundColor Gray
    Write-Host "  Version: $($os.Version)" -ForegroundColor Gray
    Write-Host "  Build: $($os.BuildNumber)" -ForegroundColor Gray
    Write-Host "  Target: Windows Server $TargetVersion" -ForegroundColor Yellow
    Write-Host ""
    
    # Verify ISO exists
    Write-Host "[CHECK] Verifying ISO file..." -ForegroundColor Yellow
    if (-not (Test-Path $ISOPath)) {
        throw "ISO file not found at: $ISOPath"
    }
    Write-Host "  ✓ ISO found: $ISOPath" -ForegroundColor Green
    $isoSize = [math]::Round((Get-Item $ISOPath).Length / 1GB, 2)
    Write-Host "  ISO Size: ${isoSize}GB" -ForegroundColor Gray
    Write-Host ""
    
    # Mount ISO
    Write-Host "[ACTION] Mounting ISO..." -ForegroundColor Yellow
    $mountResult = Mount-DiskImage -ImagePath $ISOPath -PassThru
    $driveLetter = ($mountResult | Get-Volume).DriveLetter
    $setupPath = "${driveLetter}:\setup.exe"
    
    Write-Host "  ✓ ISO mounted to drive ${driveLetter}:" -ForegroundColor Green
    Write-Host "  Setup path: $setupPath" -ForegroundColor Gray
    Write-Host ""
    
    # Verify setup.exe exists
    if (-not (Test-Path $setupPath)) {
        throw "Setup.exe not found in ISO at: $setupPath"
    }
    
    # Create upgrade directory on upgrade drive
    $upgradeWorkDir = Join-Path $UpgradeDrive "WindowsUpgrade"
    if (-not (Test-Path $upgradeWorkDir)) {
        New-Item -Path $upgradeWorkDir -ItemType Directory -Force | Out-Null
    }
    Write-Host "Working directory: $upgradeWorkDir" -ForegroundColor Gray
    Write-Host ""
    
    # Prepare setup arguments
    Write-Host "[PREPARE] Configuring upgrade parameters..." -ForegroundColor Yellow
    
    $setupArgs = @(
        "/auto", "upgrade",
        "/quiet",
        "/DynamicUpdate", "disable",
        "/ShowOOBE", "none",
        "/Telemetry", "disable",
        "/Compat", "IgnoreWarning"
    )
    
    if ($ProductKey) {
        $setupArgs += "/pkey"
        $setupArgs += $ProductKey
        Write-Host "  Using product key: $($ProductKey.Substring(0,5))-*****" -ForegroundColor Gray
    }
    
    Write-Host "  Setup arguments configured" -ForegroundColor Gray
    Write-Host ""
    
    # Display compatibility warning
    Write-Host "==========================================" -ForegroundColor Cyan
    Write-Host "⚠️  IMPORTANT NOTICES" -ForegroundColor Yellow
    Write-Host "==========================================" -ForegroundColor Cyan
    Write-Host "1. This will upgrade Windows Server in-place" -ForegroundColor White
    Write-Host "2. The process will take 30-90 minutes" -ForegroundColor White
    Write-Host "3. The server will reboot multiple times" -ForegroundColor White
    Write-Host "4. Ensure you have valid backups/snapshots" -ForegroundColor White
    Write-Host "5. Applications should be tested for compatibility" -ForegroundColor White
    Write-Host "==========================================" -ForegroundColor Cyan
    Write-Host ""
    
    if (-not $AutoUpgrade) {
        Write-Host "Do you want to proceed with the upgrade? (yes/no): " -ForegroundColor Yellow -NoNewline
        $confirmation = Read-Host
        
        if ($confirmation -ne "yes") {
            Write-Host ""
            Write-Host "Upgrade cancelled by user" -ForegroundColor Yellow
            
            # Dismount ISO
            Dismount-DiskImage -ImagePath $ISOPath | Out-Null
            
            Stop-Transcript
            exit 0
        }
    }
    
    Write-Host ""
    Write-Host "==========================================" -ForegroundColor Cyan
    Write-Host "Starting Windows Server Upgrade" -ForegroundColor Green
    Write-Host "==========================================" -ForegroundColor Cyan
    Write-Host ""
    
    # Create a scheduled task to continue after reboot if needed
    $scriptPath = $PSCommandPath
    if ($scriptPath -and (Test-Path $scriptPath)) {
        # Save continuation script
        $continueScript = @"
Write-Host "Upgrade in progress..." -ForegroundColor Yellow
Write-Host "Check C:\`$WINDOWS.~BT\Sources\Panther\setupact.log for details" -ForegroundColor Gray
"@
        $continueScript | Out-File -FilePath (Join-Path $logDir "continue-upgrade.ps1") -Encoding UTF8
    }
    
    Write-Host "Launching Windows Server Setup..." -ForegroundColor Yellow
    Write-Host "Monitor progress in logs at: C:\`$WINDOWS.~BT\Sources\Panther\" -ForegroundColor Gray
    Write-Host ""
    
    # Start the upgrade process
    $process = Start-Process -FilePath $setupPath -ArgumentList $setupArgs -PassThru -Wait:$false
    
    Write-Host "✓ Setup process started (PID: $($process.Id))" -ForegroundColor Green
    Write-Host ""
    Write-Host "==========================================" -ForegroundColor Cyan
    Write-Host "Upgrade Initiated" -ForegroundColor Green
    Write-Host "==========================================" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "The upgrade is now running. Key files:" -ForegroundColor White
    Write-Host "  - Upgrade log: $logFile" -ForegroundColor Gray
    Write-Host "  - Setup log: C:\`$WINDOWS.~BT\Sources\Panther\setupact.log" -ForegroundColor Gray
    Write-Host "  - Error log: C:\`$WINDOWS.~BT\Sources\Panther\setuperr.log" -ForegroundColor Gray
    Write-Host ""
    Write-Host "The server will reboot multiple times during upgrade." -ForegroundColor Yellow
    Write-Host "Do not interrupt the process." -ForegroundColor Yellow
    Write-Host "==========================================" -ForegroundColor Cyan
    
    # Wait a bit to ensure setup starts
    Start-Sleep -Seconds 10
    
    # Check if setup is still running
    if (Get-Process -Id $process.Id -ErrorAction SilentlyContinue) {
        Write-Host ""
        Write-Host "✓ Setup is running successfully" -ForegroundColor Green
    }
    
    Stop-Transcript
}
catch {
    Write-Host ""
    Write-Host "ERROR: Upgrade failed" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    Write-Host ""
    
    # Try to dismount ISO if mounted
    try {
        if ($ISOPath -and (Get-DiskImage -ImagePath $ISOPath).Attached) {
            Dismount-DiskImage -ImagePath $ISOPath | Out-Null
        }
    } catch {
        # Ignore dismount errors
    }
    
    Stop-Transcript
    throw
}
finally {
    # Note: ISO will remain mounted for setup to use
    Write-Host ""
    Write-Host "Note: ISO remains mounted for upgrade process" -ForegroundColor Gray
}