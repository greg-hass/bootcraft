import SwiftUI
import UserNotifications

/// Detail view for a selected USB device
struct USBDeviceDetailView: View {
    let device: USBDevice
    @EnvironmentObject private var appState: AppState
    @State private var showingFormatConfirmation = false
    @State private var showingEjectConfirmation = false
    @State private var isosOnDevice: [ISOFile] = []
    @State private var isLoading = false
    @State private var isRefreshingMenu = false
    @State private var isCopyingISOs = false
    @State private var showingISOPicker = false
    @State private var formatError: String?
    @State private var showingError = false
    @State private var showingSuccess = false
    @State private var successMessage = ""
    @State private var isDropTargeted = false

    var body: some View {
        mainContent
            .navigationTitle(device.displayName)
            .confirmationDialog(
                "Format USB Drive?",
                isPresented: $showingFormatConfirmation,
                titleVisibility: .visible
            ) {
                formatConfirmationButtons
            } message: {
                Text("This will erase ALL data on \(device.displayName). This action cannot be undone.")
            }
            .confirmationDialog(
                "Eject USB Drive?",
                isPresented: $showingEjectConfirmation,
                titleVisibility: .visible
            ) {
                ejectConfirmationButtons
            } message: {
                Text("Make sure all files have finished copying before ejecting.")
            }
            .alert("Format Error", isPresented: $showingError) {
                Button("OK") { }
            } message: {
                Text(formatError ?? "An unknown error occurred")
            }
            .alert("Success", isPresented: $showingSuccess) {
                Button("OK") { }
            } message: {
                Text(successMessage)
            }
            .fileImporter(
                isPresented: $showingISOPicker,
                allowedContentTypes: [.init(filenameExtension: "iso")!],
                allowsMultipleSelection: true
            ) { result in
                handleFileImportResult(result)
            }
            .task {
                await loadISOsOnDevice()
            }
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                handleDrop(providers)
            }
            .overlay {
                dropOverlay
            }
    }
    
    // MARK: - View Components
    
    @ViewBuilder
    private var mainContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                DeviceHeaderView(device: device)
                
                if let warning = device.filesystemWarning {
                    FilesystemWarningBanner(message: warning)
                }
                
                Divider()
                
                actionButtons
                
                if device.isBootCraftFormatted {
                    Divider()
                    ISOsOnDeviceView(isos: isosOnDevice, isLoading: isLoading) { iso in
                        Task { await deleteISO(iso) }
                    }
                }
                
                if appState.isExtracting {
                    Divider()
                    ExtractionProgressView()
                }
                
                if appState.isFormatting || !appState.consoleLogs.isEmpty {
                    Divider()
                    ConsoleView()
                }
                
                Spacer()
            }
            .padding(24)
        }
    }
    
    private var actionButtons: some View {
        ActionButtonsView(
            device: device,
            isBootCraftFormatted: device.isBootCraftFormatted,
            isFormatting: appState.isFormatting,
            showingFormatConfirmation: $showingFormatConfirmation,
            showingEjectConfirmation: $showingEjectConfirmation,
            onRefreshBootMenu: {
                Task { await refreshBootMenu() }
            },
            onAddISOs: {
                showingISOPicker = true
            },
            onCancelCopy: {
                appState.isoService.cancelCopy()
            },
            isCopyingISOs: isCopyingISOs
        )
    }
    
    @ViewBuilder
    private var formatConfirmationButtons: some View {
        Button("Format for BootCraft (Bootable)", role: .destructive) {
            Task { await formatDevice(mode: .bootCraft) }
        }
        Button("Format for Storage (ExFAT)", role: .destructive) {
            Task { await formatDevice(mode: .storage) }
        }
        Button("Cancel", role: .cancel) { }
    }
    
    @ViewBuilder
    private var ejectConfirmationButtons: some View {
        Button("Eject") {
            Task { await ejectDevice() }
        }
        Button("Cancel", role: .cancel) { }
    }
    
    @ViewBuilder
    private var dropOverlay: some View {
        if isDropTargeted && device.isBootCraftFormatted {
            DropTargetOverlay()
        }
    }
    
    private func handleFileImportResult(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            Task { await addISOs(urls) }
        case .failure(let error):
            formatError = "Failed to select files: \(error.localizedDescription)"
            showingError = true
        }
    }
    
    /// Handles dropped files
    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard device.isBootCraftFormatted else {
            appState.log("Format the USB first before adding ISOs", type: .warning)
            return false
        }
        
        var urls: [URL] = []
        let group = DispatchGroup()
        
        for provider in providers {
            group.enter()
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                if let url = url, url.pathExtension.lowercased() == "iso" {
                    urls.append(url)
                }
                group.leave()
            }
        }
        
        group.notify(queue: .main) {
            if !urls.isEmpty {
                Task { await self.addISOs(urls) }
            } else {
                self.appState.log("No ISO files found in dropped items", type: .warning)
            }
        }
        
        return true
    }
    
    private func loadISOsOnDevice() async {
        guard device.isBootCraftFormatted,
              let mountPoint = device.mountPoints.first(where: { $0.volumeName.hasPrefix("BOOTCRAFT") }) else {
            return
        }
        
        isLoading = true
        defer { isLoading = false }
        
        do {
            let url = URL(fileURLWithPath: mountPoint.path)
            isosOnDevice = try await appState.isoService.getISOsOnDevice(mountPoint: url)
        } catch {
            appState.errorMessage = error.localizedDescription
        }
    }
    
    private func formatDevice(mode: DiskFormatMode) async {
        // Clear previous logs and start formatting
        appState.clearLogs()
        appState.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━", type: .info)
        appState.log("Format Operation Started: \(mode == .bootCraft ? "BootCraft" : "Storage (ExFAT)")", type: .info)
        appState.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━", type: .info)

        appState.isFormatting = true
        defer { appState.isFormatting = false }

        do {
            // 1. Partition the disk
            let label = mode == .bootCraft ? StorageConstants.dataVolumeName : "USB STORAGE"
            try await appState.diskService.formatDevice(device, mode: mode, label: label)

            // 2. Wait slightly for auto-mounting to complete and system to register
            appState.log("Waiting for system to mount new partitions...", type: .info)
            try await Task.sleep(nanoseconds: 2_000_000_000)
            await appState.refreshDevices()

            // 3. Find the new mount point
            appState.log("Locating volume...", type: .info)
            guard let updatedDevice = appState.connectedDevices.first(where: { $0.id == device.id }),
                  let mountPoint = updatedDevice.mountPoints.first(where: { $0.volumeName == label }) else {
                throw NSError(domain: "BootCraft", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not find volume '\(label)' after formatting. Please try re-plugging the device."])
            }
            appState.log("Found volume at \(mountPoint.path)", type: .success)

            if mode == .bootCraft {
                // 4. Install GRUB structure (creates /boot/grub and /isos)
                let mountURL = URL(fileURLWithPath: mountPoint.path)
                try await appState.grubService.installGRUB(to: mountURL)
                
                // 5. Refresh view
                await loadISOsOnDevice()
                
                appState.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━", type: .success)
                appState.log("USB Drive Ready! You can now add ISO files.", type: .success)
                appState.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━", type: .success)
            } else {
                appState.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━", type: .success)
                appState.log("USB Drive Formatted as '\(label)' (ExFAT).", type: .success)
                appState.log("Ready for general storage.", type: .success)
                appState.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━", type: .success)
            }

        } catch {
            appState.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━", type: .error)
            appState.log("Error: \(error.localizedDescription)", type: .error)
            appState.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━", type: .error)
            formatError = error.localizedDescription
            showingError = true
        }
    }
    
    private func ejectDevice() async {
        // Proceed with ejection
        do {
            try await appState.diskService.ejectDevice(device)
            appState.selectedDevice = nil
            await appState.refreshDevices()
        } catch {
            formatError = error.localizedDescription
            showingError = true
        }
    }
    
    private func refreshBootMenu() async {
        guard let mountPoint = device.mountPoints.first(where: { $0.volumeName.contains("BOOTCRAFT") }) else {
            formatError = "Could not find BOOTCRAFT volume"
            showingError = true
            return
        }
        
        isRefreshingMenu = true
        defer { isRefreshingMenu = false }
        
        do {
            let mountURL = URL(fileURLWithPath: mountPoint.path)
            let config = BootCraftConfiguration()
            
            // Update GRUB config with ISOs found on device
            try await appState.grubService.updateGRUBConfig(for: mountURL, config: config)
            
            // Reload ISOs list
            await loadISOsOnDevice()
            
            let count = isosOnDevice.count
            successMessage = "Boot menu updated! Found \(count) ISO\(count == 1 ? "" : "s")."
            showingSuccess = true
        } catch {
            formatError = "Failed to update boot menu: \(error.localizedDescription)"
            showingError = true
        }
    }
    
    private func addISOs(_ urls: [URL]) async {
        guard let mountPoint = device.mountPoints.first(where: { $0.volumeName.contains("BOOTCRAFT") }) else {
            formatError = "Could not find BOOTCRAFT volume"
            showingError = true
            return
        }
        
        let mountURL = URL(fileURLWithPath: mountPoint.path)
        
        isCopyingISOs = true
        defer { isCopyingISOs = false }
        
        do {
            // Create ISOFile objects from URLs
            var isoFiles: [ISOFile] = []
            for url in urls {
                if url.pathExtension.lowercased() == "iso" {
                    if let iso = try? ISOFile(url: url) {
                        isoFiles.append(iso)
                    }
                }
            }
            
            guard !isoFiles.isEmpty else {
                formatError = "No valid ISO files selected"
                showingError = true
                return
            }
            
            appState.log("Preparing to add \(isoFiles.count) ISO(s) to USB...", type: .info)
            appState.log("Using direct extraction to support large ISOs on FAT32 partition.", type: .info)
            
            // Start extraction process
            appState.isExtracting = true
            appState.extractionProgress = 0
            
            for (index, iso) in isoFiles.enumerated() {
                appState.extractionStep = "Extracting \(iso.name)..."
                
                // Extract directly from the source ISO path to the USB mount point
                try await appState.isoService.extractISO(iso, to: mountURL)
                
                // Update progress
                appState.extractionProgress = Double(index + 1) / Double(isoFiles.count)
            }
            
            appState.isExtracting = false
            
            appState.log("Extraction complete! Refreshing boot menu...", type: .success)
            
            // Auto-refresh boot menu
            await refreshBootMenu()
            
            // Show clear completion message
            appState.log("", type: .info)
            appState.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━", type: .success)
            appState.log("✅ DONE! ISO ready to boot.", type: .success)
            appState.log("➕ Add more ISOs, or eject USB to test boot.", type: .success)
            appState.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━", type: .success)
            appState.log("", type: .info)
            
            // Send system notification
            sendNotification(
                title: "ISO Ready to Boot",
                body: "\(isoFiles.count) ISO(s) added to \(device.displayName)"
            )
            
            // Notify to refresh space indicator
            NotificationCenter.default.post(name: .init("isoOperationCompleted"), object: nil)
            
        } catch {
            appState.isExtracting = false
            formatError = "Failed to copy/extract ISOs: \(error.localizedDescription)"
            showingError = true
            appState.log("Failed: \(error.localizedDescription)", type: .error)
            
            // Send failure notification
            sendNotification(
                title: "ISO Copy Failed",
                body: error.localizedDescription
            )
        }
    }
    
    /// Sends a system notification
    private func sendNotification(title: String, body: String) {
        // Only send notifications if we have a valid bundle (prevents crash in unbundled builds)
        guard Bundle.main.bundleIdentifier != nil else { return }
        
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        
        UNUserNotificationCenter.current().add(request)
    }

    private func deleteISO(_ iso: ISOFile) async {
        do {
            try FileManager.default.removeItem(at: iso.url)
            
            // Refresh menu which re-scans and updates config
            await refreshBootMenu()
            
            // Update UI list
            await loadISOsOnDevice()
            
            // Notify to refresh space indicator
            NotificationCenter.default.post(name: .init("isoOperationCompleted"), object: nil)
            
            // Override success message
            successMessage = "Deleted \(iso.name) and updated boot menu."
            showingSuccess = true
        } catch {
            formatError = "Failed to delete: \(error.localizedDescription)"
            showingError = true
        }
    }
}
