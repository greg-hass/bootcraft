import SwiftUI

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
    // @State private var showingVerification = false
    // @State private var verificationResult: BootVerificationResult?
    // @State private var isVerifying = false
    // @State private var pendingEject = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                // Device Header
                DeviceHeaderView(device: device)

                // Filesystem Warning (if applicable)
                if let warning = device.filesystemWarning {
                    FilesystemWarningBanner(message: warning)
                }

                Divider()

                // Action Buttons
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
                
                if device.isBootCraftFormatted {
                    Divider()

                    // ISOs on this device
                    ISOsOnDeviceView(isos: isosOnDevice, isLoading: isLoading) { iso in
                        Task { await deleteISO(iso) }
                    }
                }

                // Console output (shown when formatting or when there are logs)
                if appState.isFormatting || !appState.consoleLogs.isEmpty {
                    Divider()

                    ConsoleView()
                }

                Spacer()
            }
            .padding(24)
        }
        .navigationTitle(device.displayName)
        .confirmationDialog(
            "Format USB Drive?",
            isPresented: $showingFormatConfirmation,
            titleVisibility: .visible
        ) {
            Button("Format", role: .destructive) {
                Task { await formatDevice() }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This will erase ALL data on \(device.displayName). This action cannot be undone.")
        }
        .confirmationDialog(
            "Eject USB Drive?",
            isPresented: $showingEjectConfirmation,
            titleVisibility: .visible
        ) {
            Button("Eject") {
                Task { await ejectDevice() }
            }
            Button("Cancel", role: .cancel) { }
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
            switch result {
            case .success(let urls):
                Task { await addISOs(urls) }
            case .failure(let error):
                formatError = "Failed to select files: \(error.localizedDescription)"
                showingError = true
            }
        }
        // .sheet(isPresented: $showingVerification) {
        //     if let result = verificationResult {
        //         VerificationResultView(
        //             result: result,
        //             onDismiss: {
        //                 showingVerification = false
        //                 pendingEject = false
        //             },
        //             onForceEject: pendingEject ? {
        //                 showingVerification = false
        //                 Task { await forceEject() }
        //             } : nil
        //         )
        //     }
        // }
        .task {
            await loadISOsOnDevice()
        }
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
    
    private func formatDevice() async {
        // Clear previous logs and start formatting
        appState.clearLogs()
        appState.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━", type: .info)
        appState.log("BootCraft USB Creation Started", type: .info)
        appState.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━", type: .info)

        appState.isFormatting = true
        defer { appState.isFormatting = false }

        do {
            // 1. Partition the disk
            try await appState.diskService.formatDevice(device)

            // 2. Wait slightly for auto-mounting to complete and system to register
            appState.log("Waiting for system to mount new partitions...", type: .info)
            try await Task.sleep(nanoseconds: 2_000_000_000)
            await appState.refreshDevices()

            // 3. Find the new BOOTCRAFT mount point
            appState.log("Locating BOOTCRAFT data partition...", type: .info)
            guard let updatedDevice = appState.connectedDevices.first(where: { $0.id == device.id }),
                  let mountPoint = updatedDevice.mountPoints.first(where: { $0.volumeName.contains("BOOTCRAFT") }) else {
                throw NSError(domain: "BootCraft", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not find BOOTCRAFT volume after formatting. Please try re-plugging the device."])
            }
            appState.log("Found BOOTCRAFT at \(mountPoint.path)", type: .success)

            // 4. Install GRUB structure (creates /boot/grub and /isos)
            let mountURL = URL(fileURLWithPath: mountPoint.path)
            try await appState.grubService.installGRUB(to: mountURL)

            // 5. Refresh view
            await loadISOsOnDevice()

            appState.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━", type: .success)
            appState.log("USB Drive Ready! You can now add ISO files.", type: .success)
            appState.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━", type: .success)

        } catch {
            appState.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━", type: .error)
            appState.log("Error: \(error.localizedDescription)", type: .error)
            appState.log("━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━", type: .error)
            formatError = error.localizedDescription
            showingError = true
        }
    }
    
    private func ejectDevice() async {
        // TODO: Re-enable verification once files are added to Xcode project
        // // Run verification before ejecting if it's a BootCraft drive
        // if device.isBootCraftFormatted,
        //    let mountPoint = device.mountPoints.first(where: { $0.volumeName.contains("BOOTCRAFT") }) {
        //     do {
        //         let mountURL = URL(fileURLWithPath: mountPoint.path)
        //         let result = try await appState.verificationService.verifyBootConfiguration(for: mountURL)
        //
        //         // Show verification result if there are issues
        //         if !result.overallStatus {
        //             pendingEject = true
        //             verificationResult = result
        //             showingVerification = true
        //             appState.log("⚠️ Boot configuration has issues - review before ejecting", type: .warning)
        //             return // Don't eject yet, let user review
        //         } else {
        //             appState.log("✅ Boot configuration verified - safe to eject", type: .success)
        //         }
        //     } catch {
        //         // Log but don't block ejection if verification fails
        //         appState.log("⚠️ Could not verify boot configuration: \(error.localizedDescription)", type: .warning)
        //     }
        // }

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

    // private func forceEject() async {
    //     pendingEject = false
    //     await performEject()
    // }
    //
    // private func performEject() async {
    //     do {
    //         try await appState.diskService.ejectDevice(device)
    //         appState.selectedDevice = nil
    //         await appState.refreshDevices()
    //     } catch {
    //         formatError = error.localizedDescription
    //         showingError = true
    //     }
    // }
    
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
        let isoDir = mountURL.appendingPathComponent(BootCraftConfiguration.isoDirectoryName)
        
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
            
            await appState.log("Copying \(isoFiles.count) ISO(s) to USB...", type: .info)
            
            // Use ISOService for fast copy with progress
            appState.isoService.appState = appState
            try await appState.isoService.copyISOs(isoFiles, to: isoDir) { name, progress in
                // Progress is logged by ISOService
            }
            
            await appState.log("Copy complete! Refreshing boot menu...", type: .success)
            
            // Auto-refresh boot menu
            await refreshBootMenu()
            
        } catch {
            formatError = "Failed to copy ISOs: \(error.localizedDescription)"
            showingError = true
            await appState.log("Copy failed: \(error.localizedDescription)", type: .error)
        }
    }

    
    private func repairGRUB() async {
        guard let mountPoint = device.mountPoints.first(where: { $0.volumeName.contains("BOOTCRAFT") }) else {
            formatError = "Could not find BOOTCRAFT volume"
            showingError = true
            return
        }

        do {
            let mountURL = URL(fileURLWithPath: mountPoint.path)
            // installGRUB repairs directory structure and reinstalls files
            try await appState.grubService.installGRUB(to: mountURL)

            // Reload
            await loadISOsOnDevice()

            successMessage = "Bootloader (GRUB) repaired successfully!"
            showingSuccess = true
        } catch {
            formatError = "Failed to repair GRUB: \(error.localizedDescription)"
            showingError = true
        }
    }

    // TODO: Re-enable verification once files are added to Xcode project
    // private func verifyBootConfig() async {
    //     guard let mountPoint = device.mountPoints.first(where: { $0.volumeName.contains("BOOTCRAFT") }) else {
    //         formatError = "Could not find BOOTCRAFT volume"
    //         showingError = true
    //         return
    //     }
    //
    //     isVerifying = true
    //     defer { isVerifying = false }
    //
    //     do {
    //         let mountURL = URL(fileURLWithPath: mountPoint.path)
    //         let result = try await appState.verificationService.verifyBootConfiguration(for: mountURL)
    //         verificationResult = result
    //         showingVerification = true
    //     } catch {
    //         formatError = "Failed to verify boot configuration: \(error.localizedDescription)"
    //         showingError = true
    //     }
    // }


    private func deleteISO(_ iso: ISOFile) async {
        do {
            try FileManager.default.removeItem(at: iso.url)
            
            // Refresh menu which re-scans and updates config
            await refreshBootMenu()
            
            // Update UI list
            await loadISOsOnDevice()
            
            // Override success message
            successMessage = "Deleted \(iso.name) and updated boot menu."
            showingSuccess = true
        } catch {
            formatError = "Failed to delete: \(error.localizedDescription)"
            showingError = true
        }
    }
}

/// Device header with icon and info
struct DeviceHeaderView: View {
    let device: USBDevice
    
    var body: some View {
        HStack(spacing: 20) {
            // Device icon
            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(.quaternary)
                    .frame(width: 80, height: 80)
                
                Image(systemName: device.isBootCraftFormatted ? "externaldrive.fill.badge.checkmark" : "externaldrive.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(device.isBootCraftFormatted ? .green : .primary)
            }
            
            // Device info
            VStack(alignment: .leading, spacing: 6) {
                Text(device.displayName)
                    .font(.title)
                    .fontWeight(.bold)
                
                HStack(spacing: 16) {
                    Label(device.formattedSize, systemImage: "internaldrive")
                    
                    if let vendor = device.vendor, !vendor.isEmpty {
                        Label(vendor, systemImage: "building.2")
                    }
                    
                    if device.isBootCraftFormatted {
                        Label("BootCraft Ready", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(.green)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            
            Spacer()
        }
    }
}

/// Action buttons for device operations
struct ActionButtonsView: View {
    let device: USBDevice
    let isBootCraftFormatted: Bool
    let isFormatting: Bool
    @Binding var showingFormatConfirmation: Bool
    @Binding var showingEjectConfirmation: Bool
    var onRefreshBootMenu: (() -> Void)?
    var onAddISOs: (() -> Void)?
    var onCancelCopy: (() -> Void)?
    var isCopyingISOs: Bool = false

    var body: some View {
        VStack(spacing: 12) {
            if isBootCraftFormatted {
                // Primary actions for BootCraft drives
                HStack(spacing: 12) {
                    Button {
                        openInFinder()
                    } label: {
                        Label("Open in Finder", systemImage: "folder")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    
                    Button {
                        onRefreshBootMenu?()
                    } label: {
                        Label("Refresh Boot Menu", systemImage: "arrow.clockwise")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
                .disabled(isFormatting || isCopyingISOs)
                
                HStack(spacing: 12) {
                    // Add ISOs button / Cancel button
                    if isCopyingISOs {
                        Button(role: .destructive) {
                            onCancelCopy?()
                        } label: {
                            HStack {
                                Image(systemName: "xmark.circle")
                                Text("Cancel Copy")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    } else {
                        Button {
                            onAddISOs?()
                        } label: {
                            Label("Add ISOs", systemImage: "plus.circle")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .disabled(isFormatting)
                    }
                    
                    // Repair Bootloader button removed - bootloader is now installed during format
                    // If bootloader is broken, reformatting is the fix
                    
                    Button(role: .destructive) {
                        showingFormatConfirmation = true
                    } label: {
                        if isFormatting {
                            HStack {
                                ProgressView()
                                    .controlSize(.small)
                                Text("Formatting...")
                            }
                            .frame(maxWidth: .infinity)
                        } else {
                            Label("Reformat Drive (Wipe)", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .disabled(isFormatting)
                }
                
                // Info text
                Text("Tip: Drag ISO files to the 'isos' folder, then click 'Refresh Boot Menu'")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                
            } else {
                Button {
                    showingFormatConfirmation = true
                } label: {
                    if isFormatting {
                        HStack {
                            ProgressView()
                                .controlSize(.small)
                            Text("Formatting...")
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        Label("Format as BootCraft", systemImage: "externaldrive.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(isFormatting)
            }
            
            Button {
                showingEjectConfirmation = true
            } label: {
                Label("Eject", systemImage: "eject.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(isFormatting)
        }
    }
    
    private func openInFinder() {
        if let mountPoint = device.mountPoints.first(where: { $0.volumeName.contains("BOOTCRAFT") })?.path {
            // Open the isos folder directly
            let isosPath = URL(fileURLWithPath: mountPoint).appendingPathComponent(BootCraftConfiguration.isoDirectoryName)
            if FileManager.default.fileExists(atPath: isosPath.path) {
                NSWorkspace.shared.open(isosPath)
            } else {
                // Fallback to volume root if isos folder doesn't exist yet
                NSWorkspace.shared.open(URL(fileURLWithPath: mountPoint))
            }
        } else if let mountPoint = device.mountPoints.first?.path {
            NSWorkspace.shared.open(URL(fileURLWithPath: mountPoint))
        }
    }
}

/// Warning banner for unsupported filesystems
struct FilesystemWarningBanner: View {
    let message: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 4) {
                Text("Unsupported Filesystem Detected")
                    .font(.headline)
                    .foregroundStyle(.primary)

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(16)
        .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.orange.opacity(0.3), lineWidth: 1)
        )
    }
}

/// View showing ISOs currently on the device
struct ISOsOnDeviceView: View {
    let isos: [ISOFile]
    let isLoading: Bool
    let onDelete: (ISOFile) -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("ISOs on Device")
                .font(.headline)
            
            if isLoading {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding()
            } else if isos.isEmpty {
                HStack {
                    Image(systemName: "opticaldisc")
                        .font(.title)
                        .foregroundStyle(.secondary)
                    
                    VStack(alignment: .leading) {
                        Text("No ISOs found")
                            .font(.subheadline)
                            .fontWeight(.medium)
                        Text("Add ISO files to make this drive bootable")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(isos) { iso in
                        ISORowView(iso: iso, onDelete: { onDelete(iso) })
                    }
                }
            }
        }
    }
}

/// Row displaying a single ISO file
struct ISORowView: View {
    let iso: ISOFile
    let onDelete: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            DistroIconView(distro: iso.distroType, size: 30)
            
            VStack(alignment: .leading, spacing: 2) {
                Text(iso.name)
                    .font(.headline)
                
                HStack(spacing: 8) {
                    Text(iso.distroType.displayName)
                        .font(.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.blue.opacity(0.2), in: Capsule())
                    
                    Text(iso.formattedSize)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            
            Spacer()
            
            Button(action: onDelete) {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.red)
        }
        .padding()
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }
}

#Preview {
    USBDeviceDetailView(device: USBDevice(
        id: "/dev/disk4",
        name: "USB Drive",
        vendor: "SanDisk",
        size: 32_000_000_000,
        isRemovable: true,
        isExternal: true,
        mountPoints: [],
        unmountedPartitions: []
    ))
    .environmentObject(AppState())
}

