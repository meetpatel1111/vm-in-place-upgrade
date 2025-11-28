#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Pre-upgrade validation for Windows Server
.DESCRIPTION
    Checks system readiness before performing in-place upgrade
.EXAMPLE
    .\Pre-UpgradeCheck.ps1
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Windows Server Pre-Upgrade Check" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host ""

$checksPassed = 0
$checksWarning = 0
$checksFailed = 0

# Check if running as Administrator
Write-Host "[CHECK] Administrator privileges..." -ForegroundColor Yellow
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if ($isAdmin) {
    Write-Host "  ✓ Running as Administrator" -ForegroundColor Green
    $checksPassed++
} else {
    Write-Host "  ✗ ERROR: Must run as Administrator" -ForegroundColor Red
    $checksFailed++
}

# Get OS Information
Write-Host ""
Write-Host "[INFO] Current Operating System" -ForegroundColor Yellow
$os = Get-CimInstance Win32_OperatingSystem
Write-Host "  Caption: $($os.Caption)" -ForegroundColor Gray
Write-Host "  Version: $($os.Version)" -ForegroundColor Gray
Write-Host "  Build: $($os.BuildNumber)" -ForegroundColor Gray
Write-Host "  Architecture: $($os.OSArchitecture)" -ForegroundColor Gray
Write-Host "  Install Date: $($os.InstallDate)" -ForegroundColor Gray

# Check disk space
Write-Host ""
Write-Host "[CHECK] Disk space..." -ForegroundColor Yellow
$systemDrive = $env:SystemDrive
$drive = Get-PSDrive -Name $systemDrive.TrimEnd(':')
$freeSpaceGB = [math]::Round($drive.Free / 1GB, 2)
$totalSpaceGB = [math]::Round(($drive.Used + $drive.Free) / 1GB, 2)
$usedSpaceGB = [math]::Round($drive.Used / 1GB, 2)

Write-Host "  System Drive: $systemDrive" -ForegroundColor Gray
Write-Host "  Total Space: ${totalSpaceGB}GB" -ForegroundColor Gray
Write-Host "  Used Space: ${usedSpaceGB}GB" -ForegroundColor Gray
Write-Host "  Free Space: ${freeSpaceGB}GB" -ForegroundColor Gray

if ($freeSpaceGB -ge 32) {
    Write-Host "  ✓ Sufficient disk space (minimum 32GB required)" -ForegroundColor Green
    $checksPassed++
} elseif ($freeSpaceGB -ge 20) {
    Write-Host "  ⚠ WARNING: Low disk space (${freeSpaceGB}GB available, 32GB+ recommended)" -ForegroundColor Yellow
    $checksWarning++
} else {
    Write-Host "  ✗ ERROR: Insufficient disk space (${freeSpaceGB}GB available, 32GB minimum)" -ForegroundColor Red
    $checksFailed++
}

# Check memory
Write-Host ""
Write-Host "[CHECK] Memory..." -ForegroundColor Yellow
$memory = Get-CimInstance Win32_ComputerSystem
$totalMemoryGB = [math]::Round($memory.TotalPhysicalMemory / 1GB, 2)
Write-Host "  Total Memory: ${totalMemoryGB}GB" -ForegroundColor Gray

if ($totalMemoryGB -ge 4) {
    Write-Host "  ✓ Sufficient memory (minimum 2GB required)" -ForegroundColor Green
    $checksPassed++
} elseif ($totalMemoryGB -ge 2) {
    Write-Host "  ⚠ WARNING: Low memory (${totalMemoryGB}GB available, 4GB+ recommended)" -ForegroundColor Yellow
    $checksWarning++
} else {
    Write-Host "  ✗ ERROR: Insufficient memory (${totalMemoryGB}GB available, 2GB minimum)" -ForegroundColor Red
    $checksFailed++
}

# Check Windows Update service
Write-Host ""
Write-Host "[CHECK] Windows Update service..." -ForegroundColor Yellow
$wuService = Get-Service -Name wuauserv
if ($wuService.Status -eq 'Running') {
    Write-Host "  ✓ Windows Update service is running" -ForegroundColor Green
    $checksPassed++
} else {
    Write-Host "  ⚠ WARNING: Windows Update service is not running" -ForegroundColor Yellow
    $checksWarning++
}

# Check for pending reboot
Write-Host ""
Write-Host "[CHECK] Pending reboot..." -ForegroundColor Yellow
$pendingReboot = $false

# Check registry keys for pending reboot
$regKeys = @(
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending",
    "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired",
    "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager"
)

foreach ($key in $regKeys) {
    if (Test-Path $key) {
        if ($key -match "Session Manager") {
            $value = Get-ItemProperty -Path $key -Name "PendingFileRenameOperations" -ErrorAction SilentlyContinue
            if ($value) {
                $pendingReboot = $true
                break
            }
        } else {
            $pendingReboot = $true
            break
        }
    }
}

if ($pendingReboot) {
    Write-Host "  ⚠ WARNING: System has pending reboot" -ForegroundColor Yellow
    Write-Host "    Recommendation: Reboot before upgrade" -ForegroundColor Yellow
    $checksWarning++
} else {
    Write-Host "  ✓ No pending reboot" -ForegroundColor Green
    $checksPassed++
}

# Check Azure VM Agent
Write-Host ""
Write-Host "[CHECK] Azure VM Agent..." -ForegroundColor Yellow
$waagent = Get-Service -Name "WindowsAzureGuestAgent" -ErrorAction SilentlyContinue
if ($waagent -and $waagent.Status -eq 'Running') {
    Write-Host "  ✓ Azure VM Agent is running" -ForegroundColor Green
    $checksPassed++
} else {
    Write-Host "  ⚠ WARNING: Azure VM Agent not detected or not running" -ForegroundColor Yellow
    $checksWarning++
}

# Check network connectivity
Write-Host ""
Write-Host "[CHECK] Network connectivity..." -ForegroundColor Yellow
try {
    $pingResult = Test-Connection -ComputerName "8.8.8.8" -Count 2 -Quiet
    if ($pingResult) {
        Write-Host "  ✓ Network connectivity OK" -ForegroundColor Green
        $checksPassed++
    } else {
        Write-Host "  ✗ ERROR: No network connectivity" -ForegroundColor Red
        $checksFailed++
    }
} catch {
    Write-Host "  ✗ ERROR: Network connectivity check failed" -ForegroundColor Red
    $checksFailed++
}

# Check for installed roles and features
Write-Host ""
Write-Host "[INFO] Installed Server Roles" -ForegroundColor Yellow
try {
    $roles = Get-WindowsFeature | Where-Object {$_.Installed -eq $true -and $_.FeatureType -eq 'Role'}
    if ($roles) {
        foreach ($role in $roles) {
            Write-Host "  - $($role.DisplayName)" -ForegroundColor Gray
        }
    } else {
        Write-Host "  No roles installed" -ForegroundColor Gray
    }
} catch {
    Write-Host "  Unable to query roles (may not be Server OS)" -ForegroundColor Gray
}

# Check antivirus status
Write-Host ""
Write-Host "[INFO] Windows Defender status" -ForegroundColor Yellow
try {
    $defender = Get-MpComputerStatus -ErrorAction SilentlyContinue
    if ($defender) {
        Write-Host "  Real-time Protection: $($defender.RealTimeProtectionEnabled)" -ForegroundColor Gray
        Write-Host "  Antivirus Signature: $($defender.AntivirusSignatureLastUpdated)" -ForegroundColor Gray
    }
} catch {
    Write-Host "  Windows Defender status unavailable" -ForegroundColor Gray
}

# Check system uptime
Write-Host ""
Write-Host "[INFO] System uptime" -ForegroundColor Yellow
$uptime = (Get-Date) - $os.LastBootUpTime
Write-Host "  Last Boot: $($os.LastBootUpTime)" -ForegroundColor Gray
Write-Host "  Uptime: $([int]$uptime.TotalDays) days, $($uptime.Hours) hours" -ForegroundColor Gray

# Check available upgrade disk
Write-Host ""
Write-Host "[CHECK] Upgrade data disk..." -ForegroundColor Yellow
$dataDisks = Get-Disk | Where-Object {$_.PartitionStyle -ne 'RAW' -and $_.Number -ne 0}
if ($dataDisks) {
    Write-Host "  Available data disks:" -ForegroundColor Gray
    foreach ($disk in $dataDisks) {
        $sizeGB = [math]::Round($disk.Size / 1GB, 2)
        Write-Host "    Disk $($disk.Number): ${sizeGB}GB" -ForegroundColor Gray
    }
    Write-Host "  ✓ Data disk(s) available for upgrade files" -ForegroundColor Green
    $checksPassed++
} else {
    Write-Host "  ⚠ WARNING: No additional data disk found" -ForegroundColor Yellow
    Write-Host "    Recommendation: Create and attach upgrade disk before proceeding" -ForegroundColor Yellow
    $checksWarning++
}

# Summary
Write-Host ""
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Pre-Upgrade Check Summary" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Passed:   $checksPassed checks" -ForegroundColor Green
Write-Host "Warnings: $checksWarning checks" -ForegroundColor Yellow
Write-Host "Failed:   $checksFailed checks" -ForegroundColor Red
Write-Host ""

if ($checksFailed -gt 0) {
    Write-Host "❌ RECOMMENDATION: Fix failed checks before proceeding with upgrade" -ForegroundColor Red
    Write-Host "==========================================" -ForegroundColor Cyan
    exit 1
} elseif ($checksWarning -gt 0) {
    Write-Host "⚠️  RECOMMENDATION: Review warnings before proceeding with upgrade" -ForegroundColor Yellow
    Write-Host "==========================================" -ForegroundColor Cyan
    exit 0
} else {
    Write-Host "✅ System ready for upgrade" -ForegroundColor Green
    Write-Host "==========================================" -ForegroundColor Cyan
    exit 0
}