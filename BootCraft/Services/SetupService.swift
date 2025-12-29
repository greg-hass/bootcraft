import Foundation

/// Protocol for environment validation and tool discovery
protocol SetupServiceProtocol: AnyObject {
    var logger: Loggable? { get set }
    func validateEnvironment() async throws
    func path(for binary: String) -> String?
}

/// Service responsible for validating the environment and finding/installing required binary tools
class SetupService: SetupServiceProtocol {
    weak var logger: Loggable?
    
    private let fileManager = FileManager.default
    
    /// Map of tool names to their verified paths
    private var verifiedPaths: [String: String] = [:]
    
    /// Required Homebrew packages
    private enum Packages {
        static let p7zip = "p7zip"
        static let e2fsprogs = "e2fsprogs"
    }
    
    // MARK: - Path Resolution
    
    /// Gets the verified path for a specific binary
    func path(for binary: String) -> String? {
        if let path = verifiedPaths[binary] {
            return path
        }
        
        // Search common locations if not cached
        let commonPaths = [
            "/opt/homebrew/bin/\(binary)",
            "/opt/homebrew/sbin/\(binary)",
            "/usr/local/bin/\(binary)",
            "/usr/local/sbin/\(binary)",
            "/usr/bin/\(binary)",
            "/bin/\(binary)"
        ]
        
        for path in commonPaths {
            if fileManager.fileExists(atPath: path) {
                verifiedPaths[binary] = path
                return path
            }
        }
        
        return nil
    }
    
    // MARK: - Validation & Setup
    
    /// Validates that all required tools are present, attempting installation if possible
    func validateEnvironment() async throws {
        logger?.log("Validating environment and tools...", type: .info)
        
        // 1. Check for 7z (p7zip)
        if path(for: StorageConstants.Binaries.sevenZip) == nil {
            logger?.log("7z not found. Attempting to install p7zip...", type: .warning)
            try await installPackage(Packages.p7zip)
        }
        
        // 2. Check for mke2fs/debugfs (e2fsprogs)
        if path(for: StorageConstants.Binaries.mke2fs) == nil {
            logger?.log("e2fsprogs not found. Attempting to install...", type: .warning)
            try await installPackage(Packages.e2fsprogs)
        }
        
        logger?.log("Environment validation complete.", type: .success)
    }
    
    /// Installs a package via Homebrew
    private func installPackage(_ package: String) async throws {
        guard let brew = path(for: StorageConstants.Binaries.brew) else {
            throw SetupError.homebrewMissing
        }
        
        logger?.log("Installing \(package) via Homebrew...", type: .command)
        
        let process = Process()
        process.executableURL = URL(fileURLWithPath: brew)
        process.arguments = ["install", package]
        
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        
        try process.run()
        process.waitUntilExit()
        
        if process.terminationStatus != 0 {
            let output = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw SetupError.installationFailed(package: package, reason: output)
        }
        
        // Clear cache to force re-discovery
        verifiedPaths.removeAll()
        
        if path(for: package.replacingOccurrences(of: "p7", with: "")) == nil && package != Packages.e2fsprogs {
             // Some packages have different binary names than package names
        }
        
        logger?.log("\(package) installed successfully!", type: .success)
    }
}

enum SetupError: LocalizedError {
    case homebrewMissing
    case installationFailed(package: String, reason: String)
    case binaryMissing(String)
    
    var errorDescription: String? {
        switch self {
        case .homebrewMissing:
            return "Homebrew not found. Please install it from https://brew.sh"
        case .installationFailed(let pkg, let reason):
            return "Failed to install \(pkg): \(reason)"
        case .binaryMissing(let bin):
            return "Required tool '\(bin)' is missing and could not be installed."
        }
    }
}
