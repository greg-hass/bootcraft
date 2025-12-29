import Foundation

/// Protocol for persistence file management
protocol PersistenceServiceProtocol: AnyObject {
    var logger: Loggable? { get set }
    var progressReporter: ProgressReporter? { get set }
    var setupService: SetupServiceProtocol? { get set }
    
    func createPersistenceFile(for iso: ISOFile, at mountPoint: URL, sizeMB: Int) async throws
    func persistenceExists(for iso: ISOFile, at mountPoint: URL) -> Bool
    func deletePersistence(for iso: ISOFile, at mountPoint: URL) async throws
}

/// Service for creating and managing persistence files
class PersistenceService: PersistenceServiceProtocol {
    weak var logger: Loggable?
    weak var progressReporter: ProgressReporter?
    weak var setupService: SetupServiceProtocol?
    
    /// Creates a persistence file for an ISO on the USB drive
    /// - Parameters:
    ///   - iso: The ISO file to create persistence for
    ///   - mountPoint: The USB data partition mount point
    ///   - sizeMB: Size of persistence file in megabytes
    func createPersistenceFile(
        for iso: ISOFile,
        at mountPoint: URL,
        sizeMB: Int
    ) async throws {
        let isoName = iso.url.deletingPathExtension().lastPathComponent
        
        // Create persistence directory
        let persistDir = mountPoint.appendingPathComponent(StorageConstants.persistenceDirectoryName).appendingPathComponent(isoName)
        try FileManager.default.createDirectory(at: persistDir, withIntermediateDirectories: true)
        
        let persistenceFile = persistDir.appendingPathComponent(StorageConstants.Files.persistenceImg)
        
        logger?.log("Creating \(sizeMB)MB persistence file...", type: .info)
        logger?.log("This may take a few minutes for large files", type: .info)
        
        // Create sparse file first (fast)
        try await createSparseFile(at: persistenceFile, sizeMB: sizeMB)
        
        // Format as ext4 using mke2fs (requires e2fsprogs from Homebrew)
        try await formatAsExt4(persistenceFile)
        
        // For Ubuntu/Debian, create persistence.conf inside
        if iso.distroType == .ubuntu || iso.distroType == .debian || iso.distroType == .linuxMint {
            try await createPersistenceConf(in: persistenceFile, iso: iso)
        }
        
        logger?.log("Persistence file created: \(persistDir.lastPathComponent)", type: .success)
    }
    
    /// Creates a sparse file of the specified size
    private func createSparseFile(at url: URL, sizeMB: Int) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/dd")
        process.arguments = [
            "if=/dev/zero",
            "of=\(url.path)",
            "bs=1m",
            "count=0",
            "seek=\(sizeMB)"
        ]
        
        let pipe = Pipe()
        process.standardError = pipe
        
        try process.run()
        process.waitUntilExit()
        
        if process.terminationStatus != 0 {
            let error = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw PersistenceError.fileCreationFailed(error)
        }
    }
    
    /// Formats a file as ext4 filesystem
    private func formatAsExt4(_ file: URL) async throws {
        guard let mke2fsPath = setupService?.path(for: StorageConstants.Binaries.mke2fs) else {
            throw PersistenceError.mke2fsNotFound
        }
        
        logger?.log("Formatting persistence file as ext4...", type: .command)
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: mke2fsPath)
        process.arguments = [
            "-t", "ext4",
            "-L", "persistence",
            "-F",  // Force (don't ask questions)
            file.path
        ]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        
        try process.run()
        process.waitUntilExit()
        
        if process.terminationStatus != 0 {
            let error = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw PersistenceError.formatFailed(error)
        }
    }
    
    /// Creates persistence.conf inside the ext4 image (Ubuntu/Debian requirement)
    private func createPersistenceConf(in imageFile: URL, iso: ISOFile) async throws {
        guard let debugfsPath = setupService?.path(for: StorageConstants.Binaries.debugfs) else {
            logger?.log("debugfs not found - persistence.conf not created", type: .warning)
            logger?.log("You may need to create persistence.conf manually", type: .warning)
            return
        }
        
        // Create a temporary file with persistence.conf content
        let tempFile = FileManager.default.temporaryDirectory.appendingPathComponent(StorageConstants.Files.persistenceConf)
        try "/ union".write(to: tempFile, atomically: true, encoding: .utf8)
        
        // Use debugfs to write the file into the ext4 image
        let process = Process()
        process.executableURL = URL(fileURLWithPath: debugfsPath)
        process.arguments = [
            "-w", imageFile.path,
            "-R", "write \(tempFile.path) \(StorageConstants.Files.persistenceConf)"
        ]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        
        try process.run()
        process.waitUntilExit()
        
        // Clean up temp file
        try? FileManager.default.removeItem(at: tempFile)
        
        if process.terminationStatus == 0 {
            logger?.log("Created persistence.conf in image", type: .success)
        }
    }
    
    /// Checks if persistence file exists for an ISO
    func persistenceExists(for iso: ISOFile, at mountPoint: URL) -> Bool {
        let isoName = iso.url.deletingPathExtension().lastPathComponent
        let persistenceFile = mountPoint
            .appendingPathComponent(StorageConstants.persistenceDirectoryName)
            .appendingPathComponent(isoName)
            .appendingPathComponent(StorageConstants.Files.persistenceImg)
        
        return FileManager.default.fileExists(atPath: persistenceFile.path)
    }
    
    /// Deletes persistence file for an ISO
    func deletePersistence(for iso: ISOFile, at mountPoint: URL) async throws {
        let isoName = iso.url.deletingPathExtension().lastPathComponent
        let persistDir = mountPoint
            .appendingPathComponent(StorageConstants.persistenceDirectoryName)
            .appendingPathComponent(isoName)
        
        if FileManager.default.fileExists(atPath: persistDir.path) {
            try FileManager.default.removeItem(at: persistDir)
            logger?.log("Deleted persistence for \(iso.name)", type: .info)
        }
    }
}

/// Persistence errors
enum PersistenceError: LocalizedError {
    case fileCreationFailed(String)
    case mke2fsNotFound
    case homebrewNotFound
    case installFailed(String)
    case formatFailed(String)
    
    var errorDescription: String? {
        switch self {
        case .fileCreationFailed(let msg):
            return "Failed to create persistence file: \(msg)"
        case .mke2fsNotFound:
            return "mke2fs not found. Install e2fsprogs: brew install e2fsprogs"
        case .homebrewNotFound:
            return "Homebrew not found. Please install Homebrew first."
        case .installFailed(let msg):
            return "Failed to install e2fsprogs: \(msg)"
        case .formatFailed(let msg):
            return "Failed to format persistence file: \(msg)"
        }
    }
}
