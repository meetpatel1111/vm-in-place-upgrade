#Requires -Version 5.1
<#
.SYNOPSIS
    Creates snapshots of all VM disks before upgrade
.DESCRIPTION
    Creates snapshots of OS disk and all data disks for backup before Windows Server upgrade
.PARAMETER ResourceGroupName
    Azure Resource Group name
.PARAMETER VMName
    Virtual Machine name
.PARAMETER SnapshotPrefix
    Prefix for snapshot names (default: snapshot)
.EXAMPLE
    .\Create-VMSnapshot.ps1 -ResourceGroupName "prod-rg" -VMName "win-server-01"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [string]$ResourceGroupName,
    
    [Parameter(Mandatory=$true)]
    [string]$VMName,
    
    [Parameter(Mandatory=$false)]
    [string]$SnapshotPrefix = "snapshot"
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Creating VM Snapshots" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host ""

$timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
$snapshots = @()

try {
    # Get VM details
    Write-Host "Fetching VM details..." -ForegroundColor Green
    $vm = Get-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName -ErrorAction Stop
    
    $location = $vm.Location
    Write-Host "VM: $VMName" -ForegroundColor Yellow
    Write-Host "Location: $location" -ForegroundColor Yellow
    Write-Host ""
    
    # Create snapshot of OS disk
    Write-Host "Creating snapshot of OS disk..." -ForegroundColor Green
    $osDiskId = $vm.StorageProfile.OsDisk.ManagedDisk.Id
    $osDiskName = $vm.StorageProfile.OsDisk.Name
    
    Write-Host "  OS Disk: $osDiskName" -ForegroundColor Gray
    
    $osSnapshotName = "$SnapshotPrefix-$VMName-osdisk-$timestamp"
    $osSnapshotConfig = New-AzSnapshotConfig `
        -SourceUri $osDiskId `
        -Location $location `
        -CreateOption Copy `
        -Tag @{
            VMName = $VMName
            DiskType = "OS"
            OriginalDisk = $osDiskName
            CreatedBy = "InPlaceUpgrade"
            CreatedDate = (Get-Date -Format "yyyy-MM-ddTHH:mm:ssZ")
        }
    
    $osSnapshot = New-AzSnapshot `
        -ResourceGroupName $ResourceGroupName `
        -SnapshotName $osSnapshotName `
        -Snapshot $osSnapshotConfig `
        -ErrorAction Stop
    
    Write-Host "  ✓ OS Disk snapshot created: $osSnapshotName" -ForegroundColor Green
    
    $snapshots += @{
        Name = $osSnapshotName
        Id = $osSnapshot.Id
        DiskType = "OS"
        OriginalDisk = $osDiskName
    }
    
    # Create snapshots of data disks
    if ($vm.StorageProfile.DataDisks.Count -gt 0) {
        Write-Host ""
        Write-Host "Creating snapshots of data disks..." -ForegroundColor Green
        
        foreach ($dataDisk in $vm.StorageProfile.DataDisks) {
            $dataDiskId = $dataDisk.ManagedDisk.Id
            $dataDiskName = $dataDisk.Name
            $lun = $dataDisk.Lun
            
            Write-Host "  Data Disk: $dataDiskName (LUN: $lun)" -ForegroundColor Gray
            
            $dataSnapshotName = "$SnapshotPrefix-$VMName-datadisk-lun$lun-$timestamp"
            $dataSnapshotConfig = New-AzSnapshotConfig `
                -SourceUri $dataDiskId `
                -Location $location `
                -CreateOption Copy `
                -Tag @{
                    VMName = $VMName
                    DiskType = "Data"
                    LUN = $lun
                    OriginalDisk = $dataDiskName
                    CreatedBy = "InPlaceUpgrade"
                    CreatedDate = (Get-Date -Format "yyyy-MM-ddTHH:mm:ssZ")
                }
            
            $dataSnapshot = New-AzSnapshot `
                -ResourceGroupName $ResourceGroupName `
                -SnapshotName $dataSnapshotName `
                -Snapshot $dataSnapshotConfig `
                -ErrorAction Stop
            
            Write-Host "  ✓ Data Disk snapshot created: $dataSnapshotName" -ForegroundColor Green
            
            $snapshots += @{
                Name = $dataSnapshotName
                Id = $dataSnapshot.Id
                DiskType = "Data"
                LUN = $lun
                OriginalDisk = $dataDiskName
            }
        }
    }
    
    # Output summary
    Write-Host ""
    Write-Host "==========================================" -ForegroundColor Cyan
    Write-Host "Snapshots Created Successfully!" -ForegroundColor Green
    Write-Host "==========================================" -ForegroundColor Cyan
    Write-Host "Total Snapshots: $($snapshots.Count)" -ForegroundColor Yellow
    Write-Host ""
    
    foreach ($snapshot in $snapshots) {
        Write-Host "✓ $($snapshot.Name)" -ForegroundColor Green
        Write-Host "  Type: $($snapshot.DiskType)" -ForegroundColor Gray
        Write-Host "  Original: $($snapshot.OriginalDisk)" -ForegroundColor Gray
        if ($snapshot.LUN) {
            Write-Host "  LUN: $($snapshot.LUN)" -ForegroundColor Gray
        }
        Write-Host ""
    }
    
    Write-Host "IMPORTANT: Keep these snapshots until upgrade is verified successful" -ForegroundColor Yellow
    Write-Host "==========================================" -ForegroundColor Cyan
    
    # Export snapshot information
    $snapshotInfo = @{
        VMName = $VMName
        ResourceGroup = $ResourceGroupName
        CreatedDate = (Get-Date -Format "yyyy-MM-ddTHH:mm:ssZ")
        Snapshots = $snapshots
    }
    
    $snapshotInfo | ConvertTo-Json -Depth 3 | Out-File "vm-snapshots-info.json" -Encoding UTF8
    Write-Host ""
    Write-Host "Snapshot information saved to: vm-snapshots-info.json" -ForegroundColor Gray
    
    return $snapshotInfo
}
catch {
    Write-Host ""
    Write-Host "ERROR: Failed to create snapshots" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    throw
}