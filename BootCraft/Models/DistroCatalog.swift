import Foundation

/// Represents a downloadable Linux distribution
struct DownloadableDistro: Identifiable, Hashable {
    let id = UUID()
    let name: String
    let version: String
    let variant: String  // e.g., "Desktop", "Server", "Minimal"
    let architecture: String  // e.g., "x86_64", "arm64"
    let downloadURL: URL
    let size: Int64?  // Size in bytes, if known
    let checksumURL: URL?  // URL to checksum file
    let distroType: LinuxDistro
    
    var displayName: String {
        "\(name) \(version) \(variant)"
    }
    
    var formattedSize: String {
        guard let size = size else { return "Unknown size" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}

/// Catalog of popular Linux distributions with download links
/// Updated: December 2025
struct DistroCatalog {
    
    /// Get all available distros for download
    static var allDistros: [DownloadableDistro] {
        return ubuntu + fedora + debian + archLinux + linuxMint + manjaro + pop_OS + zorinos + cachyos
    }
    
    /// Group distros by type
    static var groupedByType: [LinuxDistro: [DownloadableDistro]] {
        Dictionary(grouping: allDistros, by: { $0.distroType })
    }
    
    // MARK: - Ubuntu (Latest: 25.10 Questing Quokka, LTS: 24.04)
    static var ubuntu: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "Ubuntu",
                version: "25.10",
                variant: "Desktop",
                architecture: "x86_64",
                downloadURL: URL(string: "https://releases.ubuntu.com/25.10/ubuntu-25.10-desktop-amd64.iso")!,
                size: 5_800_000_000,
                checksumURL: URL(string: "https://releases.ubuntu.com/25.10/SHA256SUMS"),
                distroType: .ubuntu
            ),
            DownloadableDistro(
                name: "Ubuntu",
                version: "24.04.3 LTS",
                variant: "Desktop",
                architecture: "x86_64",
                downloadURL: URL(string: "https://releases.ubuntu.com/24.04.3/ubuntu-24.04.3-desktop-amd64.iso")!,
                size: 5_700_000_000,
                checksumURL: URL(string: "https://releases.ubuntu.com/24.04.3/SHA256SUMS"),
                distroType: .ubuntu
            ),
            DownloadableDistro(
                name: "Ubuntu",
                version: "24.04.3 LTS",
                variant: "Server",
                architecture: "x86_64",
                downloadURL: URL(string: "https://releases.ubuntu.com/24.04.3/ubuntu-24.04.3-live-server-amd64.iso")!,
                size: 2_600_000_000,
                checksumURL: URL(string: "https://releases.ubuntu.com/24.04.3/SHA256SUMS"),
                distroType: .ubuntu
            )
        ]
    }
    
    // MARK: - Fedora (Latest: 43, released Oct 2025)
    static var fedora: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "Fedora",
                version: "43",
                variant: "Workstation",
                architecture: "x86_64",
                downloadURL: URL(string: "https://download.fedoraproject.org/pub/fedora/linux/releases/43/Workstation/x86_64/iso/Fedora-Workstation-Live-x86_64-43-1.1.iso")!,
                size: 2_400_000_000,
                checksumURL: URL(string: "https://download.fedoraproject.org/pub/fedora/linux/releases/43/Workstation/x86_64/iso/Fedora-Workstation-43-1.1-x86_64-CHECKSUM"),
                distroType: .fedora
            ),
            DownloadableDistro(
                name: "Fedora",
                version: "43",
                variant: "Server",
                architecture: "x86_64",
                downloadURL: URL(string: "https://download.fedoraproject.org/pub/fedora/linux/releases/43/Server/x86_64/iso/Fedora-Server-dvd-x86_64-43-1.1.iso")!,
                size: 2_600_000_000,
                checksumURL: nil,
                distroType: .fedora
            ),
            DownloadableDistro(
                name: "Fedora",
                version: "43",
                variant: "KDE Plasma",
                architecture: "x86_64",
                downloadURL: URL(string: "https://download.fedoraproject.org/pub/fedora/linux/releases/43/Spins/x86_64/iso/Fedora-KDE-Live-x86_64-43-1.1.iso")!,
                size: 2_500_000_000,
                checksumURL: nil,
                distroType: .fedora
            )
        ]
    }
    
    // MARK: - Debian
    static var debian: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "Debian",
                version: "12.9",
                variant: "Desktop (GNOME)",
                architecture: "x86_64",
                downloadURL: URL(string: "https://cdimage.debian.org/debian-cd/current-live/amd64/iso-hybrid/debian-live-12.9.0-amd64-gnome.iso")!,
                size: 3_400_000_000,
                checksumURL: URL(string: "https://cdimage.debian.org/debian-cd/current-live/amd64/iso-hybrid/SHA256SUMS"),
                distroType: .debian
            ),
            DownloadableDistro(
                name: "Debian",
                version: "12.9",
                variant: "Netinstall",
                architecture: "x86_64",
                downloadURL: URL(string: "https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/debian-12.9.0-amd64-netinst.iso")!,
                size: 700_000_000,
                checksumURL: URL(string: "https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/SHA256SUMS"),
                distroType: .debian
            )
        ]
    }
    
    // MARK: - Arch Linux (Dec 2025: 2025.12.01)
    static var archLinux: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "Arch Linux",
                version: "2025.12.01",
                variant: "Standard",
                architecture: "x86_64",
                downloadURL: URL(string: "https://geo.mirror.pkgbuild.com/iso/2025.12.01/archlinux-2025.12.01-x86_64.iso")!,
                size: 1_400_000_000,
                checksumURL: URL(string: "https://geo.mirror.pkgbuild.com/iso/2025.12.01/sha256sums.txt"),
                distroType: .archlinux
            )
        ]
    }
    
    // MARK: - Linux Mint (Latest stable: 22.3)
    static var linuxMint: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "Linux Mint",
                version: "22.3",
                variant: "Cinnamon",
                architecture: "x86_64",
                downloadURL: URL(string: "https://mirrors.kernel.org/linuxmint/stable/22.3/linuxmint-22.3-cinnamon-64bit.iso")!,
                size: 2_900_000_000,
                checksumURL: URL(string: "https://mirrors.kernel.org/linuxmint/stable/22.3/sha256sum.txt"),
                distroType: .linuxMint
            ),
            DownloadableDistro(
                name: "Linux Mint",
                version: "22.3",
                variant: "MATE",
                architecture: "x86_64",
                downloadURL: URL(string: "https://mirrors.kernel.org/linuxmint/stable/22.3/linuxmint-22.3-mate-64bit.iso")!,
                size: 2_800_000_000,
                checksumURL: nil,
                distroType: .linuxMint
            ),
            DownloadableDistro(
                name: "Linux Mint",
                version: "22.3",
                variant: "Xfce",
                architecture: "x86_64",
                downloadURL: URL(string: "https://mirrors.kernel.org/linuxmint/stable/22.3/linuxmint-22.3-xfce-64bit.iso")!,
                size: 2_700_000_000,
                checksumURL: nil,
                distroType: .linuxMint
            )
        ]
    }
    
    // MARK: - Manjaro
    static var manjaro: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "Manjaro",
                version: "25.0",
                variant: "GNOME",
                architecture: "x86_64",
                downloadURL: URL(string: "https://download.manjaro.org/gnome/25.0/manjaro-gnome-25.0-stable-x86_64.iso")!,
                size: 4_000_000_000,
                checksumURL: nil,
                distroType: .manjaro
            ),
            DownloadableDistro(
                name: "Manjaro",
                version: "25.0",
                variant: "KDE Plasma",
                architecture: "x86_64",
                downloadURL: URL(string: "https://download.manjaro.org/kde/25.0/manjaro-kde-25.0-stable-x86_64.iso")!,
                size: 4_100_000_000,
                checksumURL: nil,
                distroType: .manjaro
            ),
            DownloadableDistro(
                name: "Manjaro",
                version: "25.0",
                variant: "Xfce",
                architecture: "x86_64",
                downloadURL: URL(string: "https://download.manjaro.org/xfce/25.0/manjaro-xfce-25.0-stable-x86_64.iso")!,
                size: 3_600_000_000,
                checksumURL: nil,
                distroType: .manjaro
            )
        ]
    }
    
    // MARK: - Pop!_OS (Latest: 24.04 LTS with COSMIC, released Dec 2025)
    static var pop_OS: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "Pop!_OS",
                version: "24.04 LTS",
                variant: "Intel/AMD",
                architecture: "x86_64",
                downloadURL: URL(string: "https://pop-iso.sfo2.cdn.digitaloceanspaces.com/24.04/amd64/intel/latest/pop-os_24.04_amd64_intel_latest.iso")!,
                size: 2_800_000_000,
                checksumURL: URL(string: "https://pop-iso.sfo2.cdn.digitaloceanspaces.com/24.04/amd64/intel/latest/SHA256SUMS"),
                distroType: .pop_os
            ),
            DownloadableDistro(
                name: "Pop!_OS",
                version: "24.04 LTS",
                variant: "NVIDIA",
                architecture: "x86_64",
                downloadURL: URL(string: "https://pop-iso.sfo2.cdn.digitaloceanspaces.com/24.04/amd64/nvidia/latest/pop-os_24.04_amd64_nvidia_latest.iso")!,
                size: 3_000_000_000,
                checksumURL: nil,
                distroType: .pop_os
            )
        ]
    }
    
    // MARK: - Zorin OS
    static var zorinos: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "Zorin OS",
                version: "17.2",
                variant: "Core",
                architecture: "x86_64",
                downloadURL: URL(string: "https://zorinosmirror.com/zorin-os-17.2-core64.iso")!,
                size: 3_500_000_000,
                checksumURL: nil,
                distroType: .zorin
            ),
            DownloadableDistro(
                name: "Zorin OS",
                version: "17.2",
                variant: "Lite",
                architecture: "x86_64",
                downloadURL: URL(string: "https://zorinosmirror.com/zorin-os-17.2-lite64.iso")!,
                size: 2_900_000_000,
                checksumURL: nil,
                distroType: .zorin
            )
        ]
    }
    
    // MARK: - CachyOS
    static var cachyos: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "CachyOS",
                version: "25.12",
                variant: "KDE Plasma",
                architecture: "x86_64",
                downloadURL: URL(string: "https://mirror.cachyos.org/ISO/kde/cachyos-kde-linux-251201.iso")!,
                size: 2_400_000_000,
                checksumURL: nil,
                distroType: .cachyos
            ),
            DownloadableDistro(
                name: "CachyOS",
                version: "25.12",
                variant: "GNOME",
                architecture: "x86_64",
                downloadURL: URL(string: "https://mirror.cachyos.org/ISO/gnome/cachyos-gnome-linux-251201.iso")!,
                size: 2_400_000_000,
                checksumURL: nil,
                distroType: .cachyos
            )
        ]
    }
}
