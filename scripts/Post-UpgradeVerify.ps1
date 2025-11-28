#Requires -Version 5.1
#Requires -RunAsAdministrator
<#
.SYNOPSIS
    Post-upgrade verification for Windows Server
.DESCRIPTION
    Verifies Windows Server upgrade completed successfully
.EXAMPLE
    .\Post-UpgradeVerify.ps1
#>

[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Windows Server Post-Upgrade Verification" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host ""

$verifyPassed = 0
$verifyWarning = 0
$verifyFailed = 0

# Get OS Information
Write-Host "[INFO] Operating System" -ForegroundColor Yellow
$os = Get-CimInstance Win32_OperatingSystem
Write-Host "  Caption: $($os.Caption)" -ForegroundColor Green
Write-Host "  Version: $($os.Version)" -ForegroundColor Gray
Write-Host "  Build: $($os.BuildNumber)" -ForegroundColor Gray
Write-Host "  Architecture: $($os.OSArchitecture)" -ForegroundColor Gray
Write-Host "  Install Date: $($os.InstallDate)" -ForegroundColor Gray
Write-Host "  Last Boot: $($os.LastBootUpTime)" -ForegroundColor Gray
Write-Host ""

# Calculate uptime
$uptime = (Get-Date) - $os.LastBootUpTime
Write-Host "  System Uptime: $([int]$uptime.TotalHours) hours, $($uptime.Minutes) minutes" -ForegroundColor Gray
Write-Host ""

# Check Windows activation status
Write-Host "[CHECK] Windows Activation..." -ForegroundColor Yellow
try {
    $license = Get-CimInstance -ClassName SoftwareLicensingProduct | Where-Object {$_.PartialProductKey -and $_.ApplicationID -eq "55c92734-d682-4d71-983e-d6ec3f16059f"}
    if ($license.LicenseStatus -eq 1) {
        Write-Host "  ✓ Windows is activated" -ForegroundColor Green
        Write-Host "    License Status: Licensed" -ForegroundColor Gray
        $verifyPassed++
    } elseif ($license.LicenseStatus -eq 5) {
        Write-Host "  ⚠ WARNING: Volume Activation (grace period)" -ForegroundColor Yellow
        $verifyWarning++
    } else {
        Write-Host "  ⚠ WARNING: Windows may not be activated" -ForegroundColor Yellow
        Write-Host "    License Status: $($license.LicenseStatus)" -ForegroundColor Gray
        $verifyWarning++
    }
} catch {
    Write-Host "  ⚠ WARNING: Could not verify activation status" -ForegroundColor Yellow
    $verifyWarning++
}
Write-Host ""

# Check disk space
Write-Host "[CHECK] Disk Space..." -ForegroundColor Yellow
$systemDrive = $env:SystemDrive
$drive = Get-PSDrive -Name $systemDrive.TrimEnd(':')
$freeSpaceGB = [math]::Round($drive.Free / 1GB, 2)
$totalSpaceGB = [math]::Round(($drive.Used + $drive.Free) / 1GB, 2)

Write-Host "  System Drive: $systemDrive\" -ForegroundColor Gray
Write-Host "  Total: ${totalSpaceGB}GB" -ForegroundColor Gray
Write-Host "  Free: ${freeSpaceGB}GB" -ForegroundColor Gray

if ($freeSpaceGB -ge 10) {
    Write-Host "  ✓ Adequate disk space" -ForegroundColor Green
    $verifyPassed++
} else {
    Write-Host "  ⚠ WARNING: Low disk space" -ForegroundColor Yellow
    $verifyWarning++
}
Write-Host ""

# Check critical services
Write-Host "[CHECK] Critical Services..." -ForegroundColor Yellow
$criticalServices = @(
    @{Name="EventLog"; DisplayName="Windows Event Log"},
    @{Name="wuauserv"; DisplayName="Windows Update"},
    @{Name="WindowsAzureGuestAgent"; DisplayName="Azure VM Agent"},
    @{Name="RdAgent"; DisplayName="Azure VM Agent (RD)"},
    @{Name="Winmgmt"; DisplayName="Windows Management Instrumentation"}
)

foreach ($svc in $criticalServices) {
    $service = Get-Service -Name $svc.Name -ErrorAction SilentlyContinue
    if ($service) {
        if ($service.Status -eq 'Running') {
            Write-Host "  ✓ $($svc.DisplayName) is running" -ForegroundColor Green
            $verifyPassed++
        } else {
            Write-Host "  ⚠ WARNING: $($svc.DisplayName) is not running" -ForegroundColor Yellow
            $verifyWarning++
        }
    }
}
Write-Host ""

# Check network connectivity
Write-Host "[CHECK] Network Connectivity..." -ForegroundColor Yellow
try {
    $pingResult = Test-Connection -ComputerName "8.8.8.8" -Count 2 -Quiet
    if ($pingResult) {
        Write-Host "  ✓ External network connectivity OK" -ForegroundColor Green
        $verifyPassed++
    } else {
        Write-Host "  ✗ ERROR: No external network connectivity" -ForegroundColor Red
        $verifyFailed++
    }
} catch {
    Write-Host "  ✗ ERROR: Network connectivity check failed" -ForegroundColor Red
    $verifyFailed++
}

# Test DNS resolution
try {
    $dnsResult = Resolve-DnsName -Name "microsoft.com" -ErrorAction Stop
    if ($dnsResult) {
        Write-Host "  ✓ DNS resolution working" -ForegroundColor Green
        $verifyPassed++
    }
} catch {
    Write-Host "  ⚠ WARNING: DNS resolution issue" -ForegroundColor Yellow
    $verifyWarning++
}
Write-Host ""

# Check Windows Update
Write-Host "[CHECK] Windows Update..." -ForegroundColor Yellow
try {
    $updateSession = New-Object -ComObject Microsoft.Update.Session
    $updateSearcher = $updateSession.CreateUpdateSearcher()
    Write-Host "  ✓ Windows Update service accessible" -ForegroundColor Green
    $verifyPassed++
} catch {
    Write-Host "  ⚠ WARNING: Could not access Windows Update" -ForegroundColor Yellow
    $verifyWarning++
}
Write-Host ""

# Check for failed Windows features
Write-Host "[CHECK] Windows Features..." -ForegroundColor Yellow
try {
    $features = Get-WindowsFeature | Where-Object {$_.InstallState -eq 'InstallPending' -or $_.InstallState -eq 'UninstallPending'}
    if ($features) {
        Write-Host "  ⚠ WARNING: Features with pending operations:" -ForegroundColor Yellow
        foreach ($feature in $features) {
            Write-Host "    - $($feature.DisplayName): $($feature.InstallState)" -ForegroundColor Gray
        }
        $verifyWarning++
    } else {
        Write-Host "  ✓ No pending feature operations" -ForegroundColor Green
        $verifyPassed++
    }
} catch {
    Write-Host "  Unable to check features (may not be Server OS)" -ForegroundColor Gray
}
Write-Host ""

# Check Event Log for critical errors (last 24 hours)
Write-Host "[CHECK] System Event Log (last 24 hours)..." -ForegroundColor Yellow
try {
    $criticalEvents = Get-WinEvent -FilterHashtable @{
        LogName='System'
        Level=1  # Critical
        StartTime=(Get-Date).AddHours(-24)
    } -MaxEvents 10 -ErrorAction SilentlyContinue
    
    if ($criticalEvents) {
        Write-Host "  ⚠ WARNING: $($criticalEvents.Count) critical event(s) found" -ForegroundColor Yellow
        $verifyWarning++
        
        foreach ($event in $criticalEvents | Select-Object -First 5) {
            Write-Host "    Event ID $($event.Id): $($event.Message.Substring(0, [Math]::Min(100, $event.Message.Length)))..." -ForegroundColor Gray
        }
    } else {
        Write-Host "  ✓ No critical events in last 24 hours" -ForegroundColor Green
        $verifyPassed++
    }
} catch {
    Write-Host "  Could not check event log" -ForegroundColor Gray
}
Write-Host ""

# Check installed roles/features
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
    Write-Host "  Unable to enumerate roles" -ForegroundColor Gray
}
Write-Host ""

# Check old Windows installation
Write-Host "[INFO] Old Windows Installation..." -ForegroundColor Yellow
$oldWindows = "$systemDrive\Windows.old"
if (Test-Path $oldWindows) {
    $oldSize = [math]::Round((Get-ChildItem $oldWindows -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum / 1GB, 2)
    Write-Host "  Windows.old folder found: ${oldSize}GB" -ForegroundColor Gray
    Write-Host "  You can remove it after verification using:" -ForegroundColor Gray
    Write-Host "    cleanmgr.exe /d $systemDrive" -ForegroundColor Gray
} else {
    Write-Host "  No Windows.old folder found" -ForegroundColor Gray
}
Write-Host ""

# Check upgrade logs
Write-Host "[INFO] Upgrade Log Files..." -ForegroundColor Yellow
$logPaths = @(
    "C:\WindowsServerUpgrade",
    "C:\`$WINDOWS.~BT\Sources\Panther",
    "C:\Windows\Panther"
)

foreach ($logPath in $logPaths) {
    if (Test-Path $logPath) {
        Write-Host "  Log location: $logPath" -ForegroundColor Gray
        $logFiles = Get-ChildItem -Path $logPath -Filter "*.log" -ErrorAction SilentlyContinue | Select-Object -First 3
        foreach ($log in $logFiles) {
            Write-Host "    - $($log.Name) ($([math]::Round($log.Length / 1MB, 2))MB)" -ForegroundColor Gray
        }
    }
}
Write-Host ""

# Summary
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Verification Summary" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Passed:   $verifyPassed checks" -ForegroundColor Green
Write-Host "Warnings: $verifyWarning checks" -ForegroundColor Yellow
Write-Host "Failed:   $verifyFailed checks" -ForegroundColor Red
Write-Host ""

if ($verifyFailed -gt 0) {
    Write-Host "❌ CRITICAL: Some verification checks failed" -ForegroundColor Red
    Write-Host "   Please review and address the failed checks" -ForegroundColor Yellow
    Write-Host "==========================================" -ForegroundColor Cyan
    exit 1
} elseif ($verifyWarning -gt 0) {
    Write-Host "⚠️  WARNING: Some checks have warnings" -ForegroundColor Yellow
    Write-Host "   Review warnings and ensure system is functioning correctly" -ForegroundColor Yellow
    Write-Host "==========================================" -ForegroundColor Cyan
    exit 0
} else {
    Write-Host "✅ All verification checks passed" -ForegroundColor Green
    Write-Host "   Upgrade completed successfully!" -ForegroundColor Green
    Write-Host "==========================================" -ForegroundColor Cyan
    exit 0
}

Write-Host ""
Write-Host "Recommended Next Steps:" -ForegroundColor Cyan
Write-Host "1. Test all applications and services" -ForegroundColor White
Write-Host "2. Run Windows Update to get latest patches" -ForegroundColor White
Write-Host "3. Review event logs for any issues" -ForegroundColor White
Write-Host "4. Clean up Windows.old after verification (if exists)" -ForegroundColor White
Write-Host "5. Remove upgrade disk after successful verification" -ForegroundColor White
Write-Host "==========================================" -ForegroundColor Cyan