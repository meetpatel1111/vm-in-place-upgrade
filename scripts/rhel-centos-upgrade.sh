#!/bin/bash
set -e

# RHEL/CentOS/AlmaLinux/Rocky in-place upgrade script
# Usage: ./rhel-centos-upgrade.sh <target-version>

TARGET_VERSION=$1

if [ -z "$TARGET_VERSION" ]; then
    echo "Usage: $0 <target-version> (e.g., 8, 9)"
    exit 1
fi

echo "=========================================="
echo "RHEL-based OS In-Place Upgrade to version $TARGET_VERSION"
echo "=========================================="

# Check if running as root
if [ "$EUID" -ne 0 ]; then 
    echo "ERROR: This script must be run as root"
    exit 1
fi

# Detect OS
if [ ! -f /etc/os-release ]; then
    echo "ERROR: Cannot detect OS"
    exit 1
fi

. /etc/os-release
echo "Current OS: $NAME $VERSION_ID"

# Create log directory
LOG_DIR="/var/log/os-upgrade"
mkdir -p "$LOG_DIR"
LOG_FILE="$LOG_DIR/upgrade-$(date +%Y%m%d-%H%M%S).log"

exec > >(tee -a "$LOG_FILE")
exec 2>&1

echo "Logging to: $LOG_FILE"

# Determine package manager
if command -v dnf &> /dev/null; then
    PKG_MGR="dnf"
else
    PKG_MGR="yum"
fi

echo "Using package manager: $PKG_MGR"

# Update all packages
echo ""
echo "Updating all packages..."
$PKG_MGR update -y

# Install LEAPP for RHEL 7->8 or 8->9 upgrades
if [[ "$VERSION_ID" == "7" ]] && [[ "$TARGET_VERSION" == "8" ]]; then
    echo ""
    echo "Installing LEAPP upgrade tool for 7->8 upgrade..."
    $PKG_MGR install -y leapp-upgrade leapp-data-almalinux || \
    $PKG_MGR install -y leapp-upgrade leapp-data-rocky || \
    $PKG_MGR install -y leapp
    
    # Run pre-upgrade check
    echo "Running pre-upgrade assessment..."
    leapp preupgrade
    
    # Perform upgrade
    echo ""
    echo "=========================================="
    echo "Starting LEAPP upgrade to version $TARGET_VERSION"
    echo "This may take 30-60 minutes..."
    echo "=========================================="
    
    leapp upgrade
    
elif [[ "$VERSION_ID" == "8."* ]] && [[ "$TARGET_VERSION" == "9" ]]; then
    echo ""
    echo "Installing LEAPP upgrade tool for 8->9 upgrade..."
    $PKG_MGR install -y leapp-upgrade leapp-data-almalinux || \
    $PKG_MGR install -y leapp-upgrade leapp-data-rocky || \
    $PKG_MGR install -y leapp
    
    # Run pre-upgrade check
    echo "Running pre-upgrade assessment..."
    leapp preupgrade
    
    # Perform upgrade
    echo ""
    echo "=========================================="
    echo "Starting LEAPP upgrade to version $TARGET_VERSION"
    echo "This may take 30-60 minutes..."
    echo "=========================================="
    
    leapp upgrade
    
else
    echo ""
    echo "Direct upgrade path not available or not supported"
    echo "Current: $VERSION_ID, Target: $TARGET_VERSION"
    exit 1
fi

echo ""
echo "=========================================="
echo "Upgrade completed successfully!"
echo "=========================================="
echo ""
echo "IMPORTANT: System needs to be rebooted"
echo "After reboot, verify with: cat /etc/os-release"
echo "Log file: $LOG_FILE"
echo "=========================================="