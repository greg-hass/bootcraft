import Foundation

/// Configuration for creating a BootCraft USB drive
struct BootCraftConfiguration: Codable {
    /// Label for the data partition
    var volumeLabel: String = "BOOTCRAFT"
    
    /// GRUB menu timeout in seconds (0 = wait forever)
    var bootMenuTimeout: Int = 30
    
    /// Whether to show the GRUB menu countdown
    var showCountdown: Bool = true
    
    /// Default boot entry index
    var defaultEntry: Int = 0
    
    /// GRUB theme name
    var themeName: String = "bootcraft"
    
    /// Screen resolution for GRUB menu
    var resolution: GRUBResolution = .auto
    
    /// Directory name for storing ISOs on the USB
    static let isoDirectoryName = "isos"
    
    /// GRUB configuration filename
    static let grubConfigFilename = "grub.cfg"
}

/// Supported GRUB screen resolutions
enum GRUBResolution: String, Codable, CaseIterable {
    case auto = "auto"
    case r1920x1080 = "1920x1080"
    case r1600x900 = "1600x900"
    case r1280x720 = "1280x720"
    case r1024x768 = "1024x768"
    case r800x600 = "800x600"
    
    var displayName: String {
        switch self {
        case .auto: return "Automatic"
        default: return rawValue
        }
    }
}

/// State tracking for USB creation process
enum USBCreationState: Equatable {
    case idle
    case unmounting
    case formatting
    case creatingPartitions
    case installingGRUB
    case copyingISOs(current: String, progress: Double)
    case generatingConfig
    case verifying
    case completed
    case failed(String)
    
    var description: String {
        switch self {
        case .idle:
            return "Ready"
        case .unmounting:
            return "Unmounting volumes..."
        case .formatting:
            return "Formatting USB drive..."
        case .creatingPartitions:
            return "Creating partition scheme..."
        case .installingGRUB:
            return "Installing GRUB bootloader..."
        case .copyingISOs(let name, let progress):
            return "Copying \(name)... \(Int(progress * 100))%"
        case .generatingConfig:
            return "Generating boot configuration..."
        case .verifying:
            return "Verifying installation..."
        case .completed:
            return "Completed successfully!"
        case .failed(let error):
            return "Failed: \(error)"
        }
    }
    
    var isInProgress: Bool {
        switch self {
        case .idle, .completed, .failed:
            return false
        default:
            return true
        }
    }
}
