# Azure VM OS In-Place Upgrade Automation

This repository contains bash scripts and a reusable GitHub Actions workflow for performing in-place OS upgrades on Azure Virtual Machines.

## 📁 Repository Structure

```
.
├── .github/
│   └── workflows/
│       └── azure-vm-os-upgrade.yml        # Main workflow
├── scripts/
│   # Linux Scripts (Bash)
│   ├── create-backup-disk.sh              # Creates backup of OS disk
│   ├── pre-upgrade-check.sh               # Pre-upgrade validation (Linux)
│   ├── ubuntu-upgrade.sh                  # Ubuntu upgrade script
│   ├── rhel-centos-upgrade.sh             # RHEL/CentOS/AlmaLinux/Rocky upgrade
│   ├── post-upgrade-verify.sh             # Post-upgrade verification (Linux)
│   ├── rollback-from-backup.sh            # Rollback to backup disk (Linux)
│   # Windows Scripts (PowerShell)
│   ├── Create-UpgradeDisk.ps1             # Creates upgrade data disk for Windows
│   ├── Create-VMSnapshot.ps1              # Creates VM snapshots (all disks)
│   ├── Pre-UpgradeCheck.ps1               # Pre-upgrade validation (Windows)
│   ├── Start-WindowsServerUpgrade.ps1     # Windows Server upgrade script
│   ├── Post-UpgradeVerify.ps1             # Post-upgrade verification (Windows)
│   └── Restore-FromSnapshot.ps1           # Rollback from snapshots (Windows)
└── README.md
```

## 🚀 Features

- **Automated OS upgrades** for Ubuntu, RHEL-based distributions, and Windows Server
- **Snapshot creation** before upgrade for all VM disks
- **Upgrade disk creation** for Windows Server (dedicated disk for upgrade files)
- **Backup creation** for Linux VMs with snapshot support
- **Pre-upgrade checks** to validate system readiness
- **Post-upgrade verification** to ensure successful upgrade
- **Rollback capability** using snapshots/backup disks
- **Parameterized workflow** for reusability across multiple VMs
- **Comprehensive logging** of all operations
- **Cross-platform support** (Linux and Windows)

## 📋 Prerequisites

### Azure Setup

1. **Azure Subscription** with appropriate permissions
2. **Service Principal** with the following permissions:
   - Virtual Machine Contributor
   - Disk Contributor
   - Snapshot Contributor

### GitHub Setup

1. Create Azure Service Principal:
```bash
az ad sp create-for-rbac \
  --name "github-vm-upgrade" \
  --role contributor \
  --scopes /subscriptions/{subscription-id}/resourceGroups/{resource-group} \
  --sdk-auth
```

2. Add GitHub Secrets:
   - `AZURE_CREDENTIALS`: The JSON output from the above command
   - `AZURE_SUBSCRIPTION_ID`: Your Azure subscription ID

## 🎯 Supported OS Upgrades

### Ubuntu
- 18.04 → 20.04
- 20.04 → 22.04
- 22.04 → 24.04

### RHEL/CentOS/AlmaLinux/Rocky
- 7.x → 8.x (using LEAPP)
- 8.x → 9.x (using LEAPP)

### Windows Server
- 2012 R2 → 2016
- 2016 → 2019
- 2019 → 2022

## 📖 Usage

### Running the Workflow

1. Go to **Actions** tab in your GitHub repository
2. Select **Azure VM OS In-Place Upgrade** workflow
3. Click **Run workflow**
4. Fill in the parameters:
   - **Resource Group**: Your Azure resource group name
   - **VM Name**: Name of the VM to upgrade
   - **Target OS Version**: Target version (e.g., 22.04, 24.04 for Ubuntu; 8, 9 for RHEL; 2019, 2022 for Windows)
   - **OS Type**: Select from ubuntu, rhel, centos, almalinux, rocky, windows
   - **Create Backup**: Recommended to keep as `true`
   - **Auto Reboot**: Set to `true` to automatically reboot after upgrade (Linux only)
   - **Run Pre-Check**: Recommended to keep as `true`
   - **ISO URL** (Windows only): URL to Windows Server ISO file
   - **Windows Product Key** (optional): Product key for Windows activation

### Example Configurations

#### Ubuntu 20.04 → 22.04
```yaml
resource_group: production-rg
vm_name: web-server-01
target_os_version: 22.04
os_type: ubuntu
create_backup: true
auto_reboot: false
run_pre_check: true
```

#### RHEL 8 → 9
```yaml
resource_group: production-rg
vm_name: app-server-01
target_os_version: 9
os_type: rhel
create_backup: true
auto_reboot: false
run_pre_check: true
```

#### Windows Server 2019 → 2022
```yaml
resource_group: production-rg
vm_name: win-server-01
target_os_version: 2022
os_type: windows
create_backup: true
iso_url: https://yourstorage.blob.core.windows.net/isos/WS2022.iso
windows_product_key: XXXXX-XXXXX-XXXXX-XXXXX-XXXXX  # Optional
run_pre_check: true
```

## 🔧 Manual Script Usage

### Linux Scripts

#### Create Backup Disk
```bash
./scripts/create-backup-disk.sh <resource-group> <vm-name> <backup-disk-name>
```

#### Run Pre-Upgrade Check
```bash
# SSH into VM first
ssh user@vm-ip
sudo ./pre-upgrade-check.sh
```

#### Perform Ubuntu Upgrade
```bash
# SSH into VM first
ssh user@vm-ip
sudo ./ubuntu-upgrade.sh 22.04
```

#### Perform RHEL Upgrade
```bash
# SSH into VM first
ssh user@vm-ip
sudo ./rhel-centos-upgrade.sh 9
```

#### Post-Upgrade Verification
```bash
# SSH into VM after reboot
ssh user@vm-ip
sudo ./post-upgrade-verify.sh
```

#### Rollback to Backup
```bash
./scripts/rollback-from-backup.sh <resource-group> <vm-name> <backup-disk-name>
```

### Windows Scripts (PowerShell)

#### Create Upgrade Disk
```powershell
.\Create-UpgradeDisk.ps1 `
  -ResourceGroupName "production-rg" `
  -VMName "win-server-01" `
  -DiskSizeGB 127
```

#### Create VM Snapshots
```powershell
.\Create-VMSnapshot.ps1 `
  -ResourceGroupName "production-rg" `
  -VMName "win-server-01"
```

#### Run Pre-Upgrade Check (on VM)
```powershell
# RDP into VM first
.\Pre-UpgradeCheck.ps1
```

#### Perform Windows Server Upgrade (on VM)
```powershell
# RDP into VM first
.\Start-WindowsServerUpgrade.ps1 `
  -TargetVersion 2022 `
  -ISOPath "D:\WindowsServer2022.iso" `
  -AutoUpgrade
```

#### Post-Upgrade Verification (on VM)
```powershell
# RDP into VM after upgrade
.\Post-UpgradeVerify.ps1
```

#### Rollback from Snapshots
```powershell
.\Restore-FromSnapshot.ps1 `
  -ResourceGroupName "production-rg" `
  -VMName "win-server-01" `
  -SnapshotInfoPath "vm-snapshots-info.json"
```

## 🔄 Workflow Steps

### Linux Upgrades
1. **Validate**: Validates all input parameters
2. **Snapshot**: Creates snapshot and backup disk of OS disk
3. **Pre-Check**: Runs system readiness checks on the VM
4. **Upgrade**: Executes the OS upgrade script
5. **Reboot**: Restarts the VM (if auto_reboot is enabled)
6. **Verify**: Runs post-upgrade verification checks
7. **Summary**: Generates comprehensive workflow summary

### Windows Upgrades
1. **Validate**: Validates all input parameters
2. **Snapshot**: Creates snapshots of all VM disks (OS + data disks)
3. **Create Upgrade Disk**: Creates and attaches dedicated disk for upgrade files
4. **Pre-Check**: Runs system readiness checks on the VM
5. **Upgrade**: Downloads ISO and initiates Windows Server upgrade
6. **Verify**: Runs post-upgrade verification checks (after automatic reboots)
7. **Summary**: Generates comprehensive workflow summary

## ⚠️ Important Notes

### Before Upgrade

- **Test in non-production environment first**
- **Ensure VM has sufficient disk space** (minimum 10GB free for Linux, 32GB for Windows)
- **For Windows**: Prepare Windows Server ISO and upload to accessible storage (Azure Blob Storage recommended)
- **Backup any critical data** outside the VM
- **Document current configuration** and installed packages
- **Check application compatibility** with target OS version
- **Schedule maintenance window**:
  - Linux: 30-60 minutes
  - Windows: 60-120 minutes (includes multiple automatic reboots)

### During Upgrade

- **Do not interrupt** the upgrade process
- **Monitor the GitHub Actions logs** for any errors
- **The VM will be inaccessible** during upgrade
- **Windows**: VM will reboot multiple times automatically (this is normal)
- **Windows**: Use Azure Serial Console to monitor boot progress if needed

### After Upgrade

- **Verify all services** are running correctly
- **Test all applications** thoroughly
- **Check for deprecated packages** or configurations
- **Review upgrade logs**:
  - Linux: `/var/log/os-upgrade/`
  - Windows: `C:\WindowsServerUpgrade\` and `C:\$WINDOWS.~BT\Sources\Panther\`
- **Keep snapshots/backup disk** for at least 7 days
- **Windows specific**:
  - Verify Windows activation status
  - Run Windows Update for latest patches
  - Clean up `Windows.old` folder after verification (saves disk space)
  - Remove upgrade disk after successful verification

## 🐛 Troubleshooting

### Upgrade Fails

1. Check the GitHub Actions logs for error messages
2. Check VM logs:
   - **Linux**: SSH into VM and check `/var/log/os-upgrade/`
   - **Ubuntu**: Also check `/var/log/dist-upgrade/`
   - **RHEL**: Also check `/var/log/leapp/`
   - **Windows**: RDP into VM and check `C:\WindowsServerUpgrade\` and `C:\$WINDOWS.~BT\Sources\Panther\`
3. Review pre-upgrade check output for warnings

### Rollback Required

#### Linux
```bash
# Use the rollback script
./scripts/rollback-from-backup.sh production-rg web-server-01 web-server-01-backup-123

# Or manually in Azure Portal:
# 1. Stop VM
# 2. Go to VM > Disks
# 3. Swap OS disk with backup disk
# 4. Start VM
```

#### Windows
```powershell
# Use the rollback script
.\Restore-FromSnapshot.ps1 `
  -ResourceGroupName "production-rg" `
  -VMName "win-server-01" `
  -SnapshotInfoPath "vm-snapshots-info.json"

# Or manually in Azure Portal:
# 1. Stop VM
# 2. Create disks from snapshots
# 3. Swap OS disk (and data disks if needed)
# 4. Start VM
```

### VM Won't Boot After Upgrade

1. Use Azure Serial Console to diagnose boot issues
2. Check boot diagnostics in Azure Portal
3. Perform rollback using snapshots/backup disk
4. Review pre-upgrade checks that may have been missed

### Windows Specific Issues

#### Upgrade Hangs or Takes Too Long
- Check Azure Serial Console for boot progress
- Windows upgrades can take 60-120 minutes
- VM will reboot multiple times (this is normal)
- Check `C:\$WINDOWS.~BT\Sources\Panther\setupact.log` for progress

#### ISO Download Fails
- Ensure ISO URL is accessible from the VM
- Check storage account firewall rules
- Verify SAS token is valid (if using Azure Blob Storage)
- Consider using Azure Files or mounting ISO from Azure Storage

#### Activation Issues After Upgrade
- Windows may need reactivation after upgrade
- Use `slmgr.vbs /ato` to activate
- Check KMS settings for volume licensing
- Verify product key is correct for the version

## 📊 Monitoring

The workflow provides:
- **Step-by-step progress** in GitHub Actions
- **Detailed summaries** after each major operation
- **Job status indicators** (✅ success, ❌ failure)
- **Backup information** for rollback if needed
- **Verification results** post-upgrade

## 🔒 Security Best Practices

1. **Use least privilege** for service principal
2. **Rotate credentials** regularly
3. **Enable audit logging** on Azure resources
4. **Review workflow logs** after each run
5. **Store secrets** only in GitHub Secrets
6. **Limit workflow permissions** to necessary operations

## 📝 Logs Location

- **GitHub Actions**: Available in Actions tab for 90 days
- **Linux VM Upgrade Logs**: `/var/log/os-upgrade/upgrade-*.log`
- **Ubuntu**: `/var/log/dist-upgrade/`
- **RHEL**: `/var/log/leapp/`
- **Windows VM Upgrade Logs**: `C:\WindowsServerUpgrade\upgrade-*.log`
- **Windows Setup Logs**: `C:\$WINDOWS.~BT\Sources\Panther\`
  - `setupact.log` - Main setup activity log
  - `setuperr.log` - Setup errors
- **Windows Panther Logs**: `C:\Windows\Panther\`

## 🤝 Contributing

Contributions are welcome! Please:
1. Fork the repository
2. Create a feature branch
3. Test thoroughly in non-production environment
4. Submit a pull request with detailed description

## 📄 License

This project is provided as-is for use in Azure VM OS upgrades.

## ⚡ Quick Reference

### Linux Scripts
| Command | Purpose |
|---------|---------|
| `create-backup-disk.sh` | Create backup before upgrade |
| `pre-upgrade-check.sh` | Validate system readiness |
| `ubuntu-upgrade.sh` | Upgrade Ubuntu OS |
| `rhel-centos-upgrade.sh` | Upgrade RHEL-based OS |
| `post-upgrade-verify.sh` | Verify upgrade success |
| `rollback-from-backup.sh` | Restore from backup |

### Windows Scripts
| Command | Purpose |
|---------|---------|
| `Create-UpgradeDisk.ps1` | Create upgrade data disk |
| `Create-VMSnapshot.ps1` | Create snapshots of all disks |
| `Pre-UpgradeCheck.ps1` | Validate system readiness |
| `Start-WindowsServerUpgrade.ps1` | Upgrade Windows Server |
| `Post-UpgradeVerify.ps1` | Verify upgrade success |
| `Restore-FromSnapshot.ps1` | Restore from snapshots |

### Windows Server ISO Requirements
- Store ISO in accessible location (Azure Blob Storage recommended)
- Generate SAS token with read permissions
- Ensure VM can access the storage account
- Recommended: Use Premium storage for faster download
- ISO should match target version (2016, 2019, or 2022)

## 📞 Support

For issues or questions:
1. Check the troubleshooting section
2. Review Azure VM upgrade documentation
3. Check GitHub Actions logs
4. Open an issue in this repository