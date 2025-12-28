# IMMEDIATE ACTION REQUIRED

You need to:

1. **Rebuild the app** - The code changes for boot parameters are compiled, but you need to restart the app
2. **Refresh the GRUB config** - Click "Refresh Boot Menu" in the app on your USB device
3. **Add the symlink** - The symlink I created manually needs to be automated

For now, test if the boot works with the manual symlink I created:

```text
/Volumes/BOOTCRAFT/LiveOS/ubuntu-25_10-desktop-amd64/casper/filesystem.squashfs -> minimal.squashfs
```

## ROOT CAUSE SUMMARY

**Problem 1**: Boot parameters were using wrong syntax

- Fixed: Changed from `live-media-path` to `casper-path=/LiveOS/{name}/casper`

**Problem 2**: Casper expects `filesystem.squashfs` but we extracted `minimal.squashfs`

- Fixed: Created symlink manually (needs to be automated in code)

**Problem 3**: GRUB config wasn't regenerated with new parameters

- Action: Rebuild app and click "Refresh Boot Menu"

## NEXT CODE FIX NEEDED

Add this after line 355 in ISOService.swift (after the "Filesystem extracted" log):

```swift
// For Ubuntu, create a symlink from filesystem.squashfs -> minimal.squashfs
// Casper looks for filesystem.squashfs as the primary name
if (iso.distroType == .ubuntu || iso.distroType == .linuxMint || iso.distroType == .pop_os) 
    && squashfsFilename == "minimal.squashfs" {
    let symlinkPath = finalLiveOSDir.appendingPathComponent("filesystem.squashfs")
    if fileManager.fileExists(atPath: symlinkPath.path) {
        try? fileManager.removeItem(at: symlinkPath)
    }
    try fileManager.createSymbolicLink(at: symlinkPath, withDestinationURL: URL(fileURLWithPath: "minimal.squashfs"))
    await logger?.log("  ✓ Created filesystem.squashfs symlink", type: .info)
}
```

Try booting now with the manual symlink in place!
