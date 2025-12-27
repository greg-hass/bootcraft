#!/bin/bash
set -e

# Build script for creating pre-built EFI partition image
# This creates bootcraft_efi.img with GRUB pre-installed
# Run this manually when GRUB configuration changes

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
RESOURCES_DIR="$PROJECT_ROOT/BootCraft/Resources"
GRUB_DIR="$RESOURCES_DIR/GRUB"
OUTPUT_DIR="$PROJECT_ROOT/BootCraft/Resources/DiskImage"

# EFI image settings
EFI_IMAGE="$OUTPUT_DIR/bootcraft_efi.img"
EFI_SIZE_MB=50
MOUNT_POINT="/tmp/bootcraft_efi_mount"

echo "========================================="
echo "BootCraft EFI Image Builder"
echo "========================================="
echo ""

# Check for required tools
if ! command -v x86_64-elf-grub-mkstandalone &> /dev/null; then
    echo "❌ Error: x86_64-elf-grub-mkstandalone not found"
    echo "Install with: brew install x86_64-elf-grub"
    exit 1
fi

if ! command -v hdiutil &> /dev/null; then
    echo "❌ Error: hdiutil not found (required on macOS)"
    exit 1
fi

echo "✅ All required tools found"
echo ""

# Clean up previous build
echo "🧹 Cleaning up previous build..."
rm -f "$EFI_IMAGE" "$EFI_IMAGE.xz"
rm -rf "$MOUNT_POINT"

# Create blank raw disk image using dd
echo "📦 Creating ${EFI_SIZE_MB}MB raw disk image..."
dd if=/dev/zero of="$EFI_IMAGE" bs=1m count=$EFI_SIZE_MB 2>/dev/null

# Attach the image as a device
echo "📂 Attaching disk image..."
DEVICE=$(hdiutil attach -nomount -imagekey diskimage-class=CRawDiskImage "$EFI_IMAGE" | grep -E '^/dev/disk' | awk '{print $1}')
if [ -z "$DEVICE" ]; then
    echo "❌ Error: Failed to attach disk image"
    exit 1
fi
echo "Attached to device: $DEVICE"

# Format as FAT32
echo "💾 Formatting as FAT32..."
diskutil eraseDisk FAT32 BCRAFTEFI MBR "$DEVICE"

# Mount the partition
echo "📁 Mounting partition..."
mkdir -p "$MOUNT_POINT"
diskutil mount -mountPoint "$MOUNT_POINT" "${DEVICE}s1"

# Create EFI directory structure
echo "📁 Creating EFI directory structure..."
mkdir -p "$MOUNT_POINT/EFI/BOOT"

# Create embedded GRUB config
echo "⚙️  Creating embedded GRUB configuration..."
EMBED_CFG="$MOUNT_POINT/grub_embed.cfg"
cat > "$EMBED_CFG" << 'EOF'
# Embedded GRUB config - searches for main config on data partition
insmod part_gpt
insmod fat
insmod exfat
insmod search
insmod configfile

# Search for the data partition containing grub.cfg
search --no-floppy --set=root --file /boot/grub/grub.cfg

if [ -f /boot/grub/grub.cfg ]; then
    configfile /boot/grub/grub.cfg
else
    echo "BootCraft: Could not find /boot/grub/grub.cfg"
    echo "Press any key to reboot..."
    read
    reboot
fi
EOF

# Build BOOTX64.EFI
echo "🔨 Building BOOTX64.EFI with grub-mkstandalone..."
x86_64-elf-grub-mkstandalone \
    -O x86_64-efi \
    -o "$MOUNT_POINT/EFI/BOOT/BOOTX64.EFI" \
    "boot/grub/grub.cfg=$EMBED_CFG"

# Remove temporary embed config
rm "$EMBED_CFG"

# Verify the bootloader was created
if [ ! -f "$MOUNT_POINT/EFI/BOOT/BOOTX64.EFI" ]; then
    echo "❌ Error: Failed to create BOOTX64.EFI"
    hdiutil detach "$DEVICE"
    exit 1
fi

BOOTLOADER_SIZE=$(du -h "$MOUNT_POINT/EFI/BOOT/BOOTX64.EFI" | awk '{print $1}')
echo "✅ BOOTX64.EFI created (${BOOTLOADER_SIZE})"

# Unmount the image
echo "💾 Unmounting disk image..."
hdiutil detach "$DEVICE"
rm -rf "$MOUNT_POINT"

# Compress the image
echo "🗜️  Compressing image with xz..."
xz -9 -k "$EFI_IMAGE"

ORIGINAL_SIZE=$(du -h "$EFI_IMAGE" | awk '{print $1}')
COMPRESSED_SIZE=$(du -h "$EFI_IMAGE.xz" | awk '{print $1}')

echo ""
echo "========================================="
echo "✅ Build Complete!"
echo "========================================="
echo "Original:   $EFI_IMAGE ($ORIGINAL_SIZE)"
echo "Compressed: $EFI_IMAGE.xz ($COMPRESSED_SIZE)"
echo ""
echo "Next steps:"
echo "1. Add bootcraft_efi.img.xz to Xcode project Resources"
echo "2. Update DiskService to use this image"
echo ""
