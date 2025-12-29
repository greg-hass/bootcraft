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
    // MARK: - Ubuntu (Latest: 25.10 Questing Quokka)
    static var ubuntu: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "Ubuntu",
                version: "25.10",
                variant: "Desktop",
                architecture: "x86_64",
                downloadURL: URL(string: "https://releases.ubuntu.com/25.10/ubuntu-25.10-desktop-amd64.iso")!,
                size: 5_300_000_000,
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
    // MARK: - Fedora (Latest: 43)
    static var fedora: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "Fedora",
                version: "43",
                variant: "Workstation",
                architecture: "x86_64",
                downloadURL: URL(string: "https://download.fedoraproject.org/pub/fedora/linux/releases/43/Workstation/x86_64/iso/Fedora-Workstation-Live-43-1.6.x86_64.iso")!,
                size: 2_500_000_000,
                checksumURL: nil,
                distroType: .fedora
            ),
            DownloadableDistro(
                name: "Fedora",
                version: "43",
                variant: "Server",
                architecture: "x86_64",
                downloadURL: URL(string: "https://download.fedoraproject.org/pub/fedora/linux/releases/43/Server/x86_64/iso/Fedora-Server-dvd-x86_64-43-1.6.iso")!,
                size: 2_700_000_000,
                checksumURL: nil,
                distroType: .fedora
            ),
            DownloadableDistro(
                name: "Fedora",
                version: "43",
                variant: "KDE Plasma",
                architecture: "x86_64",
                downloadURL: URL(string: "https://download.fedoraproject.org/pub/fedora/linux/releases/43/Spins/x86_64/iso/Fedora-KDE-Live-x86_64-43-1.6.iso")!,
                size: 2_600_000_000,
                checksumURL: nil,
                distroType: .fedora
            )
        ]
    }
    
    // MARK: - Debian
    // MARK: - Debian (13.2.0 Trixie)
    static var debian: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "Debian",
                version: "13.2.0",
                variant: "Live GNOME (Global)",
                architecture: "x86_64",
                downloadURL: URL(string: "https://cdimage.debian.org/debian-cd/current-live/amd64/iso-hybrid/debian-live-13.2.0-amd64-gnome.iso")!,
                size: 3_400_000_000,
                checksumURL: URL(string: "https://cdimage.debian.org/debian-cd/current-live/amd64/iso-hybrid/SHA256SUMS"),
                distroType: .debian
            ),
            DownloadableDistro(
                name: "Debian",
                version: "13.2.0",
                variant: "Live GNOME (US Mirror)",
                architecture: "x86_64",
                downloadURL: URL(string: "https://mirrors.kernel.org/debian-cd/current-live/amd64/iso-hybrid/debian-live-13.2.0-amd64-gnome.iso")!,
                size: 3_400_000_000,
                checksumURL: nil,
                distroType: .debian
            ),
            DownloadableDistro(
                name: "Debian",
                version: "13.2.0",
                variant: "Live GNOME (EU Mirror)",
                architecture: "x86_64",
                downloadURL: URL(string: "https://laotzu.ftp.acc.umu.se/debian-cd/current-live/amd64/iso-hybrid/debian-live-13.2.0-amd64-gnome.iso")!,
                size: 3_400_000_000,
                checksumURL: nil,
                distroType: .debian
            ),
            DownloadableDistro(
                name: "Debian",
                version: "13.2.0",
                variant: "Netinstall",
                architecture: "x86_64",
                downloadURL: URL(string: "https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/debian-13.2.0-amd64-netinst.iso")!,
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
    // MARK: - Linux Mint (Latest: 22.3 Beta)
    static var linuxMint: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "Linux Mint",
                version: "22.3 Beta",
                variant: "Cinnamon",
                architecture: "x86_64",
                downloadURL: URL(string: "https://mirrors.layeronline.com/linuxmint/testing/linuxmint-22.3-cinnamon-64bit-beta.iso")!,
                size: 3_100_000_000,
                checksumURL: nil,
                distroType: .linuxMint
            ),
            DownloadableDistro(
                name: "Linux Mint",
                version: "22.3 Beta",
                variant: "MATE",
                architecture: "x86_64",
                downloadURL: URL(string: "https://mirrors.layeronline.com/linuxmint/testing/linuxmint-22.3-mate-64bit-beta.iso")!,
                size: 3_000_000_000,
                checksumURL: nil,
                distroType: .linuxMint
            ),
            DownloadableDistro(
                name: "Linux Mint",
                version: "22.3 Beta",
                variant: "Xfce",
                architecture: "x86_64",
                downloadURL: URL(string: "https://mirrors.layeronline.com/linuxmint/testing/linuxmint-22.3-xfce-64bit-beta.iso")!,
                size: 2_900_000_000,
                checksumURL: nil,
                distroType: .linuxMint
            )
        ]
    }
    
    // MARK: - Manjaro
    // MARK: - Manjaro (Using latest stable directory)
    static var manjaro: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "Manjaro",
                version: "24.2.1",
                variant: "GNOME",
                architecture: "x86_64",
                downloadURL: URL(string: "https://download.manjaro.org/gnome/24.2.1/manjaro-gnome-24.2.1-241223-linux612.iso")!,
                size: 4_000_000_000,
                checksumURL: nil,
                distroType: .manjaro
            ),
            DownloadableDistro(
                name: "Manjaro",
                version: "24.2.1",
                variant: "KDE Plasma",
                architecture: "x86_64",
                downloadURL: URL(string: "https://download.manjaro.org/kde/24.2.1/manjaro-kde-24.2.1-241223-linux612.iso")!,
                size: 4_100_000_000,
                checksumURL: nil,
                distroType: .manjaro
            ),
            DownloadableDistro(
                name: "Manjaro",
                version: "24.2.1",
                variant: "Xfce",
                architecture: "x86_64",
                downloadURL: URL(string: "https://download.manjaro.org/xfce/24.2.1/manjaro-xfce-24.2.1-241223-linux612.iso")!,
                size: 3_600_000_000,
                checksumURL: nil,
                distroType: .manjaro
            )
        ]
    }
    
    // MARK: - Pop!_OS (Latest: 24.04 LTS with COSMIC, released Dec 2025)
    // MARK: - Pop!_OS (Latest: 24.04 LTS Build 22)
    static var pop_OS: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "Pop!_OS",
                version: "24.04 LTS",
                variant: "Intel/AMD",
                architecture: "x86_64",
                downloadURL: URL(string: "https://iso.pop-os.org/24.04/amd64/generic/22/pop-os_24.04_amd64_generic_22.iso")!,
                size: 2_800_000_000,
                checksumURL: URL(string: "https://iso.pop-os.org/24.04/amd64/generic/22/SHA256SUMS"),
                distroType: .pop_os
            ),
            DownloadableDistro(
                name: "Pop!_OS",
                version: "24.04 LTS",
                variant: "NVIDIA",
                architecture: "x86_64",
                downloadURL: URL(string: "https://iso.pop-os.org/24.04/amd64/nvidia/22/pop-os_24.04_amd64_nvidia_22.iso")!,
                size: 3_000_000_000,
                checksumURL: URL(string: "https://iso.pop-os.org/24.04/amd64/nvidia/22/SHA256SUMS"),
                distroType: .pop_os
            )
        ]
    }
    
    // MARK: - Zorin OS
    // MARK: - Zorin OS
    static var zorinos: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "Zorin OS",
                version: "18",
                variant: "Core (Official)",
                architecture: "x86_64",
                downloadURL: URL(string: "https://zorinosmirror.com/iso/18/Zorin-OS-18-Core-64-bit.iso")!,
                size: 3_600_000_000,
                checksumURL: nil,
                distroType: .zorin
            ),
            DownloadableDistro(
                name: "Zorin OS",
                version: "18",
                variant: "Core (US Mirror)",
                architecture: "x86_64",
                downloadURL: URL(string: "https://distro.ibiblio.org/zorinos/18/Zorin-OS-18-Core-64-bit.iso")!,
                size: 3_600_000_000,
                checksumURL: nil,
                distroType: .zorin
            ),
            DownloadableDistro(
                name: "Zorin OS",
                version: "18",
                variant: "Core (EU Mirror)",
                architecture: "x86_64",
                downloadURL: URL(string: "https://mirror.23media.com/zorinos/18/Zorin-OS-18-Core-64-bit.iso")!,
                size: 3_600_000_000,
                checksumURL: nil,
                distroType: .zorin
            ),
            DownloadableDistro(
                name: "Zorin OS",
                version: "18",
                variant: "Lite",
                architecture: "x86_64",
                downloadURL: URL(string: "https://zorinosmirror.com/iso/18/Zorin-OS-18-Lite-64-bit.iso")!,
                size: 3_000_000_000,
                checksumURL: nil,
                distroType: .zorin
            )
        ]
    }
    
    // MARK: - CachyOS
    // MARK: - CachyOS
    static var cachyos: [DownloadableDistro] {
        [
            DownloadableDistro(
                name: "CachyOS",
                version: "251129",
                variant: "KDE Plasma",
                architecture: "x86_64",
                downloadURL: URL(string: "https://iso.cachyos.org/desktop/251129/cachyos-desktop-linux-251129.iso")!,
                size: 2_400_000_000,
                checksumURL: URL(string: "https://iso.cachyos.org/desktop/251129/cachyos-desktop-linux-251129.sha256"),
                distroType: .cachyos
            ),
            DownloadableDistro(
                name: "CachyOS",
                version: "251129",
                variant: "GNOME",
                architecture: "x86_64",
                // Note: GNOME ISOs might be released on slightly different schedules or names, 
                // but usually match the daily/release tag.
                downloadURL: URL(string: "https://iso.cachyos.org/desktop/251129/cachyos-desktop-linux-251129-gnome.iso")!,
                size: 2_400_000_000,
                checksumURL: nil,
                distroType: .cachyos
            )
        ]
    }
}
