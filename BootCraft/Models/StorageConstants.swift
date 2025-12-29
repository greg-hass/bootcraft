import Foundation

/// Centralized constants for storage, directory structures, and volume names
enum StorageConstants {
    /// Volume name for the main data partition
    static let dataVolumeName = "BOOTCRAFT"
    
    /// Volume name for the EFI partition (standard macOS mount point)
    static let efiVolumeName = "EFI"
    
    /// Directory where ISO files or their boot remnants are stored
    static let isoDirectoryName = "isos"
    
    /// Directory for GRUB configuration and assets
    static let grubDirectoryName = "boot/grub"
    
    /// Directory for extracted kernel/initrd files
    static let bootDirectoryName = "boot"
    
    /// Directory for extracted live filesystem images (squashfs)
    static let liveOSDirectoryName = "LiveOS"
    
    /// Directory for persistence files
    static let persistenceDirectoryName = "persistence"
    
    /// Filenames
    enum Files {
        static let grubConfig = "grub.cfg"
        static let bootloaderEFI = "BOOTX64.EFI"
        static let persistenceImg = "persistence.img"
        static let persistenceConf = "persistence.conf"
        static let kernel = "vmlinuz"
        static let initrd = "initrd.img"
    }
    
    /// External Binary Names
    enum Binaries {
        static let sevenZip = "7z"
        static let mke2fs = "mke2fs"
        static let debugfs = "debugfs"
        static let diskutil = "diskutil"
        static let brew = "brew"
    }
}
