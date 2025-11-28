#!/bin/bash
set -e

# Ubuntu in-place upgrade script
# Supports upgrades like 18.04 -> 20.04, 20.04 -> 22.04, 22.04 -> 24.04
# Usage: ./ubuntu-upgrade.sh <target-version>

TARGET_VERSION=$1

if [ -z "$TARGET_VERSION" ]; then
    echo "Usage: $0 <target-version> (e.g., 22.04, 24.04)"
    exit 1
fi

echo "=========================================="
echo "Ubuntu In-Place Upgrade to $TARGET_VERSION"
echo "=========================================="

# Check if running as root
if [ "$EUID" -ne 0 ]; then 
    echo "ERROR: This script must be run as root"
    exit 1
fi

# Verify current OS
if [ ! -f /etc/os-release ]; then
    echo "ERROR: Cannot detect OS"
    exit 1
fi

. /etc/os-release
if [ "$ID" != "ubuntu" ]; then
    echo "ERROR: This script is for Ubuntu only"
    exit 1
fi

CURRENT_VERSION=$VERSION_ID
echo "Current Ubuntu version: $CURRENT_VERSION"
echo "Target Ubuntu version: $TARGET_VERSION"

# Create log directory
LOG_DIR="/var/log/os-upgrade"
mkdir -p "$LOG_DIR"
LOG_FILE="$LOG_DIR/upgrade-$(date +%Y%m%d-%H%M%S).log"

exec > >(tee -a "$LOG_FILE")
exec 2>&1

echo "Logging to: $LOG_FILE"

# Update package lists
echo ""
echo "Updating package lists..."
apt-get update

# Upgrade current packages
echo ""
echo "Upgrading current packages..."
DEBIAN_FRONTEND=noninteractive apt-get upgrade -y

# Dist upgrade
echo ""
echo "Performing dist-upgrade..."
DEBIAN_FRONTEND=noninteractive apt-get dist-upgrade -y

# Remove unused packages
echo ""
echo "Removing unused packages..."
DEBIAN_FRONTEND=noninteractive apt-get autoremove -y

# Install update-manager-core if not present
echo ""
echo "Installing update-manager-core..."
DEBIAN_FRONTEND=noninteractive apt-get install -y update-manager-core

# Configure for LTS or normal release
echo ""
echo "Configuring release upgrade settings..."
if [[ "$TARGET_VERSION" =~ ^(18.04|20.04|22.04|24.04)$ ]]; then
    sed -i 's/Prompt=.*/Prompt=lts/' /etc/update-manager/release-upgrades
else
    sed -i 's/Prompt=.*/Prompt=normal/' /etc/update-manager/release-upgrades
fi

# Disable prompts during upgrade
export DEBIAN_FRONTEND=noninteractive
export UCF_FORCE_CONFFOLD=1

# Create response file for unattended upgrade
cat > /tmp/upgrade-responses.txt <<EOF
# Restart services during package upgrades without asking
\$nrconf{restart} = 'a';
EOF

# Perform the upgrade
echo ""
echo "=========================================="
echo "Starting OS upgrade to $TARGET_VERSION"
echo "This may take 30-60 minutes..."
echo "=========================================="

# Use do-release-upgrade with non-interactive mode
do-release-upgrade -f DistUpgradeViewNonInteractive -y

echo ""
echo "=========================================="
echo "Upgrade completed successfully!"
echo "=========================================="
echo ""
echo "Current OS version:"
cat /etc/os-release | grep VERSION=
echo ""
echo "IMPORTANT: System needs to be rebooted"
echo "Log file: $LOG_FILE"
echo "=========================================="