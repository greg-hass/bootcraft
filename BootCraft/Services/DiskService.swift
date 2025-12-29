import Foundation
import DiskArbitration
import AppKit

/// Protocol for disk management operations
protocol DiskServiceProtocol: AnyObject {
    var logger: Loggable? { get set }
    var setupService: SetupServiceProtocol? { get set }
    
    func getConnectedUSBDevices() async throws -> [USBDevice]
    func startMonitoring(callback: @escaping ([USBDevice]) -> Void) async
    func stopMonitoring()
    func unmountDevice(_ device: USBDevice) async throws
    func ejectDevice(_ device: USBDevice) async throws
    func formatDevice(_ device: USBDevice, mode: DiskFormatMode, label: String) async throws
    func runCommand(_ command: String, arguments: [String]) async throws -> String
}

/// formatting modes
enum DiskFormatMode {
    case bootCraft
    case storage // Generic storage (ExFAT)
}

/// Service for detecting and managing USB storage devices
class DiskService: DiskServiceProtocol {
    private var session: DASession?
    private var lastKnownDevices: [USBDevice] = []
    weak var logger: Loggable?
    weak var setupService: SetupServiceProtocol?
    private var monitoringCallback: (([USBDevice]) -> Void)?

    deinit {
        stopMonitoring()
    }
    
    // MARK: - Device Discovery
    
    /// Gets all currently connected external USB storage devices
    func getConnectedUSBDevices() async throws -> [USBDevice] {
        let output = try await runCommand("/usr/sbin/diskutil", arguments: ["list", "-plist", "external"])
        
        guard let data = output.data(using: .utf8),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let allDisksAndPartitions = plist["AllDisksAndPartitions"] as? [[String: Any]] else {
            return []
        }
        
        var devices: [USBDevice] = []
        
        for diskInfo in allDisksAndPartitions {
            guard let deviceIdentifier = diskInfo["DeviceIdentifier"] as? String else {
                continue
            }
            
            // Skip APFS containers and synthesized disks (which appear separately)
            let content = diskInfo["Content"] as? String ?? ""
            if content.contains("APFS") || content.contains("synthesized") {
                continue
            }
            
            // Get detailed info for this device
            let detailedInfo = try await getDeviceInfo(deviceIdentifier: deviceIdentifier)
            let partitions = diskInfo["Partitions"] as? [[String: Any]] ?? []
            
            // USBDevice.from() handles filtering virtual devices, disk images, etc.
            if let device = USBDevice.from(diskutilInfo: detailedInfo, partitions: partitions) {
                devices.append(device)
            }
        }
        
        return devices
    }
    
    /// Gets detailed information for a specific device
    private func getDeviceInfo(deviceIdentifier: String) async throws -> [String: Any] {
        let output = try await runCommand("/usr/sbin/diskutil", arguments: ["info", "-plist", deviceIdentifier])
        
        guard let data = output.data(using: .utf8),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return [:]
        }
        
        return plist
    }
    
    // MARK: - Device Monitoring
    
    /// Starts monitoring for USB device changes using DiskArbitration
    func startMonitoring(callback: @escaping ([USBDevice]) -> Void) async {
        stopMonitoring()
        self.monitoringCallback = callback
        
        // Setup DiskArbitration session
        session = DASessionCreate(kCFAllocatorDefault)
        guard let session = session else {
            // Fallback to initial fetch if session creation fails
            if let devices = try? await getConnectedUSBDevices() {
                callback(devices)
            }
            return
        }
        
        // Initial fetch
        await refreshDevices()
        
        // Register callbacks
        let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        
        DARegisterDiskAppearedCallback(session, nil, { disk, context in
            let mySelf = Unmanaged<DiskService>.fromOpaque(context!).takeUnretainedValue()
            Task { @MainActor in await mySelf.refreshDevices() }
        }, context)
        
        DARegisterDiskDisappearedCallback(session, nil, { disk, context in
            let mySelf = Unmanaged<DiskService>.fromOpaque(context!).takeUnretainedValue()
            Task { @MainActor in await mySelf.refreshDevices() }
        }, context)
        
        DARegisterDiskDescriptionChangedCallback(session, nil, nil, { disk, keys, context in
            let mySelf = Unmanaged<DiskService>.fromOpaque(context!).takeUnretainedValue()
            Task { @MainActor in await mySelf.refreshDevices() }
        }, context)
        
        DASessionScheduleWithRunLoop(session, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
    }
    
    @MainActor
    private func refreshDevices() async {
        if let devices = try? await getConnectedUSBDevices() {
            if devices != lastKnownDevices {
                lastKnownDevices = devices
                monitoringCallback?(devices)
            }
        }
    }
    
    /// Stops monitoring for device changes
    func stopMonitoring() {
        if let session = session {
            DASessionUnscheduleFromRunLoop(session, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            self.session = nil
        }
        monitoringCallback = nil
    }
    
    // MARK: - Disk Operations
    
    /// Unmounts all volumes on a device
    func unmountDevice(_ device: USBDevice) async throws {
        let safeBsdName = try validateShellArgument(device.bsdName)
        logger?.log("Unmounting all volumes on \(safeBsdName)...", type: .command)
        
        let diskutilPath = setupService?.path(for: StorageConstants.Binaries.diskutil) ?? "/usr/sbin/diskutil"
        _ = try await runPrivilegedCommand("\(diskutilPath) unmountDisk force \(safeBsdName)")
        logger?.log("Successfully unmounted \(safeBsdName)", type: .success)
    }
    
    /// Ejects a device safely
    func ejectDevice(_ device: USBDevice) async throws {
        let safeBsdName = try validateShellArgument(device.bsdName)
        _ = try await runCommand("/usr/sbin/diskutil", arguments: ["eject", safeBsdName])
    }
    
    /// Formats a USB device based on the selected mode
    func formatDevice(_ device: USBDevice, mode: DiskFormatMode = .bootCraft, label: String = StorageConstants.dataVolumeName) async throws {
        switch mode {
        case .bootCraft:
            try await formatForBootCraft(device, label: label)
        case .storage:
            try await formatForStorage(device, label: label)
        }
    }

    /// Internal: Formats with the BootCraft partition scheme (MBR, FAT32 Data + EFI)
    private func formatForBootCraft(_ device: USBDevice, label: String) async throws {
        let safeBsdName = try validateShellArgument(device.bsdName)
        let safeLabel = try sanitizeLabel(label)
        
        logger?.log("Starting format operation on \(device.displayName)...", type: .info)
        logger?.log("Warning: All data on \(safeBsdName) will be erased", type: .warning)

        // Combine all disk operations into a single privileged command to avoid multiple password prompts
        logger?.log("Preparing and formatting disk (this requires one password prompt)...", type: .command)
        
        let path = setupService?.path(for: StorageConstants.Binaries.diskutil) ?? "/usr/sbin/diskutil"
        let efiLabel = StorageConstants.efiVolumeName
        
        // Use full paths and ensure Finder doesn't interfere
        let partitionCommand = """
            /usr/bin/killall Finder 2>/dev/null; \\
            /bin/sleep 1; \\
            \(path) unmountDisk force \(safeBsdName); \\
            \(path) partitionDisk \(safeBsdName) MBR FAT32 "\(safeLabel)" R FAT32 "\(efiLabel)" 200M
            """
        _ = try await runPrivilegedCommand(partitionCommand)

        // Wait for partitions to be ready
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        
        logger?.log("Partition scheme created", type: .success)
        logger?.log("  - Partition 1: \(safeLabel) (FAT32) - ISOs & extracted files", type: .info)
        logger?.log("  - Partition 2: \(efiLabel) (FAT32) - bootloader", type: .info)
        
        // Install bootloader
        try await writePrebuiltEFIImage(to: device)
    }

    /// Internal: Formats as a single ExFAT partition for general storage
    private func formatForStorage(_ device: USBDevice, label: String) async throws {
        let safeBsdName = try validateShellArgument(device.bsdName)
        // For ExFAT, we can allow slightly longer/different labels, but we'll stick to safe chars
        // ExFAT supports labels up to 11 chars usually in these tools, though spec allows more.
        // We will just use the sanitizer for safety.
        let safeLabel = try sanitizeLabel(label)
        
        logger?.log("Starting format operation (Storage Mode) on \(device.displayName)...", type: .info)
        logger?.log("Warning: All data on \(safeBsdName) will be erased", type: .warning)
        
        let path = setupService?.path(for: StorageConstants.Binaries.diskutil) ?? "/usr/sbin/diskutil"
        
        // Use full paths and ensure Finder doesn't interfere
        // For ExFAT, we use MBR for broad compatibility (TVs, older consoles), 
        // though GPT is also valid. MBR matches the BootCraft scheme's compatibility level.
        // Command: diskutil eraseDisk ExFAT "LABEL" MBR <device>
        
        let formatCommand = """
            /usr/bin/killall Finder 2>/dev/null; \\
            /bin/sleep 1; \\
            \(path) unmountDisk force \(safeBsdName); \\
            \(path) eraseDisk ExFAT "\(safeLabel)" MBR \(safeBsdName)
            """
            
        logger?.log("Formatting disk as ExFAT...", type: .command)
        _ = try await runPrivilegedCommand(formatCommand)
        
        // Wait for system to mount
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        
        logger?.log("Disk formatted successfully as \(safeLabel) (ExFAT)", type: .success)
    }
    
    /// Installs the bootloader to the EFI partition by mounting it and copying files
    private func writePrebuiltEFIImage(to device: USBDevice) async throws {
        let safeBsdName = try validateShellArgument(device.bsdName)
        logger?.log("Installing GRUB bootloader to EFI partition...", type: .command)
        
        let efiMountPath = URL(fileURLWithPath: "/Volumes/EFI")
        
        // Wait for EFI partition to be ready
        var mounted = false
        for _ in 1...5 {
            if FileManager.default.fileExists(atPath: efiMountPath.path) {
                mounted = true
                break
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        
        if !mounted {
            let efiPartition = "\(safeBsdName)s2"
            logger?.log("Mounting EFI partition \(efiPartition)...", type: .info)
            _ = try? await runCommand("/usr/sbin/diskutil", arguments: ["mount", efiPartition])
            try? await Task.sleep(nanoseconds: 2_000_000_000) // Longer delay for mounting
        }
        
        guard FileManager.default.fileExists(atPath: efiMountPath.path) else {
            throw DiskError.privilegedCommandFailed(message: "Could not mount EFI partition at /Volumes/EFI")
        }
        
        // Create EFI/BOOT directory
        let bootDir = efiMountPath.appendingPathComponent("EFI").appendingPathComponent("BOOT")
        try FileManager.default.createDirectory(at: bootDir, withIntermediateDirectories: true)
        
        // Get bundled BOOTX64.EFI
        guard let bootloaderURL = Bundle.main.url(forResource: "BOOTX64", withExtension: "EFI") else {
            throw DiskError.privilegedCommandFailed(message: "Could not find bundled BOOTX64.EFI in application resources")
        }
        
        // Copy bootloader
        let destURL = bootDir.appendingPathComponent("BOOTX64.EFI")
        if FileManager.default.fileExists(atPath: destURL.path) {
            try FileManager.default.removeItem(at: destURL)
        }
        try FileManager.default.copyItem(at: bootloaderURL, to: destURL)
        
        logger?.log("GRUB bootloader installed successfully", type: .success)
    }
    
    // MARK: - Shell Safety
    
    /// Validates a shell argument to prevent command injection
    /// Ensures only safe characters (alphanumeric, dots, underscores, dashes) are present
    private func validateShellArgument(_ arg: String) throws -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".-_"))
        if arg.rangeOfCharacter(from: allowed.inverted) == nil {
            return arg
        }
        throw DiskError.formattingFailed(reason: "Invalid characters in disk identifier: \(arg)")
    }
    
    /// Sanitizes a volume label to be safe for shell and FAT32
    private func sanitizeLabel(_ label: String) throws -> String {
        // FAT32 labels are restricted to 11 characters, uppercase, and specific characters
        // But diskutil can handle more flexible names for partitionDisk if quoted, 
        // though the final label might be truncated by the filesystem.
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -_"))
        let sanitized = label.filter { 
            String($0).rangeOfCharacter(from: allowed) != nil 
        }
        
        guard !sanitized.isEmpty else { return "BOOTCRAFT" }
        
        // Limit to 11 chars for FAT32 compatibility if possible
        return String(sanitized.prefix(11)).uppercased()
    }
    
    // MARK: - Command Execution
    
    /// Runs a shell command and returns the output
    func runCommand(_ command: String, arguments: [String]) async throws -> String {
        let process = Process()
        let pipe = Pipe()
        
        let binaryPath: String
        if command.hasPrefix("/") {
            binaryPath = command
        } else if let resolvedPath = setupService?.path(for: command) {
            binaryPath = resolvedPath
        } else {
            // Fallback for core macOS tools if search fails
            binaryPath = "/usr/sbin/\(command)"
        }
        
        process.executableURL = URL(fileURLWithPath: binaryPath)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        
        try process.run()
        process.waitUntilExit()
        
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8) ?? ""
        
        if process.terminationStatus != 0 {
            throw DiskError.commandFailed(command: "\(command) \(arguments.joined(separator: " "))", output: output)
        }
        
        return output
    }
    
    /// Runs a shell command with administrator privileges using AppleScript
    /// This should ONLY be called with already sanitized fragments
    func runPrivilegedCommand(_ shellCommand: String) async throws -> String {
        // Escape any remaining quotes for AppleScript embedding
        let escapedCommand = shellCommand.replacingOccurrences(of: "\"", with: "\\\"")
        logger?.log("Running: \(shellCommand.prefix(80))...", type: .command)
        
        let script = "do shell script \"\(escapedCommand)\" with administrator privileges"
        
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                var error: NSDictionary?
                let appleScript = NSAppleScript(source: script)
                let result = appleScript?.executeAndReturnError(&error)
                
                if let error = error {
                    let errorMessage = error["NSAppleScriptErrorMessage"] as? String ?? "Unknown error"
                    continuation.resume(throwing: DiskError.privilegedCommandFailed(message: errorMessage))
                    return
                }
                
                continuation.resume(returning: result?.stringValue ?? "")
            }
        }
    }
}

// MARK: - Errors

enum DiskError: LocalizedError {
    case commandFailed(command: String, output: String)
    case privilegedCommandFailed(message: String)
    case deviceNotFound
    case formattingFailed(reason: String)
    
    var errorDescription: String? {
        switch self {
        case .commandFailed(let command, let output):
            return "Command failed: \(command)\n\(output)"
        case .privilegedCommandFailed(let message):
            return "Privileged operation failed: \(message)"
        case .deviceNotFound:
            return "USB device not found"
        case .formattingFailed(let reason):
            return "Formatting failed: \(reason)"
        }
    }
}
