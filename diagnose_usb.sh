#!/bin/bash

# BootCraft USB Structure Diagnostic
# Run this when USB is mounted to verify structure

echo "=== BootCraft USB Diagnostic ==="
echo ""

# Find BOOTCRAFT volume
BOOTCRAFT=$(ls /Volumes/ | grep -i BOOTCRAFT | head -1)
if [ -z "$BOOTCRAFT" ]; then
    echo "❌ BOOTCRAFT volume not found"
    echo "Available volumes:"
    ls -1 /Volumes/
    exit 1
fi

echo "✅ Found volume: $BOOTCRAFT"
echo ""

# Check boot directory
echo "=== Boot Directory Structure ==="
find "/Volumes/$BOOTCRAFT/boot" -type f -o -type l | head -20
echo ""

# Check LiveOS directory
echo "=== LiveOS Directory Structure ==="
find "/Volumes/$BOOTCRAFT/LiveOS" -type f -o -type l | head -20
echo ""

# Check for squashfs files
echo "=== Squashfs Files ==="
find "/Volumes/$BOOTCRAFT" -name "*.squashfs" -o -name "*.sfs"
echo ""

# Check EFI partition
EFI=$(ls /Volumes/ | grep -i EFI | head -1)
if [ -n "$EFI" ]; then
    echo "=== EFI Partition ==="
    echo "✅ Found EFI: $EFI"
    
    if [ -f "/Volumes/$EFI/grub/grub.cfg" ]; then
        echo ""
        echo "=== GRUB Config (Ubuntu entries only) ==="
        grep -A 3 "Ubuntu" "/Volumes/$EFI/grub/grub.cfg"
    fi
else
    echo "❌ EFI partition not mounted"
fi

echo ""
echo "=== Filesystem Labels ==="
diskutil list | grep -A 5 "BOOTCRAFT"
