import SwiftUI

@main
struct BootCraftApp: App {
    @StateObject private var appState = AppState()
    
    var body: some Scene {
        WindowGroup {
            MainView()
                .environmentObject(appState)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1000, height: 700)
        
        Settings {
            SettingsView()
                .environmentObject(appState)
        }
    }
}

/// Global application state shared across views
@MainActor
class AppState: ObservableObject {
    @Published var connectedDevices: [USBDevice] = []
    @Published var selectedDevice: USBDevice?
    @Published var isoLibrary: [ISOFile] = []
    @Published var isCreatingUSB: Bool = false
    @Published var isFormatting: Bool = false
    @Published var creationProgress: Double = 0
    @Published var currentOperation: String = ""
    @Published var errorMessage: String?
    @Published var consoleLogs: [ConsoleLog] = []
    
    let diskService = DiskService()
    let grubService = GRUBService()
    let isoService = ISOService()
    // let verificationService = BootVerificationService()

    init() {
        // Set up service references for logging
        diskService.appState = self
        grubService.appState = self
        // verificationService.appState = self
        startDeviceMonitoring()
    }
    
    func startDeviceMonitoring() {
        Task {
            await diskService.startMonitoring { [weak self] devices in
                Task { @MainActor in
                    self?.connectedDevices = devices
                    if let selected = self?.selectedDevice,
                       !devices.contains(where: { $0.id == selected.id }) {
                        self?.selectedDevice = nil
                    }
                }
            }
        }
    }
    
    func refreshDevices() async {
        do {
            connectedDevices = try await diskService.getConnectedUSBDevices()
        } catch {
            errorMessage = "Failed to refresh devices: \(error.localizedDescription)"
        }
    }

    func log(_ message: String, type: ConsoleLogType = .info) {
        let log = ConsoleLog(message: message, type: type)
        consoleLogs.append(log)
    }

    func clearLogs() {
        consoleLogs.removeAll()
    }
}

/// Console log entry
struct ConsoleLog: Identifiable {
    let id = UUID()
    let timestamp = Date()
    let message: String
    let type: ConsoleLogType

    var formattedTimestamp: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: timestamp)
    }
}

/// Console log types
enum ConsoleLogType {
    case info
    case success
    case warning
    case error
    case command

    var color: Color {
        switch self {
        case .info: return .primary
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        case .command: return .cyan
        }
    }

    var prefix: String {
        switch self {
        case .info: return "ℹ️"
        case .success: return "✅"
        case .warning: return "⚠️"
        case .error: return "❌"
        case .command: return "▶"
        }
    }
}
