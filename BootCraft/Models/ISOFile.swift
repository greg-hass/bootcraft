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
    
    /// Creates an ISOFile with explicit values (used for reconstructing from extracted directories)
    init(id: UUID, url: URL, name: String, size: Int64, distroType: LinuxDistro) {
        self.id = id
        self.url = url
        self.name = name
        self.size = size
        self.distroType = distroType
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
