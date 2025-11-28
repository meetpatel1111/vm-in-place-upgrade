#!/bin/bash
set -e

# Rollback script to restore VM from backup disk
# Usage: ./rollback-from-backup.sh <resource-group> <vm-name> <backup-disk-name>

RESOURCE_GROUP=$1
VM_NAME=$2
BACKUP_DISK_NAME=$3

if [ -z "$RESOURCE_GROUP" ] || [ -z "$VM_NAME" ] || [ -z "$BACKUP_DISK_NAME" ]; then
    echo "Usage: $0 <resource-group> <vm-name> <backup-disk-name>"
    exit 1
fi

echo "=========================================="
echo "ROLLBACK WARNING"
echo "=========================================="
echo "This will replace the current OS disk with the backup disk"
echo "VM: $VM_NAME"
echo "Backup Disk: $BACKUP_DISK_NAME"
echo ""
read -p "Are you sure you want to proceed? (yes/no): " CONFIRM

if [ "$CONFIRM" != "yes" ]; then
    echo "Rollback cancelled"
    exit 0
fi

echo ""
echo "Starting rollback process..."

# Get VM details
echo "Fetching VM details..."
VM_INFO=$(az vm show --resource-group "$RESOURCE_GROUP" --name "$VM_NAME" --output json)
CURRENT_OS_DISK_ID=$(echo "$VM_INFO" | jq -r '.storageProfile.osDisk.managedDisk.id')
CURRENT_OS_DISK_NAME=$(echo "$VM_INFO" | jq -r '.storageProfile.osDisk.name')

echo "Current OS Disk: $CURRENT_OS_DISK_NAME"

# Get backup disk ID
BACKUP_DISK_ID=$(az disk show --resource-group "$RESOURCE_GROUP" --name "$BACKUP_DISK_NAME" --query 'id' -o tsv)

if [ -z "$BACKUP_DISK_ID" ]; then
    echo "ERROR: Backup disk not found: $BACKUP_DISK_NAME"
    exit 1
fi

echo "Backup Disk ID: $BACKUP_DISK_ID"

# Stop and deallocate the VM
echo ""
echo "Stopping VM..."
az vm deallocate --resource-group "$RESOURCE_GROUP" --name "$VM_NAME"

# Create a snapshot of current (failed) disk for forensics
FAILED_SNAPSHOT_NAME="${CURRENT_OS_DISK_NAME}-failed-$(date +%Y%m%d-%H%M%S)"
echo ""
echo "Creating snapshot of failed disk: $FAILED_SNAPSHOT_NAME"
az snapshot create \
    --resource-group "$RESOURCE_GROUP" \
    --name "$FAILED_SNAPSHOT_NAME" \
    --source "$CURRENT_OS_DISK_ID" \
    --tags "FailedUpgrade=$VM_NAME" "CreatedBy=Rollback" "CreatedDate=$(date -u +%Y-%m-%dT%H:%M:%SZ)"

# Detach current OS disk
echo ""
echo "Swapping OS disk..."
az vm update \
    --resource-group "$RESOURCE_GROUP" \
    --name "$VM_NAME" \
    --os-disk "$BACKUP_DISK_ID"

# Start the VM
echo ""
echo "Starting VM..."
az vm start --resource-group "$RESOURCE_GROUP" --name "$VM_NAME"

# Wait for VM to be running
echo "Waiting for VM to be fully running..."
sleep 30

# Get VM status
VM_STATUS=$(az vm get-instance-view --resource-group "$RESOURCE_GROUP" --name "$VM_NAME" --query 'instanceView.statuses[?starts_with(code, `PowerState/`)].displayStatus' -o tsv)

echo ""
echo "=========================================="
echo "Rollback completed!"
echo "=========================================="
echo "VM Status: $VM_STATUS"
echo "Failed disk snapshot: $FAILED_SNAPSHOT_NAME"
echo "Old OS disk: $CURRENT_OS_DISK_NAME (still exists, can be deleted manually)"
echo ""
echo "IMPORTANT: Verify VM is working correctly"
echo "You can delete the old disk after verification:"
echo "  az disk delete --resource-group $RESOURCE_GROUP --name $CURRENT_OS_DISK_NAME"
echo "=========================================="