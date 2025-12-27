import Foundation

/// Service for verifying boot configuration integrity
class BootVerificationService {
    weak var appState: AppState?

    /// Performs comprehensive verification of the boot configuration
    func verifyBootConfiguration(for mountPoint: URL) async throws -> BootVerificationResult {
        await appState?.log("Verifying boot configuration...", type: .info)

        var checks: [BootVerificationCheck] = []

        // Find EFI partition
        let efiPartition = try await findAndMountEFIPartition(for: mountPoint)

        // Check 1: BOOTX64.EFI exists and has reasonable size
        checks.append(await verifyBootloader(efiPartition: efiPartition))

        // Check 2: grub.cfg exists on EFI partition
        checks.append(await verifyGrubConfig(efiPartition: efiPartition))

        // Check 3: ISOs are accessible on data partition
        checks.append(await verifyISOs(dataPartition: mountPoint))

        // Check 4: Data partition info
        checks.append(await verifyDataPartition(dataPartition: mountPoint))

        // Check 5: Boot menu entries match ISOs
        checks.append(await verifyBootMenuEntries(efiPartition: efiPartition, dataPartition: mountPoint))

        let allPassed = checks.allSatisfy { $0.passed }

        if allPassed {
            await appState?.log("Boot configuration verified successfully!", type: .success)
        } else {
            await appState?.log("Boot configuration has issues", type: .warning)
        }

        return BootVerificationResult(checks: checks, overallStatus: allPassed)
    }

    // MARK: - Individual Checks

    private func verifyBootloader(efiPartition: URL) async -> BootVerificationCheck {
        let bootloaderPath = efiPartition
            .appendingPathComponent("EFI")
            .appendingPathComponent("BOOT")
            .appendingPathComponent("BOOTX64.EFI")

        guard FileManager.default.fileExists(atPath: bootloaderPath.path) else {
            return BootVerificationCheck(
                name: "BOOTX64.EFI bootloader",
                passed: false,
                message: "Missing - bootloader not found",
                details: nil
            )
        }

        // Check file size (should be several MB)
        if let attributes = try? FileManager.default.attributesOfItem(atPath: bootloaderPath.path),
           let fileSize = attributes[.size] as? UInt64 {
            let sizeMB = Double(fileSize) / 1_048_576.0

            if fileSize < 100_000 { // Less than 100KB is suspicious
                return BootVerificationCheck(
                    name: "BOOTX64.EFI bootloader",
                    passed: false,
                    message: "File too small (\(String(format: "%.1f", sizeMB)) MB)",
                    details: nil
                )
            }

            return BootVerificationCheck(
                name: "BOOTX64.EFI bootloader",
                passed: true,
                message: "OK",
                details: String(format: "%.1f MB", sizeMB)
            )
        }

        return BootVerificationCheck(
            name: "BOOTX64.EFI bootloader",
            passed: true,
            message: "OK",
            details: nil
        )
    }

    private func verifyGrubConfig(efiPartition: URL) async -> BootVerificationCheck {
        let grubConfigPath = efiPartition
            .appendingPathComponent("boot")
            .appendingPathComponent("grub")
            .appendingPathComponent("grub.cfg")

        guard FileManager.default.fileExists(atPath: grubConfigPath.path) else {
            return BootVerificationCheck(
                name: "GRUB config on EFI partition",
                passed: false,
                message: "Missing - grub.cfg not found",
                details: "Expected at: /boot/grub/grub.cfg"
            )
        }

        // Verify it has content
        if let content = try? String(contentsOf: grubConfigPath, encoding: .utf8),
           !content.isEmpty {
            return BootVerificationCheck(
                name: "GRUB config on EFI partition",
                passed: true,
                message: "OK",
                details: nil
            )
        }

        return BootVerificationCheck(
            name: "GRUB config on EFI partition",
            passed: false,
            message: "Empty configuration file",
            details: nil
        )
    }

    private func verifyISOs(dataPartition: URL) async -> BootVerificationCheck {
        let isoDir = dataPartition.appendingPathComponent(BootCraftConfiguration.isoDirectoryName)

        guard FileManager.default.fileExists(atPath: isoDir.path) else {
            return BootVerificationCheck(
                name: "ISO directory",
                passed: false,
                message: "Missing - /isos/ folder not found",
                details: nil
            )
        }

        // Count ISOs
        let isoService = ISOService()
        if let isos = try? await isoService.getISOsOnDevice(mountPoint: dataPartition) {
            let count = isos.count

            if count == 0 {
                return BootVerificationCheck(
                    name: "Boot menu entries",
                    passed: true,
                    message: "No ISOs found",
                    details: "Add ISOs to /isos/ folder"
                )
            }

            let isoNames = isos.map { "  - \($0.name)" }.joined(separator: "\n")
            return BootVerificationCheck(
                name: "Boot menu entries",
                passed: true,
                message: "\(count) ISO\(count == 1 ? "" : "s") found",
                details: isoNames
            )
        }

        return BootVerificationCheck(
            name: "Boot menu entries",
            passed: false,
            message: "Error reading ISOs",
            details: nil
        )
    }

    private func verifyDataPartition(dataPartition: URL) async -> BootVerificationCheck {
        // Get partition info
        if let attributes = try? FileManager.default.attributesOfFileSystem(forPath: dataPartition.path),
           let freeSpace = attributes[.systemFreeSize] as? UInt64,
           let totalSpace = attributes[.systemSize] as? UInt64 {

            let freeGB = Double(freeSpace) / 1_073_741_824.0
            let totalGB = Double(totalSpace) / 1_073_741_824.0

            return BootVerificationCheck(
                name: "Data partition",
                passed: true,
                message: "BOOTCRAFT",
                details: String(format: "%.1f GB free of %.1f GB", freeGB, totalGB)
            )
        }

        return BootVerificationCheck(
            name: "Data partition",
            passed: true,
            message: "BOOTCRAFT",
            details: nil
        )
    }

    private func verifyBootMenuEntries(efiPartition: URL, dataPartition: URL) async -> BootVerificationCheck {
        let grubConfigPath = efiPartition
            .appendingPathComponent("boot")
            .appendingPathComponent("grub")
            .appendingPathComponent("grub.cfg")

        guard let configContent = try? String(contentsOf: grubConfigPath, encoding: .utf8) else {
            return BootVerificationCheck(
                name: "Boot menu configuration",
                passed: false,
                message: "Cannot read grub.cfg",
                details: nil
            )
        }

        // Count menuentry lines (excluding system entries)
        let menuEntries = configContent.components(separatedBy: "\n")
            .filter { $0.contains("menuentry") && !$0.contains("System") && !$0.contains("Reboot") && !$0.contains("Shutdown") && !$0.contains("BootCraft") && !$0.contains("No ISOs") }

        let isoService = ISOService()
        if let isos = try? await isoService.getISOsOnDevice(mountPoint: dataPartition) {
            let isoCount = isos.count
            let entryCount = menuEntries.count

            if isoCount == entryCount {
                return BootVerificationCheck(
                    name: "Boot menu synchronization",
                    passed: true,
                    message: "In sync",
                    details: "\(entryCount) menu \(entryCount == 1 ? "entry" : "entries") for \(isoCount) ISO\(isoCount == 1 ? "" : "s")"
                )
            } else {
                return BootVerificationCheck(
                    name: "Boot menu synchronization",
                    passed: false,
                    message: "Out of sync",
                    details: "\(entryCount) menu \(entryCount == 1 ? "entry" : "entries") but \(isoCount) ISO\(isoCount == 1 ? "" : "s") - click 'Refresh Boot Menu'"
                )
            }
        }

        return BootVerificationCheck(
            name: "Boot menu synchronization",
            passed: true,
            message: "Unknown",
            details: nil
        )
    }

    // MARK: - Helper Methods

    /// Finds and mounts the EFI system partition for the given device
    private func findAndMountEFIPartition(for dataPartitionMount: URL) async throws -> URL {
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
            throw NSError(domain: "BootVerificationService", code: 1,
                         userInfo: [NSLocalizedDescriptionKey: "Could not determine device identifier"])
        }

        // Extract the base disk (e.g., disk18s3 -> disk18)
        let baseDisk = deviceId.replacingOccurrences(of: #"s\d+$"#, with: "", options: .regularExpression)

        // EFI partition is s2
        let efiPartition = "\(baseDisk)s2"

        // Mount the EFI partition
        let mountTask = Process()
        mountTask.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        mountTask.arguments = ["mount", efiPartition]

        let mountOutput = Pipe()
        let mountError = Pipe()
        mountTask.standardOutput = mountOutput
        mountTask.standardError = mountError

        try mountTask.run()
        mountTask.waitUntilExit()

        // Give it a moment to mount
        try await Task.sleep(nanoseconds: 500_000_000)

        // Get the actual mount point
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
              let mountPoint = infoPlist["MountPoint"] as? String,
              !mountPoint.isEmpty else {
            throw NSError(domain: "BootVerificationService", code: 2,
                         userInfo: [NSLocalizedDescriptionKey: "EFI partition failed to mount"])
        }

        return URL(fileURLWithPath: mountPoint)
    }
}

// MARK: - Models

/// Result of boot configuration verification
struct BootVerificationResult {
    let checks: [BootVerificationCheck]
    let overallStatus: Bool

    var summary: String {
        let passedCount = checks.filter { $0.passed }.count
        let totalCount = checks.count

        if overallStatus {
            return "All checks passed (\(passedCount)/\(totalCount))"
        } else {
            return "\(passedCount)/\(totalCount) checks passed"
        }
    }
}

/// Individual verification check
struct BootVerificationCheck: Identifiable {
    let id = UUID()
    let name: String
    let passed: Bool
    let message: String
    let details: String?

    var statusIcon: String {
        passed ? "checkmark.circle.fill" : "xmark.circle.fill"
    }

    var statusColor: String {
        passed ? "green" : "red"
    }
}
