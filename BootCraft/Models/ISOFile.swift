import Foundation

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
    
    /// GRUB boot configuration for this distribution
    var bootConfig: GRUBBootConfig {
        switch self {
        case .ubuntu, .linuxMint, .pop_os, .elementary, .zorin:
            return GRUBBootConfig(
                kernelPath: "/casper/vmlinuz",
                initrdPath: "/casper/initrd",
                bootParams: "boot=casper"
            )
        case .debian, .kali:
            return GRUBBootConfig(
                kernelPath: "/live/vmlinuz",
                initrdPath: "/live/initrd.img",
                bootParams: "boot=live"
            )
        case .fedora:
            return GRUBBootConfig(
                kernelPath: "/images/pxeboot/vmlinuz",
                initrdPath: "/images/pxeboot/initrd.img",
                bootParams: "root=live:CDLABEL=Fedora-Live rd.live.image"
            )
        case .archlinux, .endeavouros, .cachyos:
            return GRUBBootConfig(
                kernelPath: "/arch/boot/x86_64/vmlinuz-linux",
                initrdPath: "/arch/boot/x86_64/initramfs-linux.img",
                bootParams: "archisobasedir=arch archisolabel=ARCH"
            )
        case .manjaro:
            return GRUBBootConfig(
                kernelPath: "/boot/vmlinuz-x86_64",
                initrdPath: "/boot/initramfs-x86_64.img",
                bootParams: "misobasedir=manjaro misolabel=MANJARO"
            )
        case .opensuse:
            return GRUBBootConfig(
                kernelPath: "/boot/x86_64/loader/linux",
                initrdPath: "/boot/x86_64/loader/initrd",
                bootParams: ""
            )
        case .centos:
            return GRUBBootConfig(
                kernelPath: "/images/pxeboot/vmlinuz",
                initrdPath: "/images/pxeboot/initrd.img",
                bootParams: "root=live:CDLABEL=CentOS"
            )
        case .unknown:
            // Generic fallback - may not work for all distros
            return GRUBBootConfig(
                kernelPath: "/casper/vmlinuz",
                initrdPath: "/casper/initrd",
                bootParams: "boot=casper"
            )
        }
    }
    
    /// Detect distribution from filename
    static func detect(from filename: String) -> LinuxDistro {
        let lower = filename.lowercased()
        
        for distro in LinuxDistro.allCases {
            if lower.contains(distro.rawValue.lowercased()) {
                return distro
            }
        }
        
        // Special cases
        if lower.contains("mint") { return .linuxMint }
        if lower.contains("pop") { return .pop_os }
        if lower.contains("arch") { return .archlinux }
        if lower.contains("suse") { return .opensuse }
        
        return .unknown
    }
}

/// GRUB boot configuration for a Linux distribution
struct GRUBBootConfig {
    let kernelPath: String
    let initrdPath: String
    let bootParams: String
}
