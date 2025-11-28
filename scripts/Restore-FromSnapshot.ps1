#Requires -Version 5.1
<#
.SYNOPSIS
    Restores VM from snapshots created before upgrade
.DESCRIPTION
    Creates new disks from snapshots and attaches them to the VM (rollback)
.PARAMETER ResourceGroupName
    Azure Resource Group name
.PARAMETER VMName
    Virtual Machine name
.PARAMETER SnapshotInfoPath
    Path to vm-snapshots-info.json file
.PARAMETER RestoreDataDisks
    Also restore data disks (default: $true)
.EXAMPLE
    .\Restore-FromSnapshot.ps1 -ResourceGroupName "prod-rg" -VMName "win-server-01" -SnapshotInfoPath "vm-snapshots-info.json"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [string]$ResourceGroupName,
    
    [Parameter(Mandatory=$true)]
    [string]$VMName,
    
    [Parameter(Mandatory=$false)]
    [string]$SnapshotInfoPath = "vm-snapshots-info.json",
    
    [Parameter(Mandatory=$false)]
    [bool]$RestoreDataDisks = $true
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "ROLLBACK WARNING" -ForegroundColor Red
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "This will restore VM disks from snapshots" -ForegroundColor Yellow
Write-Host "VM: $VMName" -ForegroundColor Yellow
Write-Host "Resource Group: $ResourceGroupName" -ForegroundColor Yellow
Write-Host ""
Write-Host "This operation will:" -ForegroundColor White
Write-Host "1. Stop and deallocate the VM" -ForegroundColor White
Write-Host "2. Create new disks from snapshots" -ForegroundColor White
Write-Host "3. Replace current disks with restored disks" -ForegroundColor White
Write-Host "4. Start the VM" -ForegroundColor White
Write-Host ""

$confirmation = Read-Host "Type 'YES' to proceed with rollback"

if ($confirmation -ne "YES") {
    Write-Host ""
    Write-Host "Rollback cancelled" -ForegroundColor Yellow
    exit 0
}

Write-Host ""
Write-Host "Starting rollback process..." -ForegroundColor Green
Write-Host ""

try {
    # Load snapshot information
    if (-not (Test-Path $SnapshotInfoPath)) {
        throw "Snapshot info file not found: $SnapshotInfoPath"
    }
    
    Write-Host "Loading snapshot information..." -ForegroundColor Yellow
    $snapshotInfo = Get-Content $SnapshotInfoPath | ConvertFrom-Json
    
    Write-Host "  Found $($snapshotInfo.Snapshots.Count) snapshot(s)" -ForegroundColor Gray
    Write-Host "  Created: $($snapshotInfo.CreatedDate)" -ForegroundColor Gray
    Write-Host ""
    
    # Get VM details
    Write-Host "Fetching VM details..." -ForegroundColor Yellow
    $vm = Get-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName -ErrorAction Stop
    $location = $vm.Location
    
    # Stop and deallocate VM
    Write-Host ""
    Write-Host "Stopping VM..." -ForegroundColor Yellow
    Stop-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName -Force | Out-Null
    Write-Host "  ✓ VM stopped and deallocated" -ForegroundColor Green
    
    # Create snapshot of current (failed) disks for forensics
    Write-Host ""
    Write-Host "Creating snapshot of failed OS disk for forensics..." -ForegroundColor Yellow
    $failedTimestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $failedOSDiskId = $vm.StorageProfile.OsDisk.ManagedDisk.Id
    $failedOSDiskName = $vm.StorageProfile.OsDisk.Name
    
    $failedSnapshotName = "failed-$failedOSDiskName-$failedTimestamp"
    $failedSnapshotConfig = New-AzSnapshotConfig `
        -SourceUri $failedOSDiskId `
        -Location $location `
        -CreateOption Copy `
        -Tag @{
            VMName = $VMName
            Type = "FailedUpgrade"
            CreatedBy = "Rollback"
            CreatedDate = (Get-Date -Format "yyyy-MM-ddTHH:mm:ssZ")
        }
    
    New-AzSnapshot `
        -ResourceGroupName $ResourceGroupName `
        -SnapshotName $failedSnapshotName `
        -Snapshot $failedSnapshotConfig | Out-Null
    
    Write-Host "  ✓ Failed disk snapshot: $failedSnapshotName" -ForegroundColor Green
    
    # Restore OS disk
    Write-Host ""
    Write-Host "Restoring OS disk from snapshot..." -ForegroundColor Yellow
    
    $osSnapshot = $snapshotInfo.Snapshots | Where-Object {$_.DiskType -eq "OS"}
    if (-not $osSnapshot) {
        throw "OS disk snapshot not found in snapshot info"
    }
    
    Write-Host "  Source snapshot: $($osSnapshot.Name)" -ForegroundColor Gray
    
    $snapshot = Get-AzSnapshot -ResourceGroupName $ResourceGroupName -SnapshotName $osSnapshot.Name
    
    $newOSDiskName = "$($osSnapshot.OriginalDisk)-restored-$failedTimestamp"
    $diskConfig = New-AzDiskConfig `
        -Location $location `
        -SourceResourceId $snapshot.Id `
        -CreateOption Copy `
        -Tag @{
            VMName = $VMName
            RestoredFrom = $osSnapshot.Name
            OriginalDisk = $osSnapshot.OriginalDisk
            CreatedBy = "Rollback"
        }
    
    Write-Host "  Creating new OS disk: $newOSDiskName" -ForegroundColor Gray
    $newOSDisk = New-AzDisk -ResourceGroupName $ResourceGroupName -DiskName $newOSDiskName -Disk $diskConfig
    
    Write-Host "  Attaching restored OS disk to VM..." -ForegroundColor Gray
    Set-AzVMOSDisk -VM $vm -ManagedDiskId $newOSDisk.Id -Name $newOSDiskName | Out-Null
    
    Write-Host "  ✓ OS disk restored" -ForegroundColor Green
    
    # Restore data disks if requested
    if ($RestoreDataDisks) {
        $dataSnapshots = $snapshotInfo.Snapshots | Where-Object {$_.DiskType -eq "Data"}
        
        if ($dataSnapshots) {
            Write-Host ""
            Write-Host "Restoring data disks from snapshots..." -ForegroundColor Yellow
            
            foreach ($dataSnapshot in $dataSnapshots) {
                Write-Host "  Processing: $($dataSnapshot.Name)" -ForegroundColor Gray
                
                $snapshot = Get-AzSnapshot -ResourceGroupName $ResourceGroupName -SnapshotName $dataSnapshot.Name
                
                $newDataDiskName = "$($dataSnapshot.OriginalDisk)-restored-$failedTimestamp"
                $diskConfig = New-AzDiskConfig `
                    -Location $location `
                    -SourceResourceId $snapshot.Id `
                    -CreateOption Copy `
                    -Tag @{
                        VMName = $VMName
                        RestoredFrom = $dataSnapshot.Name
                        OriginalDisk = $dataSnapshot.OriginalDisk
                        LUN = $dataSnapshot.LUN
                        CreatedBy = "Rollback"
                    }
                
                Write-Host "    Creating new data disk: $newDataDiskName" -ForegroundColor Gray
                $newDataDisk = New-AzDisk -ResourceGroupName $ResourceGroupName -DiskName $newDataDiskName -Disk $diskConfig
                
                # Remove existing data disk at this LUN
                $existingDataDisk = $vm.StorageProfile.DataDisks | Where-Object {$_.Lun -eq $dataSnapshot.LUN}
                if ($existingDataDisk) {
                    Remove-AzVMDataDisk -VM $vm -Name $existingDataDisk.Name | Out-Null
                }
                
                Write-Host "    Attaching restored data disk to VM (LUN: $($dataSnapshot.LUN))..." -ForegroundColor Gray
                Add-AzVMDataDisk -VM $vm -Name $newDataDiskName -ManagedDiskId $newDataDisk.Id -Lun $dataSnapshot.LUN -CreateOption Attach | Out-Null
                
                Write-Host "    ✓ Data disk restored (LUN: $($dataSnapshot.LUN))" -ForegroundColor Green
            }
        }
    }
    
    # Update VM configuration
    Write-Host ""
    Write-Host "Updating VM configuration..." -ForegroundColor Yellow
    Update-AzVM -ResourceGroupName $ResourceGroupName -VM $vm | Out-Null
    Write-Host "  ✓ VM configuration updated" -ForegroundColor Green
    
    # Start VM
    Write-Host ""
    Write-Host "Starting VM..." -ForegroundColor Yellow
    Start-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName | Out-Null
    
    Write-Host "  ✓ VM started" -ForegroundColor Green
    Write-Host ""
    Write-Host "Waiting for VM to be fully running..." -ForegroundColor Gray
    Start-Sleep -Seconds 30
    
    # Get VM status
    $vmStatus = Get-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName -Status
    $powerState = $vmStatus.Statuses | Where-Object {$_.Code -like "PowerState/*"}
    
    # Output summary
    Write-Host ""
    Write-Host "==========================================" -ForegroundColor Cyan
    Write-Host "Rollback Completed Successfully!" -ForegroundColor Green
    Write-Host "==========================================" -ForegroundColor Cyan
    Write-Host "VM Status: $($powerState.DisplayStatus)" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Restored Disks:" -ForegroundColor White
    Write-Host "  - OS Disk: $newOSDiskName" -ForegroundColor Gray
    
    if ($RestoreDataDisks -and $dataSnapshots) {
        foreach ($dataSnapshot in $dataSnapshots) {
            Write-Host "  - Data Disk (LUN $($dataSnapshot.LUN)): $($dataSnapshot.OriginalDisk)-restored-$failedTimestamp" -ForegroundColor Gray
        }
    }
    
    Write-Host ""
    Write-Host "Failed Disk Snapshots (for forensics):" -ForegroundColor White
    Write-Host "  - $failedSnapshotName" -ForegroundColor Gray
    Write-Host ""
    Write-Host "Old Disks (can be deleted after verification):" -ForegroundColor White
    Write-Host "  - $failedOSDiskName" -ForegroundColor Gray
    Write-Host ""
    Write-Host "IMPORTANT:" -ForegroundColor Yellow
    Write-Host "1. Verify VM is working correctly" -ForegroundColor White
    Write-Host "2. Test all applications and services" -ForegroundColor White
    Write-Host "3. After verification, delete old disks manually" -ForegroundColor White
    Write-Host "==========================================" -ForegroundColor Cyan
}
catch {
    Write-Host ""
    Write-Host "ERROR: Rollback failed" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    Write-Host ""
    Write-Host "VM may be in an inconsistent state." -ForegroundColor Yellow
    Write-Host "Please check Azure Portal for VM status." -ForegroundColor Yellow
    throw
}