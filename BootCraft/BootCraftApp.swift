import SwiftUI
import UserNotifications
import Combine

@main
struct BootCraftApp: App {
    @StateObject private var appState = AppState()
    
    init() {
        // Request notification permissions only if we have a valid bundle (prevents crash in unbundled builds)
        if Bundle.main.bundleIdentifier != nil {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
    }
    
    var body: some Scene {
        WindowGroup {
            MainView()
                .environmentObject(appState)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1000, height: 700)
        .commands {
            // Custom keyboard shortcuts
            CommandGroup(after: .sidebar) {
                Button("Eject Selected Device") {
                    NotificationCenter.default.post(name: .init("ejectDevice"), object: nil)
                }
                .keyboardShortcut("e", modifiers: .command)
                
                Divider()
            }
        }
        
        Settings {
            SettingsView()
                .environmentObject(appState)
        }
    }
}

/// Global application state container that orchestrates specialized stores
@MainActor
class AppState: ObservableObject {
    // Specialized Stores
    let deviceStore: DeviceStore
    let isoStore: ISOStore
    let loggerStore: LoggerStore
    let operationStore: OperationStore
    
    // Services
    let diskService: DiskServiceProtocol = DiskService()
    let grubService: GRUBServiceProtocol = GRUBService()
    let isoService: ISOServiceProtocol = ISOService()
    let persistenceService: PersistenceServiceProtocol = PersistenceService()
    let setupService: SetupServiceProtocol = SetupService()

    // Backward Compatibility Published Properties
    // Using simple wrappers or syncing via Combine would be ideal, 
    // but for now we'll maintain these to avoid breaking current views.
    
    @Published var connectedDevices: [USBDevice] = []
    @Published var selectedDevice: USBDevice?
    @Published var isoLibrary: [ISOFile] = []
    @Published var consoleLogs: [ConsoleLog] = []
    
    @Published var extractionProgress: Double = 0
    @Published var extractionStep: String = ""
    @Published var isExtracting: Bool = false
    @Published var isFormatting: Bool = false
    @Published var currentOperation: String = ""
    @Published var errorMessage: String?
    
    @Published var isoFolderPath: URL {
        didSet {
            isoStore.isoFolderPath = isoFolderPath
        }
    }
    
    // Task group to keep subscriptions alive
    private var bag = Set<AnyCancellable>()

    init() {
        // 1. Initialize logic-heavy stores first
        let logger = LoggerStore()
        self.loggerStore = logger
        self.operationStore = OperationStore()
        
        // 2. Load initial path for folder path property
        if let savedPath = UserDefaults.standard.string(forKey: "isoFolderPath") {
            self.isoFolderPath = URL(fileURLWithPath: savedPath)
        } else {
            self.isoFolderPath = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        }
        
        // 3. Initialize feature stores
        self.deviceStore = DeviceStore(diskService: diskService, logger: logger)
        self.isoStore = ISOStore(isoService: isoService, logger: logger)
        
        // 4. Configure Services
        diskService.logger = logger
        grubService.logger = logger
        isoService.logger = logger
        isoService.progressReporter = operationStore
        persistenceService.logger = logger
        persistenceService.progressReporter = operationStore
        setupService.logger = logger
        
        diskService.setupService = setupService
        isoService.setupService = setupService
        persistenceService.setupService = setupService
        
        // 5. Connect the Published properties (Syncing Store -> AppState)
        setupSync()
        
        // 6. Startup Tasks
        deviceStore.startMonitoring()
        Task {
            try? await setupService.validateEnvironment()
        }
    }
    
    private func setupSync() {
        deviceStore.$connectedDevices.assign(to: &$connectedDevices)
        deviceStore.$selectedDevice.assign(to: &$selectedDevice)
        isoStore.$isoLibrary.assign(to: &$isoLibrary)
        loggerStore.$logs.assign(to: &$consoleLogs)
        
        operationStore.$isExtracting.assign(to: &$isExtracting)
        operationStore.$extractionProgress.assign(to: &$extractionProgress)
        operationStore.$extractionStep.assign(to: &$extractionStep)
        operationStore.$isFormatting.assign(to: &$isFormatting)
        operationStore.$currentOperation.assign(to: &$currentOperation)
    }
    
    // Logic delegated to Stores
    
    func scanISOFolder() async {
        await isoStore.scanISOFolder()
    }
    
    func chooseISOFolder() {
        isoStore.chooseISOFolder()
    }
    
    func refreshDevices() async {
        await deviceStore.refreshDevices()
    }
}

// MARK: - Loggable Conformance (Delegating to LoggerStore)
extension AppState: Loggable {
    nonisolated func log(_ message: String, type: ConsoleLogType) {
        Task { @MainActor in
            loggerStore.log(message, type: type)
        }
    }

    nonisolated func clearLogs() {
        Task { @MainActor in
            loggerStore.clearLogs()
        }
    }
}

// MARK: - ProgressReporter Conformance (Delegating to OperationStore)
extension AppState: ProgressReporter {
    nonisolated func updateProgress(_ progress: Double, step: String) {
        Task { @MainActor in
            operationStore.updateProgress(progress, step: step)
        }
    }
    
    nonisolated func setBusy(_ isBusy: Bool) {
        Task { @MainActor in
            operationStore.setBusy(isBusy)
        }
    }
}

// MARK: - Stores

/// Store for managing console logs and application history
@MainActor
/// Store for managing console logs and application history
class LoggerStore: ObservableObject, Loggable {
    @MainActor @Published var logs: [ConsoleLog] = []
    private let maxLogCount = 500
    
    nonisolated func log(_ message: String, type: ConsoleLogType) {
        Task { @MainActor in
            let entry = ConsoleLog(message: message, type: type)
            logs.append(entry)
            
            // Print to debug console
            print("\(type.prefix) \(message)")
            
            // Capped buffer: Keep only the latest 500 entries
            if logs.count > maxLogCount {
                logs = Array(logs.suffix(maxLogCount))
            }
        }
    }
    
    nonisolated func clearLogs() {
        Task { @MainActor in
            logs.removeAll()
        }
    }
}

/// Store for managing connected USB storage devices
@MainActor
class DeviceStore: ObservableObject {
    @Published var connectedDevices: [USBDevice] = []
    @Published var selectedDevice: USBDevice?
    
    private let diskService: DiskServiceProtocol
    private weak var logger: Loggable?
    
    init(diskService: DiskServiceProtocol, logger: Loggable?) {
        self.diskService = diskService
        self.logger = logger
    }
    
    func startMonitoring() {
        Task {
            await diskService.startMonitoring { [weak self] devices in
                Task { @MainActor in
                    self?.connectedDevices = devices
                    self?.validateSelection(with: devices)
                }
            }
        }
    }
    
    func refreshDevices() async {
        do {
            let devices = try await diskService.getConnectedUSBDevices()
            self.connectedDevices = devices
            self.validateSelection(with: devices)
        } catch {
            logger?.log("Failed to refresh devices: \(error.localizedDescription)", type: .error)
        }
    }
    
    private func validateSelection(with devices: [USBDevice]) {
        if let selected = selectedDevice,
           !devices.contains(where: { $0.id == selected.id }) {
            selectedDevice = nil
        }
    }
}

/// Store for managing the ISO library and watched folder
@MainActor
class ISOStore: ObservableObject {
    @Published var isoLibrary: [ISOFile] = []
    @Published var isoFolderPath: URL {
        didSet {
            UserDefaults.standard.set(isoFolderPath.path, forKey: "isoFolderPath")
            Task { await scanISOFolder() }
        }
    }
    
    private let isoService: ISOServiceProtocol
    private weak var logger: Loggable?
    
    init(isoService: ISOServiceProtocol, logger: Loggable?) {
        self.isoService = isoService
        self.logger = logger
        
        // Load saved ISO folder path or use Downloads
        if let savedPath = UserDefaults.standard.string(forKey: "isoFolderPath") {
            self.isoFolderPath = URL(fileURLWithPath: savedPath)
        } else {
            self.isoFolderPath = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        }
        
        Task {
            await scanISOFolder()
        }
    }
    
    func scanISOFolder() async {
        do {
            isoLibrary = try await isoService.scanForISOs(in: isoFolderPath)
        } catch {
            logger?.log("Error scanning ISO folder: \(error.localizedDescription)", type: .error)
        }
    }
    
    func chooseISOFolder() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose a folder containing ISO files"
        panel.prompt = "Select Folder"
        
        if panel.runModal() == .OK, let url = panel.url {
            isoFolderPath = url
        }
    }
}

/// Store for tracking long-running operations like USB creation or ISO extraction
@MainActor
/// Store for tracking long-running operations like USB creation or ISO extraction
class OperationStore: ObservableObject, ProgressReporter {
    @MainActor @Published var isExtracting: Bool = false
    @MainActor @Published var extractionProgress: Double = 0
    @MainActor @Published var extractionStep: String = ""
    
    @MainActor @Published var isFormatting: Bool = false
    @MainActor @Published var currentOperation: String = ""
    
    nonisolated func updateProgress(_ progress: Double, step: String) {
        Task { @MainActor in
            self.extractionProgress = progress
            self.extractionStep = step
        }
    }
    
    nonisolated func setBusy(_ isBusy: Bool) {
        Task { @MainActor in
            self.isExtracting = isBusy
        }
    }
}
