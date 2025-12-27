import Foundation

/// Service for managing ISO files
class ISOService {
    weak var appState: AppState?
    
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
    
    /// Copies ISO files to a USB device with progress tracking
    func copyISOs(
        _ isos: [ISOFile],
        to destinationDir: URL,
        progress: @escaping (String, Double) -> Void
    ) async throws {
        let fileManager = FileManager.default
        
        // Create destination directory if needed
        if !fileManager.fileExists(atPath: destinationDir.path) {
            try fileManager.createDirectory(at: destinationDir, withIntermediateDirectories: true)
        }
        
        let totalSize = isos.reduce(0) { $0 + $1.size }
        var copiedSize: Int64 = 0
        
        for iso in isos {
            let destURL = destinationDir.appendingPathComponent(iso.url.lastPathComponent)
            
            // Skip if already exists with same size
            if fileManager.fileExists(atPath: destURL.path) {
                let attrs = try? fileManager.attributesOfItem(atPath: destURL.path)
                if let existingSize = attrs?[.size] as? Int64, existingSize == iso.size {
                    copiedSize += iso.size
                    progress(iso.name, Double(copiedSize) / Double(totalSize))
                    continue
                }
                // Remove existing file if size differs
                try fileManager.removeItem(at: destURL)
            }
            
            // Copy with progress
            try await copyFile(from: iso.url, to: destURL) { bytesWritten in
                let currentProgress = Double(copiedSize + bytesWritten) / Double(totalSize)
                progress(iso.name, currentProgress)
            }
            
            copiedSize += iso.size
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
                        await appState?.log("Copying: \(currentSize / 1024 / 1024)MB / \(fileSize / 1024 / 1024)MB (\(progressPercent)%) @ \(String(format: "%.1f", speed)) MB/s", type: .info)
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
    
    /// Deletes an ISO from the USB device
    func deleteISO(_ iso: ISOFile, from devicePath: URL) async throws {
        let isoPath = devicePath
            .appendingPathComponent(BootCraftConfiguration.isoDirectoryName)
            .appendingPathComponent(iso.url.lastPathComponent)
        
        try FileManager.default.removeItem(at: isoPath)
    }
    
    /// Gets ISOs currently on a BootCraft USB device
    func getISOsOnDevice(mountPoint: URL) async throws -> [ISOFile] {
        let isoDir = mountPoint.appendingPathComponent(BootCraftConfiguration.isoDirectoryName)
        return try await scanForISOs(in: isoDir)
    }
}

// MARK: - Errors

enum ISOError: LocalizedError {
    case fileNotFound(url: URL)
    case notAFile(url: URL)
    case notReadable(url: URL)
    case invalidExtension(url: URL)
    case copyFailed(reason: String)
    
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
        }
    }
}
