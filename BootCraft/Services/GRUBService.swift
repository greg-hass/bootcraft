import Foundation

/// Protocol for GRUB configuration management
protocol GRUBServiceProtocol: AnyObject {
    var logger: Loggable? { get set }
    func installGRUB(to mountPoint: URL) async throws
    func writeGRUBConfig(to mountPoint: URL, isos: [ISOFile], config: BootCraftConfiguration) async throws
    func updateGRUBConfig(for mountPoint: URL, config: BootCraftConfiguration) async throws
}

/// Service for installing and configuring GRUB bootloader
class GRUBService: GRUBServiceProtocol {
    weak var logger: Loggable?

    // MARK: - Installation

    /// Sets up GRUB configuration on a formatted USB device
    /// Note: The bootloader (BOOTX64.EFI) is already installed via the pre-built EFI image
    /// - Parameter mountPoint: Mount point of the DATA partition (e.g., /Volumes/BOOTCRAFT)
    func installGRUB(to mountPoint: URL) async throws {
        logger?.log("Initializing GRUB configuration at \(mountPoint.path)...", type: .info)
        let fileManager = FileManager.default

        // Create ISO directory on the data partition
        logger?.log("Creating /\(BootCraftConfiguration.isoDirectoryName) directory...", type: .command)
        let isoDir = mountPoint.appendingPathComponent(BootCraftConfiguration.isoDirectoryName)
        try fileManager.createDirectory(at: isoDir, withIntermediateDirectories: true)

        // Create GRUB directory structure on data partition (for grub.cfg)
        logger?.log("Creating GRUB directory structure...", type: .command)
        let grubDir = mountPoint.appendingPathComponent(StorageConstants.bootDirectoryName).appendingPathComponent("grub")
        try fileManager.createDirectory(at: grubDir, withIntermediateDirectories: true)

        // Copy bundled GRUB files (theme, background)
        logger?.log("Searching for ISO files and updating GRUB menu...", type: .info)
        try await copyBundledGRUBFiles(to: grubDir)

        // Create initial grub.cfg on data partition
        logger?.log("Generating boot configuration...", type: .command)
        let configURL = grubDir.appendingPathComponent(BootCraftConfiguration.grubConfigFilename)
        let initialConfig = generateGRUBConfig(for: [], config: BootCraftConfiguration())
        try initialConfig.write(to: configURL, atomically: true, encoding: .utf8)

        logger?.log("GRUB configuration complete!", type: .success)
    }

    /// Finds the EFI partition for the given data partition mount point
    private func findEFIPartition(for dataPartitionMount: URL) async throws -> URL {
        // Get the device identifier from the mount point
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        task.arguments = ["info", "-plist", dataPartitionMount.path]

        let outputPipe = Pipe()
        task.standardOutput = outputPipe
        task.standardError = Pipe()

        try task.run()
        task.waitUntilExit()

        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        guard let plist = try? PropertyListSerialization.propertyList(from: outputData, format: nil) as? [String: Any],
              let deviceId = plist["DeviceIdentifier"] as? String else {
            throw GRUBError.installationFailed(reason: "Could not determine device identifier")
        }

        // Extract the base disk (e.g., disk18s2 -> disk18)
        let baseDisk = deviceId.replacingOccurrences(of: #"s\d+$"#, with: "", options: .regularExpression)
        logger?.log("Base disk: \(baseDisk)", type: .info)

        // The EFI partition should be mounted at /Volumes/EFI (created by our format command)
        // Check if it's already mounted
        let efiMountPath = URL(fileURLWithPath: "/Volumes/EFI")
        if FileManager.default.fileExists(atPath: efiMountPath.path) {
            logger?.log("EFI partition found at /Volumes/EFI", type: .success)
            return efiMountPath
        }

        // If not mounted, find and mount it
        // Our partition scheme creates: disk18s1 (hidden EFI), disk18s2 (our FAT32 EFI), disk18s3 (BOOTCRAFT)
        // We want disk18s2 which should be named "EFI"
        let listTask = Process()
        listTask.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        listTask.arguments = ["list", "-plist", baseDisk]

        let listPipe = Pipe()
        listTask.standardOutput = listPipe
        listTask.standardError = Pipe()

        try listTask.run()
        listTask.waitUntilExit()

        let listData = listPipe.fileHandleForReading.readDataToEndOfFile()
        guard let listPlist = try? PropertyListSerialization.propertyList(from: listData, format: nil) as? [String: Any],
              let allDisks = listPlist["AllDisksAndPartitions"] as? [[String: Any]],
              let diskInfo = allDisks.first,
              let partitions = diskInfo["Partitions"] as? [[String: Any]] else {
            throw GRUBError.installationFailed(reason: "Could not list partitions")
        }

        // Find the partition named "EFI" with FAT32 filesystem
        var efiPartition: String?
        for partition in partitions {
            if let name = partition["VolumeName"] as? String,
               let identifier = partition["DeviceIdentifier"] as? String,
               name == "EFI" {
                efiPartition = identifier
                break
            }
        }

        guard let efiPartition = efiPartition else {
            throw GRUBError.installationFailed(reason: "Could not find EFI partition named 'EFI'")
        }

        // Mount the EFI partition
        logger?.log("Mounting EFI partition \(efiPartition)...", type: .command)
        let mountTask = Process()
        mountTask.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        mountTask.arguments = ["mount", efiPartition]
        try mountTask.run()
        mountTask.waitUntilExit()

        // Wait for mount
        try await Task.sleep(nanoseconds: 1_000_000_000)

        // Get the mount point
        let infoTask = Process()
        infoTask.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        infoTask.arguments = ["info", "-plist", efiPartition]

        let infoPipe = Pipe()
        infoTask.standardOutput = infoPipe
        infoTask.standardError = Pipe()

        try infoTask.run()
        infoTask.waitUntilExit()

        let infoData = infoPipe.fileHandleForReading.readDataToEndOfFile()
        guard let infoPlist = try? PropertyListSerialization.propertyList(from: infoData, format: nil) as? [String: Any],
              let mountPointStr = infoPlist["MountPoint"] as? String,
              !mountPointStr.isEmpty else {
            throw GRUBError.installationFailed(reason: "EFI partition failed to mount")
        }

        logger?.log("EFI partition mounted at: \(mountPointStr)", type: .success)
        return URL(fileURLWithPath: mountPointStr)
    }

    /// Installs GRUB EFI bootloader to the EFI partition
    private func installEFIBootloader(to efiPartition: URL) async throws {
        let fileManager = FileManager.default

        // Create EFI/BOOT directory structure
        let bootDir = efiPartition.appendingPathComponent("EFI").appendingPathComponent("BOOT")
        try fileManager.createDirectory(at: bootDir, withIntermediateDirectories: true)

        let efiOutput = bootDir.appendingPathComponent("BOOTX64.EFI")
        let grubMkstandalone = "/opt/homebrew/bin/x86_64-elf-grub-mkstandalone"

        guard fileManager.fileExists(atPath: grubMkstandalone) else {
            throw GRUBError.installationFailed(reason: "GRUB not found. Install with: brew install x86_64-elf-grub")
        }

        // Create embedded config that searches for main grub.cfg
        let tempCfg = FileManager.default.temporaryDirectory.appendingPathComponent("grub-embed.cfg")
        let embedConfig = """
        # Embedded GRUB config - searches for main config
        insmod part_gpt
        insmod fat
        insmod exfat
        insmod search
        insmod configfile

        search --no-floppy --set=root --file /boot/grub/grub.cfg

        if [ -f /boot/grub/grub.cfg ]; then
            configfile /boot/grub/grub.cfg
        else
            echo "BootCraft: Could not find /boot/grub/grub.cfg"
            echo "Press any key..."
            read
        fi
        """
        try embedConfig.write(to: tempCfg, atomically: true, encoding: .utf8)

        // Run grub-mkstandalone
        let task = Process()
        task.executableURL = URL(fileURLWithPath: grubMkstandalone)
        task.arguments = [
            "-O", "x86_64-efi",
            "-o", efiOutput.path,
            "boot/grub/grub.cfg=\(tempCfg.path)"
        ]

        let errorPipe = Pipe()
        task.standardOutput = Pipe()
        task.standardError = errorPipe

        try task.run()
        task.waitUntilExit()

        try? fileManager.removeItem(at: tempCfg)

        if task.terminationStatus != 0 {
            let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let errorMsg = String(data: errorData, encoding: .utf8) ?? "Unknown error"
            throw GRUBError.installationFailed(reason: "grub-mkstandalone failed: \(errorMsg)")
        }

        logger?.log("BOOTX64.EFI created successfully", type: .success)
    }
    
    /// Copies bundled GRUB files to the USB device
    private func copyBundledGRUBFiles(to grubDir: URL) async throws {
        let fileManager = FileManager.default

        // Get bundled GRUB resources
        guard let grubResourceURL = Bundle.main.resourceURL?.appendingPathComponent("GRUB") else {
            // If no bundled files, create minimal structure
            try await createMinimalGRUBSetup(at: grubDir)
            return
        }

        if fileManager.fileExists(atPath: grubResourceURL.path) {
            // Copy all GRUB files
            let contents = try fileManager.contentsOfDirectory(at: grubResourceURL, includingPropertiesForKeys: nil)
            for item in contents {
                // Skip the backgrounds directory, we'll copy the background separately
                if item.lastPathComponent == "backgrounds" {
                    continue
                }
                let destURL = grubDir.appendingPathComponent(item.lastPathComponent)
                if fileManager.fileExists(atPath: destURL.path) {
                    try fileManager.removeItem(at: destURL)
                }
                try fileManager.copyItem(at: item, to: destURL)
            }

            // Copy background image
            let backgroundSource = grubResourceURL.appendingPathComponent("backgrounds/background.png")
            if fileManager.fileExists(atPath: backgroundSource.path) {
                let backgroundDest = grubDir.appendingPathComponent("background.png")
                if fileManager.fileExists(atPath: backgroundDest.path) {
                    try fileManager.removeItem(at: backgroundDest)
                }
                try fileManager.copyItem(at: backgroundSource, to: backgroundDest)
            }
        } else {
            try await createMinimalGRUBSetup(at: grubDir)
        }
    }
    
    /// Creates a minimal GRUB setup when bundled files aren't available
    private func createMinimalGRUBSetup(at grubDir: URL) async throws {
        // Create necessary subdirectories
        let i386Dir = grubDir.appendingPathComponent("i386-pc")
        let x64EfiDir = grubDir.appendingPathComponent("x86_64-efi")
        
        try FileManager.default.createDirectory(at: i386Dir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: x64EfiDir, withIntermediateDirectories: true)
        
        // Note: In a production app, we would either bundle pre-compiled GRUB files
        // or use Homebrew's grub package. For now, we'll create placeholder files
        // and rely on the user having GRUB installed, or we can add that later.
    }
    
    // MARK: - Configuration Generation
    
    /// Generates GRUB configuration file content for the given ISOs
    func generateGRUBConfig(for isos: [ISOFile], config: BootCraftConfiguration) -> String {
        var lines: [String] = []

        // Header
        lines.append("# BootCraft GRUB Configuration")
        lines.append("# Generated automatically - do not edit manually")
        lines.append("")

        // Global settings
        lines.append("set timeout=\(config.bootMenuTimeout)")
        lines.append("set default=\(config.defaultEntry)")

        if config.resolution != .auto {
            lines.append("set gfxmode=\(config.resolution.rawValue)")
        }

        lines.append("")

        // Text mode (fonts not available for gfxterm on standalone EFI)
        lines.append("# Display configuration - using console (text mode)")
        lines.append("terminal_output console")
        lines.append("set menu_color_normal=cyan/black")
        lines.append("set menu_color_highlight=black/cyan")
        lines.append("")

        lines.append("# Load required modules")
        lines.append("insmod part_gpt")
        lines.append("insmod part_msdos")
        lines.append("insmod fat")
        lines.append("insmod ntfs")
        lines.append("insmod hfsplus")
        lines.append("insmod ntfs")
        lines.append("insmod iso9660")
        lines.append("insmod loopback")
        lines.append("insmod linux")
        lines.append("insmod chain")
        lines.append("")

        // Add title header
        lines.append("# Boot menu title")
        lines.append("menuentry \"━━━━━━  BootCraft Multi-Boot USB  ━━━━━━\" --class title {")
        lines.append("    true")
        lines.append("}")
        lines.append("")

        // Menu entries for each ISO
        if isos.isEmpty {
            lines.append("menuentry \"No ISOs found - Add ISOs to /\(BootCraftConfiguration.isoDirectoryName)/\" {")
            lines.append("    echo \"Please copy ISO files to the \(BootCraftConfiguration.isoDirectoryName) folder\"")
            lines.append("    echo \"Then regenerate this configuration\"")
            lines.append("    sleep 5")
            lines.append("}")
        } else {
            for (index, iso) in isos.enumerated() {
                lines.append(contentsOf: generateMenuEntry(for: iso, index: index))
                lines.append("")
            }
        }

        // System menu separator
        lines.append("# System utilities")
        lines.append("menuentry \"━━━━━━━━━━  System  ━━━━━━━━━━\" --class title {")
        lines.append("    true")
        lines.append("}")
        lines.append("")

        // System menu entries
        lines.append("menuentry \"  Reboot System\" --class restart {")
        lines.append("    reboot")
        lines.append("}")
        lines.append("")
        lines.append("menuentry \"  Shutdown\" --class shutdown {")
        lines.append("    halt")
        lines.append("}")

        return lines.joined(separator: "\n")
    }
    
    /// Generates a GRUB menu entry for a single ISO (extracted mode)
    /// Boots from extracted kernel/initrd/squashfs instead of loopback mounting the ISO
    private func generateMenuEntry(for iso: ISOFile, index: Int) -> [String] {
        var lines: [String] = []
        // Sanitize name to match extraction logic (replace dots/spaces with underscores)
        let rawName = iso.url.deletingPathExtension().lastPathComponent
        let isoName = rawName.replacingOccurrences(of: ".", with: "_")
                             .replacingOccurrences(of: " ", with: "_")
        
        // Paths to extracted files
        let bootDir = "/boot/\(isoName)"
        let liveOSDir = "/LiveOS/\(isoName)"
        let persistDir = "/persistence/\(isoName)"
        
        // Add icon class based on distro type for visual distinction
        let distroClass = iso.distroType.displayName.lowercased().replacingOccurrences(of: " ", with: "-")
        
        // Regular boot entry
        lines.append("menuentry \"  \(iso.name)\" --class \(distroClass) --class linux {")
        lines.append("    search --no-floppy --set=root --label BOOTCRAFT")
        lines.append(generateBootCommands(for: iso, bootDir: bootDir, liveOSDir: liveOSDir, withPersistence: false))
        lines.append("}")
        
        // Add persistence entry if distro supports it
        if iso.distroType.supportsPersistence {
            lines.append("")
            lines.append("menuentry \"  \(iso.name) (Persistent)\" --class \(distroClass) --class linux {")
            lines.append("    search --no-floppy --set=root --label BOOTCRAFT")
            lines.append(generateBootCommands(for: iso, bootDir: bootDir, liveOSDir: liveOSDir, withPersistence: true, persistDir: persistDir))
            lines.append("}")
        }
        
        return lines
    }
    
    /// Generates linux/initrd boot commands based on distro type
    private func generateBootCommands(for iso: ISOFile, bootDir: String, liveOSDir: String, withPersistence: Bool, persistDir: String = "") -> String {
        var lines: [String] = []
        
        let metadata = iso.distroType.metadata
        let rawName = iso.url.deletingPathExtension().lastPathComponent
        let isoName = rawName.replacingOccurrences(of: ".", with: "_")
                             .replacingOccurrences(of: " ", with: "_")
        
        // Finalize boot parameters by replacing placeholders
        var params = metadata.bootParams
            .replacingOccurrences(of: "{name}", with: isoName)
        
        if withPersistence {
            let persistParam = iso.distroType.persistenceParam
                .replacingOccurrences(of: "{name}", with: isoName)
            params += " \(persistParam)"
        }
        
        lines.append("    linux \(bootDir)/vmlinuz \(params)")
        lines.append("    initrd \(bootDir)/initrd.img")
        
        return lines.joined(separator: "\n")
    }
    
    /// Writes GRUB configuration to the device
    /// The grub.cfg must be on the EFI partition (FAT32) since embedded GRUB looks there
    func writeGRUBConfig(to mountPoint: URL, isos: [ISOFile], config: BootCraftConfiguration) async throws {
        let configContent = generateGRUBConfig(for: isos, config: config)

        // Find the EFI partition - grub.cfg must be there (FAT32)
        let efiMountPoint = try await findEFIPartition(for: mountPoint)
        
        // Write to /grub/ on EFI partition (matching embedded config expectations)
        let grubDir = efiMountPoint.appendingPathComponent("grub")

        // Ensure directory exists
        try FileManager.default.createDirectory(at: grubDir, withIntermediateDirectories: true)

        let configURL = grubDir.appendingPathComponent(BootCraftConfiguration.grubConfigFilename)

        try configContent.write(to: configURL, atomically: true, encoding: .utf8)
        logger?.log("GRUB configuration updated successfully", type: .success)
    }

    /// Updates the GRUB configuration with current ISOs on the device
    func updateGRUBConfig(for mountPoint: URL, config: BootCraftConfiguration) async throws {
        let isoService = ISOService()
        let isos = try await isoService.getISOsOnDevice(mountPoint: mountPoint)
        try await writeGRUBConfig(to: mountPoint, isos: isos, config: config)
    }

    /// Reinstalls just the BOOTX64.EFI bootloader
    func reinstallBootloader(for mountPoint: URL) async throws {
        logger?.log("Reinstalling UEFI bootloader...", type: .info)
        let efiMountPoint = try await findEFIPartition(for: mountPoint)
        try await installEFIBootloader(to: efiMountPoint)
        logger?.log("Bootloader reinstalled successfully!", type: .success)
    }
}

// MARK: - Errors

enum GRUBError: LocalizedError {
    case installationFailed(reason: String)
    case configGenerationFailed(reason: String)
    case bundledFilesNotFound
    
    var errorDescription: String? {
        switch self {
        case .installationFailed(let reason):
            return "GRUB installation failed: \(reason)"
        case .configGenerationFailed(let reason):
            return "Configuration generation failed: \(reason)"
        case .bundledFilesNotFound:
            return "Bundled GRUB files not found"
        }
    }
}
