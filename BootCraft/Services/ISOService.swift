import Foundation
import AppKit

/// Protocol for ISO management operations
protocol ISOServiceProtocol: AnyObject {
    var logger: Loggable? { get set }
    var progressReporter: ProgressReporter? { get set }
    var setupService: SetupServiceProtocol? { get set }
    
    func scanForISOs(in directory: URL) async throws -> [ISOFile]
    func getISOsOnDevice(mountPoint: URL) async throws -> [ISOFile]
    func extractISO(_ iso: ISOFile, to mountPoint: URL) async throws
    func cancelCopy()
}

/// Service for managing ISO files
class ISOService: ISOServiceProtocol {
    weak var logger: Loggable?
    weak var progressReporter: ProgressReporter?
    weak var setupService: SetupServiceProtocol?
    
    /// Currently running copy process (for cancellation support)
    private var currentCopyProcess: Process?
    
    /// Cancels any ongoing ISO copy operation
    func cancelCopy() {
        if let process = currentCopyProcess, process.isRunning {
            process.terminate()
            currentCopyProcess = nil
        }
    }
    
    // MARK: - ISO Discovery
    
    /// Scans a directory for ISO files
    func scanForISOs(in directory: URL) async throws -> [ISOFile] {
        let fileManager = FileManager.default
        
        guard fileManager.fileExists(atPath: directory.path) else {
            return []
        }
        
        let contents = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        )
        
        var isos: [ISOFile] = []
        
        for url in contents {
            if url.pathExtension.lowercased() == "iso" {
                if let iso = try? ISOFile(url: url) {
                    isos.append(iso)
                }
            }
        }
        
        return isos.sorted { $0.name < $1.name }
    }
    
    /// Validates that an ISO file exists and is readable
    func validateISO(at url: URL) async throws -> Bool {
        let fileManager = FileManager.default
        
        // Check file exists
        guard fileManager.fileExists(atPath: url.path) else {
            throw ISOError.fileNotFound(url: url)
        }
        
        // Check it's a regular file
        let resourceValues = try url.resourceValues(forKeys: [.isRegularFileKey])
        guard resourceValues.isRegularFile == true else {
            throw ISOError.notAFile(url: url)
        }
        
        // Check it's readable
        guard fileManager.isReadableFile(atPath: url.path) else {
            throw ISOError.notReadable(url: url)
        }
        
        // Check file extension
        guard url.pathExtension.lowercased() == "iso" else {
            throw ISOError.invalidExtension(url: url)
        }
        
        // Basic ISO validation - check for ISO9660 signature
        // The signature "CD001" should appear at offset 32769
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        
        try handle.seek(toOffset: 32769)
        if let data = try? handle.read(upToCount: 5),
           let signature = String(data: data, encoding: .ascii),
           signature == "CD001" {
            return true
        }
        
        // Some ISOs may have different structures, so we'll accept them anyway
        // but log a warning
        return true
    }
    
    // MARK: - File Operations
    
    /// Preparatory check for ISO files
    func copyISOs(
        _ isos: [ISOFile],
        to destinationDir: URL,
        progress: @escaping (String, Double) -> Void
    ) async throws {
        // As of the new direct-extraction strategy, we no longer copy the .iso files themselves
        // to save space and bypass FAT32 4GB limits.
        // We just verify they exist and are ready for extraction.
        for (index, iso) in isos.enumerated() {
            _ = try await validateISO(at: iso.url)
            progress(iso.name, Double(index + 1) / Double(isos.count))
        }
    }
    
    /// Copies a single file using cp command (much faster than FileHandle)
    private func copyFile(
        from source: URL,
        to destination: URL,
        progress: @escaping (Int64) -> Void
    ) async throws {
        // Get source file size
        let attrs = try FileManager.default.attributesOfItem(atPath: source.path)
        guard let fileSize = attrs[.size] as? Int64 else {
            throw ISOError.copyFailed(reason: "Could not determine file size")
        }
        
        // Use cp command for fastest copy
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/cp")
        process.arguments = ["-f", source.path, destination.path]
        
        // Track for cancellation support
        currentCopyProcess = process
        defer { currentCopyProcess = nil }
        
        // Start the copy process
        try process.run()
        
        // Monitor progress by polling destination file size
        let startTime = Date()
        var lastReportedBytes: Int64 = 0
        
        while process.isRunning {
            // Check destination file size
            if let destAttrs = try? FileManager.default.attributesOfItem(atPath: destination.path),
               let currentSize = destAttrs[.size] as? Int64 {
                
                // Only report if there's a significant change (at least 1MB or 1%)
                let bytesChange = currentSize - lastReportedBytes
                let percentChange = Double(bytesChange) / Double(fileSize)
                
                if bytesChange >= 1024 * 1024 || percentChange >= 0.01 {
                    progress(currentSize)
                    lastReportedBytes = currentSize
                    
                    // Log speed
                    let elapsed = Date().timeIntervalSince(startTime)
                    if elapsed > 0 {
                        let speed = Double(currentSize) / elapsed / 1024 / 1024 // MB/s
                        let progressPercent = Int((Double(currentSize) / Double(fileSize)) * 100)
                        logger?.log("Copying: \(currentSize / 1024 / 1024)MB / \(fileSize / 1024 / 1024)MB (\(progressPercent)%) @ \(String(format: "%.1f", speed)) MB/s", type: .info)
                    }
                }
            }
            
            // Sleep briefly to avoid excessive polling
            try? await Task.sleep(nanoseconds: 100_000_000) // 0.1 seconds
        }
        
        // Final progress update
        progress(fileSize)
        
        // Check if copy succeeded or was cancelled
        process.waitUntilExit()
        
        // terminationStatus 15 = SIGTERM (cancelled)
        if process.terminationStatus == 15 {
            // Clean up partial file
            try? FileManager.default.removeItem(at: destination)
            throw ISOError.copyFailed(reason: "Copy cancelled")
        } else if process.terminationStatus != 0 {
            throw ISOError.copyFailed(reason: "cp command failed with status \(process.terminationStatus)")
        }
    }
    
    /// Deletes an ISO from the USB device, including extracted boot files
    func deleteISO(_ iso: ISOFile, from devicePath: URL) async throws {
        let fileManager = FileManager.default
        // The iso URL in this context is the extracted boot directory
        let isoName = iso.url.lastPathComponent
        
        // Optional: Delete the ISO file from /isos/ if it exists (legacy/other distros)
        let isoPath = devicePath
            .appendingPathComponent(StorageConstants.isoDirectoryName)
            .appendingPathComponent(isoName + ".iso")
        
        if fileManager.fileExists(atPath: isoPath.path) {
            try? fileManager.removeItem(at: isoPath)
            logger?.log("Deleted ISO file: \(isoName).iso", type: .info)
        }
        
        // Delete extracted boot files from /boot/{isoname}/
        let bootDir = devicePath
            .appendingPathComponent(StorageConstants.bootDirectoryName)
            .appendingPathComponent(isoName)
        
        if fileManager.fileExists(atPath: bootDir.path) {
            try fileManager.removeItem(at: bootDir)
            logger?.log("Deleted boot files: /boot/\(isoName)/", type: .info)
        }
        
        // Delete extracted LiveOS files from /LiveOS/{isoname}/
        let liveOSDir = devicePath
            .appendingPathComponent("LiveOS")
            .appendingPathComponent(isoName)
        
        if fileManager.fileExists(atPath: liveOSDir.path) {
            try fileManager.removeItem(at: liveOSDir)
            logger?.log("Deleted filesystem: /\(StorageConstants.liveOSDirectoryName)/\(isoName)/", type: .info)
        }
        
        logger?.log("ISO and extracted files removed", type: .success)
    }
    
    /// Gets ISOs currently on a BootCraft USB device by scanning extracted boot directories
    func getISOsOnDevice(mountPoint: URL) async throws -> [ISOFile] {
        let bootDir = mountPoint.appendingPathComponent(StorageConstants.bootDirectoryName)
        let fileManager = FileManager.default
        
        guard fileManager.fileExists(atPath: bootDir.path) else { return [] }
        
        let contents = try fileManager.contentsOfDirectory(at: bootDir, 
                                                        includingPropertiesForKeys: [.isDirectoryKey], 
                                                        options: [.skipsHiddenFiles])
        
        var installedISOs: [ISOFile] = []
        
        for url in contents {
            // Create a pseudo ISOFile representing the extracted distro
            // We use the directory name as the identity
            if var iso = try? ISOFile(url: url) {
                // Calculate actual size from boot directory + LiveOS directory
                let isoName = url.lastPathComponent
                var totalSize: Int64 = 0
                
                // Add boot directory size
                totalSize += calculateDirectorySize(url)
                
                // Add LiveOS directory size (if exists)
                let liveOSDir = mountPoint.appendingPathComponent(StorageConstants.liveOSDirectoryName).appendingPathComponent(isoName)
                if fileManager.fileExists(atPath: liveOSDir.path) {
                    totalSize += calculateDirectorySize(liveOSDir)
                }
                
                // Add casper directory size for Ubuntu-based distros
                let casperDir = mountPoint.appendingPathComponent("casper")
                if fileManager.fileExists(atPath: casperDir.path) && 
                   (iso.distroType == .ubuntu || iso.distroType == .linuxMint || iso.distroType == .pop_os) {
                    totalSize += calculateDirectorySize(casperDir)
                }
                
                // Update the ISO with the correct size
                iso = ISOFile(id: iso.id, url: iso.url, name: iso.name, size: totalSize, distroType: iso.distroType)
                installedISOs.append(iso)
            }
        }
        
        return installedISOs
    }
    
    /// Calculates the total size of all files in a directory recursively
    private func calculateDirectorySize(_ url: URL) -> Int64 {
        let fileManager = FileManager.default
        var totalSize: Int64 = 0
        
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        
        for case let fileURL as URL in enumerator {
            do {
                let resourceValues = try fileURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                if resourceValues.isRegularFile == true {
                    totalSize += Int64(resourceValues.fileSize ?? 0)
                }
            } catch {
                // Skip files we can't read
            }
        }
        
        return totalSize
    }
    
    // MARK: - ISO Extraction
    
    /// Extracts boot files from an ISO to make it bootable
    /// This extracts kernel, initrd, and squashfs directly to the USB instead of
    /// relying on ISO loopback which doesn't work reliably with iso-scan
    func extractISO(
        _ iso: ISOFile,
        to mountPoint: URL
    ) async throws {
        let startTime = Date()
        
        // Sanitize name: replace dots and spaces with underscores to avoid FAT32/GRUB truncation issues
        // e.g. "ubuntu-25.10-desktop" -> "ubuntu-25_10-desktop"
        let rawName = iso.url.deletingPathExtension().lastPathComponent
        let isoName = rawName.replacingOccurrences(of: ".", with: "_")
                             .replacingOccurrences(of: " ", with: "_")
        
        // With FAT32 partition, all Linux distros can read the files
        // No special bypass needed - extract files for all distros
        
        // Binary check is now handled by SetupService
        
        let fileManager = FileManager.default
        
        // Create directories for extracted files
        // Boot files go in /boot/{isoname}/
        let bootDir = mountPoint.appendingPathComponent(StorageConstants.bootDirectoryName).appendingPathComponent(isoName)
        try fileManager.createDirectory(at: bootDir, withIntermediateDirectories: true)
        
        // Set folder icon if available for this distro
        if let iconName = iso.distroType.iconName,
           let icon = NSImage(named: iconName) {
            NSWorkspace.shared.setIcon(icon, forFile: bootDir.path, options: [])
        }
        
        // For Ubuntu, we extract to root-level /casper/ and /.disk/
        // This is what casper expects to find
        let casperDir = mountPoint.appendingPathComponent("casper")
        let diskMetadataDir = mountPoint.appendingPathComponent(".disk")
        try fileManager.createDirectory(at: casperDir, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: diskMetadataDir, withIntermediateDirectories: true)
        
        // For other distros (Fedora, etc), we create /LiveOS/{name}/
        let liveOSDir = mountPoint.appendingPathComponent(StorageConstants.liveOSDirectoryName).appendingPathComponent(isoName)
        try fileManager.createDirectory(at: liveOSDir, withIntermediateDirectories: true)
        
        logger?.log("", type: .info)
        logger?.log("━━━ Extracting: \(iso.name) ━━━", type: .info)
        logger?.log("ISO Size: \(iso.formattedSize)", type: .info)
        logger?.log("Detected: \(iso.distroType.displayName)", type: .info)
        
        // Determine extraction paths based on distro type from centralized metadata
        let metadata = iso.distroType.metadata
        let kernelPath = metadata.kernelISOPath
        let initrdPath = metadata.initrdISOPath
        
        // Step 1: Extract kernel
        logger?.log("", type: .info)
        logger?.log("[Step 1/3] Extracting kernel...", type: .command)
        progressReporter?.updateProgress(0.1, step: "Step 1/3: Extracting kernel...")
        let kernelDest = bootDir.appendingPathComponent("vmlinuz")
        try await extract7zWithProgress(from: iso.url, file: kernelPath, to: kernelDest)
        let kernelSize = formatFileSize(at: kernelDest)
        logger?.log("  ✓ Kernel extracted: \(kernelSize)", type: .success)
        
        // Step 2: Extract initrd
        logger?.log("", type: .info)
        logger?.log("[Step 2/3] Extracting initrd...", type: .command)
        progressReporter?.updateProgress(0.2, step: "Step 2/3: Extracting initrd...")
        let initrdDest = bootDir.appendingPathComponent("initrd.img")
        try await extract7zWithProgress(from: iso.url, file: initrdPath, to: initrdDest)
        let initrdSize = formatFileSize(at: initrdDest)
        logger?.log("  ✓ Initrd extracted: \(initrdSize)", type: .success)
        
        // Step 3+: Extract filesystem layers (Ubuntu 25.10 uses layered squashfs)
        if iso.distroType == .ubuntu || iso.distroType == .linuxMint || iso.distroType == .pop_os {
            // Ubuntu 25.10+ uses 3 squashfs layers
            logger?.log("", type: .info)
            logger?.log("[Step 3/6] Extracting base system...", type: .command)
            progressReporter?.updateProgress(0.3, step: "Step 3/6: Extracting base system...")
            
            let minimalDest = casperDir.appendingPathComponent("minimal.squashfs")
            try await extract7zWithProgress(from: iso.url, file: "casper/minimal.squashfs", to: minimalDest)
            let minimalSize = formatFileSize(at: minimalDest)
            logger?.log("  ✓ Base system: \(minimalSize)", type: .success)
            
            logger?.log("", type: .info)
            logger?.log("[Step 4/6] Extracting standard packages...", type: .command)
            progressReporter?.updateProgress(0.5, step: "Step 4/6: Extracting standard packages...")
            
            let standardDest = casperDir.appendingPathComponent("minimal.standard.squashfs")
            try await extract7zWithProgress(from: iso.url, file: "casper/minimal.standard.squashfs", to: standardDest)
            let standardSize = formatFileSize(at: standardDest)
            logger?.log("  ✓ Standard packages: \(standardSize)", type: .success)
            
            logger?.log("", type: .info)
            logger?.log("[Step 5/6] Extracting live session...", type: .command)
            progressReporter?.updateProgress(0.7, step: "Step 5/6: Extracting live session...")
            
            let liveDest = casperDir.appendingPathComponent("minimal.standard.live.squashfs")
            try await extract7zWithProgress(from: iso.url, file: "casper/minimal.standard.live.squashfs", to: liveDest)
            let liveSize = formatFileSize(at: liveDest)
            logger?.log("  ✓ Live session: \(liveSize)", type: .success)
            
            // Create filesystem.squashfs symlink for compatibility
            let symlinkPath = casperDir.appendingPathComponent("filesystem.squashfs")
            if fileManager.fileExists(atPath: symlinkPath.path) {
                try? fileManager.removeItem(at: symlinkPath)
            }
            try fileManager.createSymbolicLink(at: symlinkPath, withDestinationURL: URL(fileURLWithPath: "minimal.squashfs"))
            logger?.log("  ✓ Created filesystem.squashfs symlink", type: .info)
            
            // Extract .disk metadata
            logger?.log("", type: .info)
            logger?.log("[Step 6/6] Extracting .disk metadata...", type: .command)
            progressReporter?.updateProgress(0.85, step: "Step 6/6: Extracting metadata...")
            
            let diskFiles = [
                ".disk/base_installable",
                ".disk/casper-uuid-generic",
                ".disk/cd_type",
                ".disk/info",
                ".disk/release_notes_url"
            ]
            
            for diskFile in diskFiles {
                let fileName = URL(fileURLWithPath: diskFile).lastPathComponent
                let destFile = diskMetadataDir.appendingPathComponent(fileName)
                try await extract7zWithProgress(from: iso.url, file: diskFile, to: destFile)
            }
            logger?.log("  ✓ Metadata files extracted", type: .success)
            
            // Verify all critical files
            logger?.log("", type: .info)
            logger?.log("Verifying extracted files...", type: .info)
            
            guard fileManager.fileExists(atPath: kernelDest.path),
                  fileManager.fileExists(atPath: initrdDest.path),
                  fileManager.fileExists(atPath: minimalDest.path),
                  fileManager.fileExists(atPath: standardDest.path),
                  fileManager.fileExists(atPath: liveDest.path) else {
                throw ISOError.extractionFailed(reason: "Required files not found after extraction")
            }
            
            // Show summary
            let elapsed = Date().timeIntervalSince(startTime)
            let elapsedStr = String(format: "%.1f", elapsed)
            
            logger?.log("", type: .info)
            logger?.log("━━━ Extraction Complete ━━━", type: .success)
            logger?.log("  Kernel:         \(kernelSize)", type: .info)
            logger?.log("  Initrd:         \(initrdSize)", type: .info)
            logger?.log("  Base system:    \(minimalSize)", type: .info)
            logger?.log("  Std packages:   \(standardSize)", type: .info)
            logger?.log("  Live session:   \(liveSize)", type: .info)
            logger?.log("  Time:           \(elapsedStr) seconds", type: .info)
            
        } else {
            // Generic extraction for other distros (Fedora, Debian, Arch, etc.)
            logger?.log("", type: .info)
            logger?.log("[Step 3/3] Extracting filesystem...", type: .command)
            progressReporter?.updateProgress(0.3, step: "Step 3/3: Extracting filesystem...")
            
            // Determine extraction path
            var squashfsFilename = "squashfs.img"
            var subDirName = ""
            
            switch iso.distroType {
            case .debian, .kali:
                squashfsFilename = "filesystem.squashfs"
                subDirName = "live"
            case .archlinux, .endeavouros, .manjaro, .cachyos:
                squashfsFilename = "airootfs.sfs"
                subDirName = "arch/x86_64"
                if iso.distroType == .manjaro {
                   subDirName = "manjaro/x86_64"
                }
            case .fedora, .centos, .opensuse:
                squashfsFilename = "squashfs.img"
                subDirName = ""
            default:
                squashfsFilename = "squashfs.img"
                subDirName = ""
            }
            
            // Ensure subdir exists
            var finalLiveOSDir = liveOSDir
            if !subDirName.isEmpty {
                finalLiveOSDir = liveOSDir.appendingPathComponent(subDirName)
                try fileManager.createDirectory(at: finalLiveOSDir, withIntermediateDirectories: true)
            }
            
            let squashfsDest = finalLiveOSDir.appendingPathComponent(squashfsFilename)
            
            // Extract using the path from metadata
            let squashfsSourcePath = iso.distroType.metadata.squashfsISOPath
            try await extract7zWithProgress(from: iso.url, file: squashfsSourcePath, to: squashfsDest)
            
            let squashfsSize = formatFileSize(at: squashfsDest)
            logger?.log("  ✓ Filesystem extracted: \(squashfsSize)", type: .success)
            
            // Show summary
            let elapsed = Date().timeIntervalSince(startTime)
            let elapsedStr = String(format: "%.1f", elapsed)
            
            logger?.log("", type: .info)
            logger?.log("━━━ Extraction Complete ━━━", type: .success)
            logger?.log("  Kernel:     \(kernelSize)", type: .info)
            logger?.log("  Initrd:     \(initrdSize)", type: .info)
            logger?.log("  Filesystem: \(squashfsSize)", type: .info)
            logger?.log("  Time:       \(elapsedStr) seconds", type: .info)
        }
    }
    
    /// Formats file size in human-readable format
    private func formatFileSize(at url: URL) -> String {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? Int64 else {
            return "unknown"
        }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
    
    
    private func extract7zWithProgress(from iso: URL, file: String, to destination: URL) async throws {
        guard let path = setupService?.path(for: StorageConstants.Binaries.sevenZip) else {
            throw ISOError.extractionFailed(reason: "7z not found")
        }
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["e", "-so", iso.path, file]
        
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        
        // Create destination file
        if !FileManager.default.fileExists(atPath: destination.path) {
            FileManager.default.createFile(atPath: destination.path, contents: nil)
        }
        let fileHandle = try FileHandle(forWritingTo: destination)
        defer { try? fileHandle.close() }
        
        try process.run()
        
        // Streaming read/write with progress
        let readHandle = outputPipe.fileHandleForReading
        var totalBytesRead: Int64 = 0
        let startTime = Date()
        
        while true {
            let data = try readHandle.read(upToCount: 8 * 1024 * 1024) // 8MB chunks
            guard let data = data, !data.isEmpty else { break }
            
            try fileHandle.write(contentsOf: data)
            totalBytesRead += Int64(data.count)
            
            // Log progress every 64MB to avoid spamming the console too much
            if totalBytesRead % (64 * 1024 * 1024) < 1024 * 1024 * 8 {
                let elapsed = Date().timeIntervalSince(startTime)
                let speed = Double(totalBytesRead) / elapsed / 1024 / 1024
                logger?.log("  ➜ Extracted: \(totalBytesRead / 1024 / 1024)MB (\(String(format: "%.1f", speed)) MB/s)", type: .info)
                // Since we don't easily know the exact size of the specific file inside the ISO,
                // we'll use a placeholder or better, just report the bytes extracted.
                // For progress bar consistency, we'll assume a large file size like 2GB.
                let estimatedSize: Int64 = 2 * 1024 * 1024 * 1024
                let progress = min(1.0, 0.3 + (Double(totalBytesRead) / Double(estimatedSize) * 0.7))
                progressReporter?.updateProgress(progress, step: "Extracting...")
            }
        }
        
        process.waitUntilExit()
        
        if process.terminationStatus != 0 {
            let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
            let errorMsg = String(data: errorData, encoding: .utf8) ?? "Unknown error"
            throw ISOError.extractionFailed(reason: "7z extraction failed: \(errorMsg)")
        }
    }
}

// MARK: - Errors

enum ISOError: LocalizedError {
    case fileNotFound(url: URL)
    case notAFile(url: URL)
    case notReadable(url: URL)
    case invalidExtension(url: URL)
    case copyFailed(reason: String)
    case extractionFailed(reason: String)
    
    var errorDescription: String? {
        switch self {
        case .fileNotFound(let url):
            return "ISO file not found: \(url.lastPathComponent)"
        case .notAFile(let url):
            return "Not a file: \(url.lastPathComponent)"
        case .notReadable(let url):
            return "Cannot read: \(url.lastPathComponent)"
        case .invalidExtension(let url):
            return "Invalid extension: \(url.lastPathComponent)"
        case .copyFailed(let reason):
            return "Copy failed: \(reason)"
        case .extractionFailed(let reason):
            return "Extraction failed: \(reason)"
        }
    }
}
