import Foundation
import SwiftUI

/// Represents an ISO file that can be added to a bootable USB
struct ISOFile: Identifiable, Equatable, Hashable {
    let id: UUID
    
    /// URL to the ISO file
    let url: URL
    
    /// Display name (usually extracted from filename)
    var name: String
    
    /// File size in bytes
    let size: Int64
    
    /// Whether this ISO is selected for inclusion in USB creation
    var isSelected: Bool = false
    
    /// Custom boot parameters (if any)
    var customBootParams: String?
    
    /// Detected Linux distribution type
    var distroType: LinuxDistro
    
    /// Human-readable file size
    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
    
    /// Filename without extension
    var baseName: String {
        url.deletingPathExtension().lastPathComponent
    }
    
    init(url: URL) throws {
        self.id = UUID()
        self.url = url
        
        // Get file size
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        self.size = attributes[.size] as? Int64 ?? 0
        
        // Extract name from filename
        let filename = url.deletingPathExtension().lastPathComponent
        self.name = Self.prettifyName(filename)
        
        // Detect distro type
        self.distroType = LinuxDistro.detect(from: filename)
    }
    
    /// Creates a prettier display name from ISO filename
    private static func prettifyName(_ filename: String) -> String {
        var name = filename
        
        // Remove common suffixes
        let suffixes = ["-desktop", "-live", "-amd64", "-x86_64", "-x64", "-minimal"]
        for suffix in suffixes {
            name = name.replacingOccurrences(of: suffix, with: "", options: .caseInsensitive)
        }
        
        // Replace separators with spaces
        name = name.replacingOccurrences(of: "-", with: " ")
        name = name.replacingOccurrences(of: "_", with: " ")
        
        // Capitalize words
        return name.capitalized
    }
}

/// Known Linux distribution types with their boot configurations
enum LinuxDistro: String, CaseIterable {
    case ubuntu
    case debian
    case fedora
    case archlinux
    case linuxMint
    case manjaro
    case opensuse
    case centos
    case kali
    case pop_os
    case elementary
    case zorin
    case endeavouros
    case cachyos
    case unknown
    
    /// Display name for the distribution
    var displayName: String {
        switch self {
        case .ubuntu: return "Ubuntu"
        case .debian: return "Debian"
        case .fedora: return "Fedora"
        case .archlinux: return "Arch Linux"
        case .linuxMint: return "Linux Mint"
        case .manjaro: return "Manjaro"
        case .opensuse: return "openSUSE"
        case .centos: return "CentOS"
        case .kali: return "Kali Linux"
        case .pop_os: return "Pop!_OS"
        case .elementary: return "elementary OS"
        case .zorin: return "Zorin OS"
        case .endeavouros: return "EndeavourOS"
        case .cachyos: return "CachyOS"
        case .unknown: return "Linux"
        }
    }
    
    /// Icon name for the distribution
    /// Asset name for the distro's icon (high resolution local asset)
    var iconName: String? {
        switch self {
        case .ubuntu: return "ubuntu"
        case .debian: return "debian"
        case .fedora: return "fedora"
        case .archlinux: return "archlinux"
        case .linuxMint: return "linuxmint"
        case .manjaro: return "manjaro"
        case .opensuse: return "opensuse"
        case .centos: return "centos"
        case .kali: return "kali"
        case .pop_os: return "popos"
        case .elementary: return "elementary"
        case .zorin: return "zorin"
        case .endeavouros: return "endeavouros"
        case .cachyos: return "cachyos"
        case .unknown: return nil
        }
    }
    
    /// Metadata for extraction and booting
    struct DistroMetadata {
        let kernelISOPath: String
        let initrdISOPath: String
        let squashfsISOPath: String
        let bootParams: String
    }
    
    /// Decentralized metadata configuration
    var metadata: DistroMetadata {
        switch self {
        case .fedora, .centos:
            return DistroMetadata(
                kernelISOPath: "boot/x86_64/loader/linux",
                initrdISOPath: "boot/x86_64/loader/initrd",
                squashfsISOPath: "LiveOS/squashfs.img",
                bootParams: "root=live:LABEL=BOOTCRAFT rd.live.image rd.live.dir=/LiveOS/{name} rhgb quiet"
            )
        case .ubuntu, .linuxMint, .pop_os, .elementary, .zorin:
            return DistroMetadata(
                kernelISOPath: "casper/vmlinuz",
                initrdISOPath: "casper/initrd",
                squashfsISOPath: "casper/minimal.squashfs", // Primary choice
                bootParams: "boot=casper quiet splash"
            )
        case .debian, .kali:
            return DistroMetadata(
                kernelISOPath: "live/vmlinuz",
                initrdISOPath: "live/initrd.img",
                squashfsISOPath: "live/filesystem.squashfs",
                bootParams: "boot=live live-media-path=/LiveOS/{name}/live noprompt quiet splash"
            )
        case .archlinux, .endeavouros, .cachyos:
            return DistroMetadata(
                kernelISOPath: "arch/boot/x86_64/vmlinuz-linux",
                initrdISOPath: "arch/boot/x86_64/initramfs-linux.img",
                squashfsISOPath: "arch/x86_64/airootfs.sfs",
                bootParams: "archisobasedir=/LiveOS/{name} archisolabel=BOOTCRAFT"
            )
        case .manjaro:
            return DistroMetadata(
                kernelISOPath: "boot/vmlinuz-x86_64",
                initrdISOPath: "boot/initramfs-x86_64.img",
                squashfsISOPath: "manjaro/x86_64/rootfs.sfs",
                bootParams: "misobasedir=/LiveOS/{name} misolabel=BOOTCRAFT"
            )
        case .opensuse:
            return DistroMetadata(
                kernelISOPath: "boot/x86_64/loader/linux",
                initrdISOPath: "boot/x86_64/loader/initrd",
                squashfsISOPath: "LiveOS/squashfs.img",
                bootParams: "root=live:LABEL=BOOTCRAFT rd.live.image rd.live.dir=/LiveOS/{name} quiet"
            )
        case .unknown:
            return DistroMetadata(
                kernelISOPath: "casper/vmlinuz",
                initrdISOPath: "casper/initrd",
                squashfsISOPath: "casper/filesystem.squashfs",
                bootParams: "boot=casper quiet"
            )
        }
    }
    
    /// Whether this distro supports persistence
    var supportsPersistence: Bool {
        switch self {
        case .ubuntu, .linuxMint, .pop_os, .elementary, .zorin, .debian, .kali, .fedora:
            return true
        default:
            return false
        }
    }
    
    /// Kernel parameter for enabling persistence
    var persistenceParam: String {
        switch self {
        case .ubuntu, .linuxMint, .pop_os, .elementary, .zorin:
            return "persistent persistent-path=/persistence/{name}"
        case .debian, .kali:
            return "persistence persistence-path=/persistence/{name}"
        case .fedora:
            return "rd.live.overlay=LABEL=BOOTCRAFT rd.live.overlay.overlayfs=1"
        default:
            return ""
        }
    }
    
    /// Detect distribution from filename
    static func detect(from filename: String) -> LinuxDistro {
        let lower = filename.lowercased()
        
        // Check specific derivatives first
        if lower.contains("mint") { return .linuxMint }
        if lower.contains("pop-os") || lower.contains("pop_os") || lower.contains("pop-os") { return .pop_os }
        if lower.contains("kali") { return .kali }
        if lower.contains("elementary") { return .elementary }
        if lower.contains("zorin") { return .zorin }
        if lower.contains("endeavour") { return .endeavouros }
        if lower.contains("manjaro") { return .manjaro }
        if lower.contains("cachyos") { return .cachyos }
        
        // Check base distros
        if lower.contains("ubuntu") { return .ubuntu }
        if lower.contains("debian") { return .debian }
        if lower.contains("fedora") { return .fedora }
        if lower.contains("arch") { return .archlinux }
        if lower.contains("suse") { return .opensuse }
        if lower.contains("centos") { return .centos }
        
        return .unknown
    }
}

/// Persistence configuration for an ISO
struct PersistenceConfig {
    /// Whether persistence is enabled
    var enabled: Bool = false
    
    /// Size of persistence file in MB
    var sizeMB: Int = 4096  // Default 4GB
    
    /// Get size in bytes
    var sizeBytes: Int64 {
        Int64(sizeMB) * 1024 * 1024
    }
    
    /// Formatted size string
    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }
}

// MARK: - Logging Elements

/// Console log entry
struct ConsoleLog: Identifiable, Equatable {
    let id: UUID
    let timestamp: Date
    let message: String
    let type: ConsoleLogType

    init(id: UUID = UUID(), timestamp: Date = Date(), message: String, type: ConsoleLogType) {
        self.id = id
        self.timestamp = timestamp
        self.message = message
        self.type = type
    }

    var formattedTimestamp: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: timestamp)
    }
}

/// Console log types
enum ConsoleLogType: String, CaseIterable {
    case info
    case success
    case warning
    case error
    case command

    var color: Color {
        switch self {
        case .info: return .primary
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        case .command: return .cyan
        }
    }

    var prefix: String {
        switch self {
        case .info: return "ℹ️"
        case .success: return "✅"
        case .warning: return "⚠️"
        case .error: return "❌"
        case .command: return "▶"
        }
    }
}

// MARK: - Protocols

/// Protocol for loggable entities
protocol Loggable: AnyObject {
    func log(_ message: String, type: ConsoleLogType)
    func clearLogs()
}

/// Protocol for progress reporting entities
protocol ProgressReporter: AnyObject {
    func updateProgress(_ progress: Double, step: String)
    func setBusy(_ isBusy: Bool)
}

/// Protocol for disk management operations
protocol DiskServiceProtocol {
    var logger: Loggable? { get set }
    var setupService: SetupServiceProtocol? { get set }
    
    func getConnectedUSBDevices() async throws -> [USBDevice]
    func startMonitoring(callback: @escaping ([USBDevice]) -> Void) async
    func stopMonitoring()
    func unmountDevice(_ device: USBDevice) async throws
    func ejectDevice(_ device: USBDevice) async throws
    func formatDevice(_ device: USBDevice, label: String) async throws
    func runCommand(_ command: String, arguments: [String]) async throws -> String
}

/// Protocol for ISO management operations
protocol ISOServiceProtocol {
    var logger: Loggable? { get set }
    var progressReporter: ProgressReporter? { get set }
    var setupService: SetupServiceProtocol? { get set }
    
    func scanForISOs(in directory: URL) async throws -> [ISOFile]
    func getISOsOnDevice(mountPoint: URL) async throws -> [ISOFile]
    func extractISO(_ iso: ISOFile, to mountPoint: URL) async throws
}

/// Protocol for GRUB configuration management
protocol GRUBServiceProtocol {
    var logger: Loggable? { get set }
    func writeGRUBConfig(to mountPoint: URL, isos: [ISOFile], config: BootCraftConfiguration) async throws
}

/// Protocol for persistence file management
protocol PersistenceServiceProtocol {
    var logger: Loggable? { get set }
    var progressReporter: ProgressReporter? { get set }
    var setupService: SetupServiceProtocol? { get set }
    
    func createPersistenceFile(for iso: ISOFile, at mountPoint: URL, sizeMB: Int) async throws
    func persistenceExists(for iso: ISOFile, at mountPoint: URL) -> Bool
    func deletePersistence(for iso: ISOFile, at mountPoint: URL) async throws
}

/// Protocol for environment validation and tool discovery
protocol SetupServiceProtocol: AnyObject {
    var logger: Loggable? { get set }
    func validateEnvironment() async throws
    func path(for binary: String) -> String?
}

// MARK: - Constants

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
