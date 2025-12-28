import Foundation

/// Represents a connected USB storage device
struct USBDevice: Identifiable, Equatable, Hashable {
    /// Unique device identifier (e.g., "/dev/disk4")
    let id: String
    
    /// BSD name without the /dev/ prefix (e.g., "disk4")
    var bsdName: String {
        id.replacingOccurrences(of: "/dev/", with: "")
    }
    
    /// User-friendly device name
    let name: String
    
    /// Device vendor/manufacturer
    let vendor: String?
    
    /// Total storage capacity in bytes
    let size: Int64
    
    /// Whether this is a removable device
    let isRemovable: Bool
    
    /// Whether this is an external device
    let isExternal: Bool
    
    /// Current mount points for this device's partitions
    var mountPoints: [MountPoint]

    /// Partitions that exist but are not mounted (e.g., unreadable filesystems)
    var unmountedPartitions: [UnmountedPartition]

    /// Whether this device has been formatted by BootCraft
    var isBootCraftFormatted: Bool {
        mountPoints.contains { $0.volumeName.hasPrefix("BOOTCRAFT") }
    }

    /// Whether this device has unreadable/unsupported filesystems
    var hasUnreadableFilesystems: Bool {
        unmountedPartitions.contains { partition in
            PartitionType(from: partition.filesystem).isUnsupportedLinux
        }
    }

    /// Human-readable warning message about unsupported filesystems
    var filesystemWarning: String? {
        guard hasUnreadableFilesystems else { return nil }

        let linuxPartitions = unmountedPartitions.filter { partition in
            PartitionType(from: partition.filesystem).isUnsupportedLinux
        }

        if !linuxPartitions.isEmpty {
            return "Contains Linux filesystem (macOS cannot read). Format to use with BootCraft."
        }
        return nil
    }

    /// Human-readable size string
    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
    
    /// Display name combining vendor and name
    var displayName: String {
        if let vendor = vendor, !vendor.isEmpty {
            return "\(vendor) \(name)"
        }
        return name.isEmpty ? "USB Drive" : name
    }
}

/// Represents common partition types found on USB drives
enum PartitionType {
    case efi
    case fat32
    case exfat
    case ntfs
    case linux
    case appleHFS
    case appleAPFS
    case unknown(String)

    init(from filesystemIdentifier: String) {
        let identifier = filesystemIdentifier.lowercased()
        
        if identifier.contains("efi") {
            self = .efi
        } else if identifier.contains("ms-dos") || identifier.contains("fat32") {
            self = .fat32
        } else if identifier.contains("exfat") {
            self = .exfat
        } else if identifier.contains("ntfs") || identifier.contains("windows_ntfs") {
            self = .ntfs
        } else if identifier.contains("linux") || identifier.contains("ext") || identifier == "83" {
            self = .linux
        } else if identifier.contains("hfs") || identifier.contains("apple_hfs") {
            self = .appleHFS
        } else if identifier.contains("apfs") || identifier.contains("apple_apfs") {
            self = .appleAPFS
        } else {
            self = .unknown(filesystemIdentifier)
        }
    }

    var isUnsupportedLinux: Bool {
        if case .linux = self { return true }
        return false
    }
}

/// Represents a mounted partition/volume on a device
struct MountPoint: Identifiable, Equatable, Hashable {
    var id: String { path }

    /// Mount path (e.g., "/Volumes/BOOTCRAFT")
    let path: String

    /// Volume name
    let volumeName: String

    /// Filesystem type (e.g., "ExFAT", "FAT32")
    let filesystem: String

    /// Available space in bytes
    let availableSpace: Int64

    /// Total space in bytes
    let totalSpace: Int64
}

/// Represents an unmounted partition (e.g., unsupported filesystem)
struct UnmountedPartition: Identifiable, Equatable, Hashable {
    var id: String { deviceIdentifier }

    /// Device identifier (e.g., "disk18s1")
    let deviceIdentifier: String

    /// Filesystem type or content (e.g., "Linux", "EXT4", "83")
    let filesystem: String

    /// Size in bytes
    let size: Int64
}

// MARK: - Device Parsing

extension USBDevice {
    /// Creates a USBDevice from diskutil plist output
    static func from(diskutilInfo: [String: Any], partitions: [[String: Any]]) -> USBDevice? {
        guard let deviceId = diskutilInfo["DeviceIdentifier"] as? String else {
            return nil
        }
        
        // Filter out disk images and virtual devices
        let busProtocol = diskutilInfo["BusProtocol"] as? String ?? ""
        let virtualOrPhysical = diskutilInfo["VirtualOrPhysical"] as? String ?? "Physical"
        
        if busProtocol == "Disk Image" || virtualOrPhysical == "Virtual" {
            return nil
        }
        
        let name = diskutilInfo["MediaName"] as? String ?? "Unknown Device"
        let vendor = diskutilInfo["IORegistryEntryName"] as? String
        let size = diskutilInfo["Size"] as? Int64 ?? (diskutilInfo["TotalSize"] as? Int64 ?? 0)
        let isRemovable = diskutilInfo["Removable"] as? Bool ?? diskutilInfo["RemovableMedia"] as? Bool ?? false
        // diskutil uses "Internal" (true = internal), so external = !Internal
        let isInternal = diskutilInfo["Internal"] as? Bool ?? true
        let isExternal = !isInternal
        let isRemovableOrExternal = diskutilInfo["RemovableMediaOrExternalDevice"] as? Bool ?? false
        
        // Must be removable or external to be a USB drive
        guard isRemovable || isExternal || isRemovableOrExternal else {
            return nil
        }
        
        // Parse mount points and unmounted partitions
        var mountPoints: [MountPoint] = []
        var unmountedPartitions: [UnmountedPartition] = []

        for partition in partitions {
            let mountPoint = partition["MountPoint"] as? String
            let fs = partition["FilesystemType"] as? String ?? partition["Content"] as? String ?? "Unknown"
            let partitionId = partition["DeviceIdentifier"] as? String ?? ""

            if let mountPoint = mountPoint, !mountPoint.isEmpty,
               let volName = partition["VolumeName"] as? String {
                // Mounted partition
                let available = partition["FreeSpace"] as? Int64 ?? 0
                let total = partition["Size"] as? Int64 ?? 0

                mountPoints.append(MountPoint(
                    path: mountPoint,
                    volumeName: volName,
                    filesystem: fs,
                    availableSpace: available,
                    totalSpace: total
                ))
            } else if !partitionId.isEmpty {
                // Unmounted partition - capture it for detection
                let partitionSize = partition["Size"] as? Int64 ?? 0

                unmountedPartitions.append(UnmountedPartition(
                    deviceIdentifier: partitionId,
                    filesystem: fs,
                    size: partitionSize
                ))
            }
        }

        return USBDevice(
            id: "/dev/\(deviceId)",
            name: name,
            vendor: vendor,
            size: size,
            isRemovable: isRemovable || isRemovableOrExternal,
            isExternal: isExternal || isRemovableOrExternal,
            mountPoints: mountPoints,
            unmountedPartitions: unmountedPartitions
        )
    }
}
