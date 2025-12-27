import Foundation
import Combine

/// Service for detecting and managing USB storage devices
class DiskService {
    private var monitoringTask: Task<Void, Never>?
    private var lastKnownDevices: [USBDevice] = []
    weak var appState: AppState?

    deinit {
        stopMonitoring()
    }
    
    // MARK: - Device Discovery
    
    /// Gets all currently connected external USB storage devices
    func getConnectedUSBDevices() async throws -> [USBDevice] {
        let output = try await runCommand("/usr/sbin/diskutil", arguments: ["list", "-plist", "external"])
        
        guard let data = output.data(using: .utf8),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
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
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            return [:]
        }
        
        return plist
    }
    
    // MARK: - Device Monitoring
    
    /// Starts monitoring for USB device changes
    func startMonitoring(callback: @escaping ([USBDevice]) -> Void) async {
        stopMonitoring()
        
        // Initial fetch
        if let devices = try? await getConnectedUSBDevices() {
            lastKnownDevices = devices
            callback(devices)
        }
        
        // Poll for changes every 2 seconds
        monitoringTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                
                if Task.isCancelled { break }
                
                if let devices = try? await getConnectedUSBDevices() {
                    if devices != lastKnownDevices {
                        lastKnownDevices = devices
                        callback(devices)
                    }
                }
            }
        }
    }
    
    /// Stops monitoring for device changes
    func stopMonitoring() {
        monitoringTask?.cancel()
        monitoringTask = nil
    }
    
    // MARK: - Disk Operations
    
    /// Unmounts all volumes on a device
    func unmountDevice(_ device: USBDevice) async throws {
        await appState?.log("Unmounting all volumes on \(device.bsdName)...", type: .command)
        _ = try await runPrivilegedCommand("""
            /usr/sbin/diskutil unmountDisk \(device.bsdName)
        """)
        await appState?.log("Successfully unmounted \(device.bsdName)", type: .success)
    }
    
    /// Ejects a device safely
    func ejectDevice(_ device: USBDevice) async throws {
        _ = try await runCommand("/usr/sbin/diskutil", arguments: ["eject", device.bsdName])
    }
    /// Formats a USB device with the BootCraft partition scheme
    /// Creates: FAT32 EFI partition + ExFAT data partition, then installs GRUB bootloader
    func formatDevice(_ device: USBDevice, label: String = "BOOTCRAFT") async throws {
        await appState?.log("Starting format operation on \(device.displayName)...", type: .info)
        await appState?.log("Warning: All data on \(device.bsdName) will be erased", type: .warning)

        // Combine all disk operations into a single privileged command to avoid multiple password prompts
        await appState?.log("Preparing and formatting disk (this requires one password prompt)...", type: .command)
        
        // Use Ventoy-style partition layout:
        // Partition 1: ExFAT (data - ISOs) - main partition
        // Partition 2: FAT32 (EFI bootloader) - small partition at end
        let partitionCommand = """
            killall Finder 2>/dev/null; \
            sleep 1; \
            /usr/sbin/diskutil unmountDisk force \(device.bsdName); \
            /usr/sbin/diskutil partitionDisk \(device.bsdName) MBR ExFAT \(label) R FAT32 EFI 200M
            """
        _ = try await runPrivilegedCommand(partitionCommand)

        // Wait for partitions to be ready
        try? await Task.sleep(nanoseconds: 2_000_000_000)
        
        // Note: Ideally we'd set partition 2 type to 0xEF like Ventoy, but macOS SIP blocks raw disk writes
        // The FAT32 partition with /EFI/BOOT/BOOTX64.EFI should still be detected by UEFI firmware

        await appState?.log("Partition scheme created (Ventoy-style)", type: .success)
        await appState?.log("  - Partition 1: \(label) (ExFAT) - ISOs", type: .info)
        await appState?.log("  - Partition 2: EFI (FAT32) - bootloader", type: .info)
        
        // Install bootloader (no privileged command needed - just file copy)
        try await writePrebuiltEFIImage(to: device)
    }
    
    /// Installs the bootloader to the EFI partition by mounting it and copying files
    private func writePrebuiltEFIImage(to device: USBDevice) async throws {
        await appState?.log("Installing GRUB bootloader to EFI partition...", type: .command)
        
        // The EFI partition should already be mounted at /Volumes/EFI after formatting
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
            // Try to mount it manually (diskutil mount doesn't require admin for user-owned partitions)
            // EFI is partition 2 in Ventoy-style layout (s1=data, s2=EFI)
            let efiPartition = "\(device.bsdName)s2"
            await appState?.log("Mounting EFI partition \(efiPartition)...", type: .info)
            _ = try? await runCommand("/usr/sbin/diskutil", arguments: ["mount", efiPartition])
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
        
        guard FileManager.default.fileExists(atPath: efiMountPath.path) else {
            throw DiskError.privilegedCommandFailed(message: "Could not mount EFI partition")
        }
        
        // Create EFI/BOOT directory
        let bootDir = efiMountPath.appendingPathComponent("EFI").appendingPathComponent("BOOT")
        try FileManager.default.createDirectory(at: bootDir, withIntermediateDirectories: true)
        
        // Get bundled BOOTX64.EFI
        guard let bootloaderURL = Bundle.main.url(forResource: "BOOTX64", withExtension: "EFI") else {
            throw DiskError.privilegedCommandFailed(message: "Could not find bundled BOOTX64.EFI")
        }
        
        // Copy bootloader
        let destURL = bootDir.appendingPathComponent("BOOTX64.EFI")
        if FileManager.default.fileExists(atPath: destURL.path) {
            try FileManager.default.removeItem(at: destURL)
        }
        try FileManager.default.copyItem(at: bootloaderURL, to: destURL)
        
        await appState?.log("GRUB bootloader installed successfully", type: .success)
    }
    
    // MARK: - Command Execution
    
    /// Runs a shell command and returns the output
    func runCommand(_ command: String, arguments: [String]) async throws -> String {
        let process = Process()
        let pipe = Pipe()
        
        // Use command as-is if it's a full path, otherwise look in /usr/bin
        if command.hasPrefix("/") {
            process.executableURL = URL(fileURLWithPath: command)
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/\(command)")
        }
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
    /// Pass the full command string (can include multiple commands with && or ;)
    func runPrivilegedCommand(_ shellCommand: String) async throws -> String {
        // Escape quotes for AppleScript
        let escapedCommand = shellCommand.replacingOccurrences(of: "\"", with: "\\\"")
        await appState?.log("Running: \(shellCommand.prefix(80))...", type: .command)
        print("[DiskService] Running privileged: \(shellCommand)")
        
        let script = """
            do shell script "\(escapedCommand)" with administrator privileges
            """
        
        // Run on a background thread to avoid blocking the main thread
        // Use .default QoS to match NSAppleScript's internal thread priority and avoid priority inversion
        // Use .utility QoS to avoid priority inversion with NSAppleScript's internal threads
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                var error: NSDictionary?
                let appleScript = NSAppleScript(source: script)
                let result = appleScript?.executeAndReturnError(&error)
                
                if let error = error {
                    let errorMessage = error["NSAppleScriptErrorMessage"] as? String ?? "Unknown error"
                    let errorNumber = error["NSAppleScriptErrorNumber"] as? Int ?? -1
                    print("[DiskService] Privileged command failed: \(errorMessage) (code: \(errorNumber))")
                    continuation.resume(throwing: DiskError.privilegedCommandFailed(message: errorMessage))
                    return
                }
                
                let output = result?.stringValue ?? ""
                print("[DiskService] Privileged command succeeded: \(output.prefix(100))...")
                continuation.resume(returning: output)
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
