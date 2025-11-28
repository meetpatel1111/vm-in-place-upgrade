#Requires -Version 5.1
<#
.SYNOPSIS
    Creates a new data disk for Windows Server in-place upgrade
.DESCRIPTION
    Creates and attaches a data disk to the VM for storing upgrade files
    This disk will be used for the in-place upgrade process
.PARAMETER ResourceGroupName
    Azure Resource Group name
.PARAMETER VMName
    Virtual Machine name
.PARAMETER DiskSizeGB
    Size of the upgrade disk in GB (default: 127GB)
.PARAMETER DiskName
    Name for the upgrade disk (optional)
.EXAMPLE
    .\Create-UpgradeDisk.ps1 -ResourceGroupName "prod-rg" -VMName "win-server-01"
#>

[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [string]$ResourceGroupName,
    
    [Parameter(Mandatory=$true)]
    [string]$VMName,
    
    [Parameter(Mandatory=$false)]
    [int]$DiskSizeGB = 127,
    
    [Parameter(Mandatory=$false)]
    [string]$DiskName
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Write-Host "==========================================" -ForegroundColor Cyan
Write-Host "Creating Upgrade Disk for Windows Server" -ForegroundColor Cyan
Write-Host "==========================================" -ForegroundColor Cyan
Write-Host ""

# Generate disk name if not provided
if ([string]::IsNullOrEmpty($DiskName)) {
    $timestamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $DiskName = "$VMName-upgrade-disk-$timestamp"
}

Write-Host "VM Name: $VMName" -ForegroundColor Yellow
Write-Host "Resource Group: $ResourceGroupName" -ForegroundColor Yellow
Write-Host "Upgrade Disk Name: $DiskName" -ForegroundColor Yellow
Write-Host "Disk Size: ${DiskSizeGB}GB" -ForegroundColor Yellow
Write-Host ""

try {
    # Get VM details
    Write-Host "Fetching VM details..." -ForegroundColor Green
    $vm = Get-AzVM -ResourceGroupName $ResourceGroupName -Name $VMName -ErrorAction Stop
    
    $location = $vm.Location
    $vmSize = $vm.HardwareProfile.VmSize
    
    Write-Host "Location: $location" -ForegroundColor Gray
    Write-Host "VM Size: $vmSize" -ForegroundColor Gray
    
    # Determine appropriate disk SKU based on VM capabilities
    Write-Host ""
    Write-Host "Determining disk SKU..." -ForegroundColor Green
    
    # Check if VM supports Premium SSD
    $diskSku = "StandardSSD_LRS"  # Default to Standard SSD
    
    if ($vmSize -match "s$" -or $vmSize -match "_v\d+$") {
        # VM likely supports Premium SSD
        $diskSku = "Premium_LRS"
        Write-Host "Using Premium SSD (VM supports premium storage)" -ForegroundColor Gray
    } else {
        Write-Host "Using Standard SSD" -ForegroundColor Gray
    }
    
    # Create disk configuration
    Write-Host ""
    Write-Host "Creating disk configuration..." -ForegroundColor Green
    
    $diskConfig = New-AzDiskConfig `
        -SkuName $diskSku `
        -Location $location `
        -CreateOption Empty `
        -DiskSizeGB $DiskSizeGB `
        -Tag @{
            Purpose = "WindowsServerUpgrade"
            VMName = $VMName
            CreatedBy = "InPlaceUpgrade"
            CreatedDate = (Get-Date -Format "yyyy-MM-ddTHH:mm:ssZ")
        }
    
    # Create the managed disk
    Write-Host "Creating managed disk..." -ForegroundColor Green
    $disk = New-AzDisk `
        -ResourceGroupName $ResourceGroupName `
        -DiskName $DiskName `
        -Disk $diskConfig `
        -ErrorAction Stop
    
    Write-Host "✓ Disk created successfully" -ForegroundColor Green
    Write-Host "  Disk ID: $($disk.Id)" -ForegroundColor Gray
    
    # Attach disk to VM
    Write-Host ""
    Write-Host "Attaching disk to VM..." -ForegroundColor Green
    
    # Find next available LUN
    $existingLuns = $vm.StorageProfile.DataDisks | Select-Object -ExpandProperty Lun
    $nextLun = 0
    while ($existingLuns -contains $nextLun) {
        $nextLun++
    }
    
    Write-Host "Using LUN: $nextLun" -ForegroundColor Gray
    
    # Attach the disk
    $vm = Add-AzVMDataDisk `
        -VM $vm `
        -Name $DiskName `
        -CreateOption Attach `
        -ManagedDiskId $disk.Id `
        -Lun $nextLun `
        -ErrorAction Stop
    
    # Update VM
    $updateResult = Update-AzVM `
        -ResourceGroupName $ResourceGroupName `
        -VM $vm `
        -ErrorAction Stop
    
    if ($updateResult.IsSuccessStatusCode) {
        Write-Host "✓ Disk attached successfully to VM" -ForegroundColor Green
    }
    
    # Output summary
    Write-Host ""
    Write-Host "==========================================" -ForegroundColor Cyan
    Write-Host "Upgrade Disk Created Successfully!" -ForegroundColor Green
    Write-Host "==========================================" -ForegroundColor Cyan
    Write-Host "Disk Name: $DiskName" -ForegroundColor Yellow
    Write-Host "Disk Size: ${DiskSizeGB}GB" -ForegroundColor Yellow
    Write-Host "LUN: $nextLun" -ForegroundColor Yellow
    Write-Host "SKU: $diskSku" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Next Steps:" -ForegroundColor Cyan
    Write-Host "1. The disk is now attached to the VM" -ForegroundColor White
    Write-Host "2. Connect to the VM and initialize the disk in Disk Management" -ForegroundColor White
    Write-Host "3. Format the disk with NTFS" -ForegroundColor White
    Write-Host "4. Proceed with the upgrade process" -ForegroundColor White
    Write-Host "==========================================" -ForegroundColor Cyan
    
    # Export disk information
    $diskInfo = @{
        DiskName = $DiskName
        DiskId = $disk.Id
        LUN = $nextLun
        SizeGB = $DiskSizeGB
        SKU = $diskSku
        VMName = $VMName
        ResourceGroup = $ResourceGroupName
    }
    
    $diskInfo | ConvertTo-Json | Out-File "upgrade-disk-info.json" -Encoding UTF8
    Write-Host ""
    Write-Host "Disk information saved to: upgrade-disk-info.json" -ForegroundColor Gray
    
    return $diskInfo
}
catch {
    Write-Host ""
    Write-Host "ERROR: Failed to create upgrade disk" -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
    throw
}