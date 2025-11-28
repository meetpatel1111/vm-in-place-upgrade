#!/bin/bash
set -e

# Script to create a backup disk from VM's OS disk before upgrade
# Usage: ./create-backup-disk.sh <resource-group> <vm-name> <backup-disk-name>

RESOURCE_GROUP=$1
VM_NAME=$2
BACKUP_DISK_NAME=$3

if [ -z "$RESOURCE_GROUP" ] || [ -z "$VM_NAME" ] || [ -z "$BACKUP_DISK_NAME" ]; then
    echo "Usage: $0 <resource-group> <vm-name> <backup-disk-name>"
    exit 1
fi

echo "=========================================="
echo "Creating backup disk for VM: $VM_NAME"
echo "=========================================="

# Get VM details
echo "Fetching VM details..."
VM_INFO=$(az vm show --resource-group "$RESOURCE_GROUP" --name "$VM_NAME" --output json)
LOCATION=$(echo "$VM_INFO" | jq -r '.location')
OS_DISK_ID=$(echo "$VM_INFO" | jq -r '.storageProfile.osDisk.managedDisk.id')
OS_DISK_NAME=$(echo "$VM_INFO" | jq -r '.storageProfile.osDisk.name')

echo "VM Location: $LOCATION"
echo "OS Disk Name: $OS_DISK_NAME"
echo "OS Disk ID: $OS_DISK_ID"

# Get OS disk details
echo "Fetching OS disk details..."
OS_DISK_INFO=$(az disk show --ids "$OS_DISK_ID" --output json)
DISK_SIZE=$(echo "$OS_DISK_INFO" | jq -r '.diskSizeGb')
DISK_SKU=$(echo "$OS_DISK_INFO" | jq -r '.sku.name')

echo "Disk Size: ${DISK_SIZE}GB"
echo "Disk SKU: $DISK_SKU"

# Create snapshot of OS disk
SNAPSHOT_NAME="${OS_DISK_NAME}-snapshot-$(date +%Y%m%d-%H%M%S)"
echo "Creating snapshot: $SNAPSHOT_NAME"

az snapshot create \
    --resource-group "$RESOURCE_GROUP" \
    --name "$SNAPSHOT_NAME" \
    --source "$OS_DISK_ID" \
    --tags "BackupFor=$VM_NAME" "CreatedBy=InPlaceUpgrade" "CreatedDate=$(date -u +%Y-%m-%dT%H:%M:%SZ)"

echo "Snapshot created successfully: $SNAPSHOT_NAME"

# Create backup disk from snapshot
echo "Creating backup disk: $BACKUP_DISK_NAME"

SNAPSHOT_ID=$(az snapshot show --resource-group "$RESOURCE_GROUP" --name "$SNAPSHOT_NAME" --query 'id' -o tsv)

az disk create \
    --resource-group "$RESOURCE_GROUP" \
    --name "$BACKUP_DISK_NAME" \
    --source "$SNAPSHOT_ID" \
    --location "$LOCATION" \
    --sku "$DISK_SKU" \
    --tags "BackupFor=$VM_NAME" "OriginalDisk=$OS_DISK_NAME" "CreatedBy=InPlaceUpgrade" "CreatedDate=$(date -u +%Y-%m-%dT%H:%M:%SZ)"

echo "Backup disk created successfully: $BACKUP_DISK_NAME"

# Output backup disk ID for reference
BACKUP_DISK_ID=$(az disk show --resource-group "$RESOURCE_GROUP" --name "$BACKUP_DISK_NAME" --query 'id' -o tsv)

echo "=========================================="
echo "Backup completed successfully!"
echo "Snapshot Name: $SNAPSHOT_NAME"
echo "Backup Disk Name: $BACKUP_DISK_NAME"
echo "Backup Disk ID: $BACKUP_DISK_ID"
echo "=========================================="

# Export for use in subsequent scripts
echo "$BACKUP_DISK_ID" > backup_disk_id.txt
echo "$SNAPSHOT_NAME" > snapshot_name.txt