import XCTest
@testable import BootCraft

final class LinuxDistroTests: XCTestCase {
    
    func testUbuntuDetection() {
        let filenames = [
            "ubuntu-25.10-desktop-amd64.iso",
            "ubuntu-24.04.1-live-server-amd64.iso",
            "ubuntu-22.04-desktop-amd64.iso"
        ]
        
        for name in filenames {
            let distro = LinuxDistro.detect(from: name)
            XCTAssertEqual(distro, .ubuntu, "Failed to detect Ubuntu from '\(name)'")
        }
    }
    
    func testDebianDetection() {
        let filenames = [
            "debian-12.5.0-amd64-netinst.iso",
            "debian-live-12.2.0-amd64-kde.iso"
        ]
        
        for name in filenames {
            let distro = LinuxDistro.detect(from: name)
            XCTAssertEqual(distro, .debian, "Failed to detect Debian from '\(name)'")
        }
    }
    
    func testKaliDetection() {
        let filenames = [
            "kali-linux-2024.1-installer-amd64.iso",
            "kali-linux-2023.4-live-amd64.iso"
        ]
        
        for name in filenames {
            let distro = LinuxDistro.detect(from: name)
            XCTAssertEqual(distro, .kali, "Failed to detect Kali from '\(name)'")
        }
    }
    
    func testArchDetection() {
        let filenames = [
            "archlinux-2024.03.01-x86_64.iso",
            "archlinux-x86_64.iso"
        ]
        
        for name in filenames {
            let distro = LinuxDistro.detect(from: name)
            XCTAssertEqual(distro, .archlinux, "Failed to detect Arch Linux from '\(name)'")
        }
    }
    
    func testFedoraDetection() {
        let filenames = [
            "Fedora-Workstation-Live-x86_64-40-1.1.iso",
            "Fedora-Server-dvd-x86_64-39-1.5.iso"
        ]
        
        for name in filenames {
            let distro = LinuxDistro.detect(from: name)
            XCTAssertEqual(distro, .fedora, "Failed to detect Fedora from '\(name)'")
        }
    }
    
    func testDerivativeDetection() {
        // Mint should be detected as Mint, not Ubuntu
        XCTAssertEqual(LinuxDistro.detect(from: "linuxmint-21.3-cinnamon-64bit.iso"), .linuxMint)
        // Pop!_OS should be detected as Pop, not Ubuntu
        XCTAssertEqual(LinuxDistro.detect(from: "pop-os_22.04_amd64_intel_39.iso"), .pop_os)
    }
    
    func testUnknownDetection() {
        let name = "random-data-file.iso"
        let distro = LinuxDistro.detect(from: name)
        XCTAssertEqual(distro, .other, "Should return .other for unknown ISO '\(name)'")
    }
    
    func testMetadataIntegrity() {
        // Ensure every distro has non-empty boot parameters
        for distro in LinuxDistro.allCases {
            if distro == .other { continue }
            
            let metadata = distro.metadata
            XCTAssertFalse(metadata.kernelISOPath.isEmpty, "\(distro) should have a kernel path")
            XCTAssertFalse(metadata.initrdISOPath.isEmpty, "\(distro) should have an initrd path")
            XCTAssertFalse(metadata.squashfsISOPath.isEmpty, "\(distro) should have a squashfs path")
            XCTAssertFalse(metadata.bootParams.isEmpty, "\(distro) should have boot parameters")
        }
    }
}
