#!/bin/bash
set -e

# Pre-upgrade validation script to run on the target VM
# This script checks system readiness for OS upgrade

echo "=========================================="
echo "Pre-Upgrade System Check"
echo "=========================================="

# Check if running as root
if [ "$EUID" -ne 0 ]; then 
    echo "ERROR: This script must be run as root"
    exit 1
fi

# Detect OS
if [ -f /etc/os-release ]; then
    . /etc/os-release
    OS_NAME=$NAME
    OS_VERSION=$VERSION_ID
    echo "Current OS: $OS_NAME $OS_VERSION"
else
    echo "ERROR: Cannot detect OS version"
    exit 1
fi

# Check disk space
echo ""
echo "Checking disk space..."
ROOT_AVAILABLE=$(df -BG / | awk 'NR==2 {print $4}' | sed 's/G//')
if [ "$ROOT_AVAILABLE" -lt 10 ]; then
    echo "WARNING: Less than 10GB available on root partition"
    echo "Available: ${ROOT_AVAILABLE}GB"
else
    echo "PASS: Sufficient disk space (${ROOT_AVAILABLE}GB available)"
fi

# Check memory
echo ""
echo "Checking memory..."
TOTAL_MEM=$(free -g | awk 'NR==2 {print $2}')
if [ "$TOTAL_MEM" -lt 2 ]; then
    echo "WARNING: Less than 2GB RAM available"
else
    echo "PASS: Sufficient memory (${TOTAL_MEM}GB)"
fi

# Check for running package managers
echo ""
echo "Checking for running package managers..."
if pgrep -x "apt" > /dev/null || pgrep -x "apt-get" > /dev/null || pgrep -x "dpkg" > /dev/null; then
    echo "ERROR: Package manager is currently running. Please wait for it to complete."
    exit 1
fi

if pgrep -x "yum" > /dev/null || pgrep -x "dnf" > /dev/null; then
    echo "ERROR: Package manager is currently running. Please wait for it to complete."
    exit 1
fi

echo "PASS: No package managers running"

# Check for pending reboots
echo ""
echo "Checking for pending reboots..."
if [ -f /var/run/reboot-required ]; then
    echo "WARNING: System requires reboot before upgrade"
fi

# List current kernel
echo ""
echo "Current kernel: $(uname -r)"

# Check Azure VM Agent
echo ""
echo "Checking Azure VM Agent..."
if systemctl is-active --quiet walinuxagent; then
    echo "PASS: Azure VM Agent is running"
elif systemctl is-active --quiet waagent; then
    echo "PASS: Azure VM Agent is running"
else
    echo "WARNING: Azure VM Agent may not be running"
fi

# Check network connectivity
echo ""
echo "Checking network connectivity..."
if ping -c 2 8.8.8.8 > /dev/null 2>&1; then
    echo "PASS: Network connectivity OK"
else
    echo "ERROR: No network connectivity"
    exit 1
fi

# List installed packages count (for reference)
echo ""
if command -v dpkg &> /dev/null; then
    PACKAGE_COUNT=$(dpkg -l | grep ^ii | wc -l)
    echo "Installed packages (dpkg): $PACKAGE_COUNT"
elif command -v rpm &> /dev/null; then
    PACKAGE_COUNT=$(rpm -qa | wc -l)
    echo "Installed packages (rpm): $PACKAGE_COUNT"
fi

echo ""
echo "=========================================="
echo "Pre-upgrade check completed"
echo "=========================================="