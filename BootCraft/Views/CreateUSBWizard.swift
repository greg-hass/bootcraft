import SwiftUI

/// Multi-step wizard for creating a bootable USB drive
struct CreateUSBWizard: View {
    let device: USBDevice
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    
    @State private var currentStep: WizardStep = .selectISOs
    @State private var selectedISOs: [ISOFile] = []
    @State private var config = BootCraftConfiguration()
    @State private var creationState: USBCreationState = .idle
    @State private var overallProgress: Double = 0
    @State private var wipeDrive: Bool = true
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            WizardHeaderView(currentStep: currentStep, device: device)
            
            Divider()
            
            // Content
            Group {
                switch currentStep {
                case .selectISOs:
                    SelectISOsStepView(
                        selectedISOs: $selectedISOs,
                        availableISOs: appState.isoLibrary
                    )
                case .configure:
                    ConfigureStepView(
                        config: $config,
                        wipeDrive: $wipeDrive,
                        isBootCraftReady: device.isBootCraftFormatted
                    )
                case .confirm:
                    ConfirmStepView(
                        device: device,
                        selectedISOs: selectedISOs,
                        config: config,
                        wipeDrive: wipeDrive
                    )
                case .creating:
                    CreatingStepView(
                        state: creationState,
                        progress: overallProgress
                    )
                case .complete:
                    CompleteStepView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            
            Divider()
            
            // Footer with navigation buttons
            WizardFooterView(
                currentStep: $currentStep,
                canProgress: canProgress,
                isCreating: creationState.isInProgress,
                onBack: goBack,
                onNext: goNext,
                onCancel: { dismiss() }
            )
        }
        .frame(width: 600, height: 500)
    }
    
    var canProgress: Bool {
        switch currentStep {
        case .selectISOs:
            return !selectedISOs.isEmpty
        case .configure, .confirm:
            return true
        case .creating:
            return false
        case .complete:
            return true
        }
    }
    
    func goBack() {
        withAnimation {
            switch currentStep {
            case .selectISOs:
                dismiss()
            case .configure:
                currentStep = .selectISOs
            case .confirm:
                currentStep = .configure
            case .creating, .complete:
                break
            }
        }
    }
    
    func goNext() {
        withAnimation {
            switch currentStep {
            case .selectISOs:
                currentStep = .configure
            case .configure:
                currentStep = .confirm
            case .confirm:
                currentStep = .creating
                Task { await createUSB() }
            case .creating:
                break
            case .complete:
                dismiss()
            }
        }
    }
    
    func createUSB() async {
        do {
            // Step 1: Format
            if wipeDrive {
                creationState = .formatting
                overallProgress = 0.10
                try await appState.diskService.formatDevice(device, mode: .bootCraft, label: config.volumeLabel)
                
                // Wait for mount
                creationState = .unmounting  // Really "waiting for mount"
                overallProgress = 0.15
                try await Task.sleep(nanoseconds: 3_000_000_000)
                await appState.refreshDevices()
            } else {
                overallProgress = 0.15
            }
            
            // Find the new mount point
            guard let updatedDevice = appState.connectedDevices.first(where: { $0.id == device.id }),
                  let mountPoint = updatedDevice.mountPoints.first(where: { $0.volumeName.contains(config.volumeLabel) || $0.volumeName.contains("BOOTCRAFT") }) else {
                throw DiskError.deviceNotFound
            }
            
            let mountURL = URL(fileURLWithPath: mountPoint.path)
            
            // Step 2: Create directory structure and install GRUB
            creationState = .installingGRUB
            overallProgress = 0.20
            try await appState.grubService.installGRUB(to: mountURL)
            
            // Step 3: Copy ISOs (using FileManager for speed)
            let isoDirectory = mountURL.appendingPathComponent(BootCraftConfiguration.isoDirectoryName)
            try await copyISOsFast(selectedISOs, to: isoDirectory)
            
            // Step 4: Generate GRUB config
            creationState = .generatingConfig
            overallProgress = 0.95
            let isos = try await appState.isoService.getISOsOnDevice(mountPoint: mountURL)
            try await appState.grubService.writeGRUBConfig(to: mountURL, isos: isos, config: config)
            
            // Complete
            creationState = .completed
            overallProgress = 1.0
            currentStep = .complete
            
        } catch {
            creationState = .failed(error.localizedDescription)
            appState.errorMessage = error.localizedDescription
        }
    }
    
    /// Fast ISO copy using FileManager (much faster than buffered read/write)
    private func copyISOsFast(_ isos: [ISOFile], to destinationDir: URL) async throws {
        let fileManager = FileManager.default
        
        // Create destination directory
        if !fileManager.fileExists(atPath: destinationDir.path) {
            try fileManager.createDirectory(at: destinationDir, withIntermediateDirectories: true)
        }
        
        let totalSize = isos.reduce(0) { $0 + $1.size }
        var copiedSize: Int64 = 0
        
        for iso in isos {
            let destURL = destinationDir.appendingPathComponent(iso.url.lastPathComponent)
            
            await MainActor.run {
                creationState = .copyingISOs(current: iso.name, progress: Double(copiedSize) / Double(totalSize))
                overallProgress = 0.20 + (Double(copiedSize) / Double(totalSize) * 0.70)
            }
            
            // Remove existing file if present
            if fileManager.fileExists(atPath: destURL.path) {
                try fileManager.removeItem(at: destURL)
            }
            
            // Use FileManager copyItem (much faster than buffered read/write)
            try fileManager.copyItem(at: iso.url, to: destURL)
            
            copiedSize += iso.size
            
            await MainActor.run {
                creationState = .copyingISOs(current: iso.name, progress: Double(copiedSize) / Double(totalSize))
                overallProgress = 0.20 + (Double(copiedSize) / Double(totalSize) * 0.50) // Adjusted for extraction
            }
        }
        
        // Extract boot files from each ISO
        await MainActor.run {
            creationState = .copyingISOs(current: "Extracting boot files...", progress: 1.0)
        }
        
        // Find the mount point (parent of destinationDir)
        let mountURL = destinationDir.deletingLastPathComponent()
        
        for (index, iso) in isos.enumerated() {
            let copiedISOURL = destinationDir.appendingPathComponent(iso.url.lastPathComponent)
            if let copiedISO = try? ISOFile(url: copiedISOURL) {
                await MainActor.run {
                    let extractProgress = Double(index) / Double(isos.count)
                    creationState = .copyingISOs(current: "Extracting \(iso.name)...", progress: 1.0)
                    overallProgress = 0.70 + (extractProgress * 0.20)
                }
                
                try await appState.isoService.extractISO(copiedISO, to: mountURL)
            }
        }
    }
}

/// Wizard steps
enum WizardStep: Int, CaseIterable {
    case selectISOs
    case configure
    case confirm
    case creating
    case complete
    
    var title: String {
        switch self {
        case .selectISOs: return "Select ISOs"
        case .configure: return "Configure"
        case .confirm: return "Confirm"
        case .creating: return "Creating"
        case .complete: return "Complete"
        }
    }
}

/// Wizard header with step indicators
struct WizardHeaderView: View {
    let currentStep: WizardStep
    let device: USBDevice
    
    var body: some View {
        VStack(spacing: 16) {
            // Title
            Text("Create Bootable USB")
                .font(.title2)
                .fontWeight(.bold)
            
            Text("Target: \(device.displayName)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            
            // Step indicators
            HStack(spacing: 0) {
                ForEach(Array(WizardStep.allCases.enumerated()), id: \.element) { index, step in
                    if step != .creating && step != .complete {
                        StepIndicator(
                            step: step,
                            isActive: step == currentStep,
                            isCompleted: step.rawValue < currentStep.rawValue
                        )
                        
                        if step.rawValue < WizardStep.confirm.rawValue {
                            Rectangle()
                                .fill(step.rawValue < currentStep.rawValue ? Color.accentColor : Color.secondary.opacity(0.3))
                                .frame(height: 2)
                                .frame(maxWidth: 40)
                        }
                    }
                }
            }
        }
        .padding()
    }
}

/// Single step indicator
struct StepIndicator: View {
    let step: WizardStep
    let isActive: Bool
    let isCompleted: Bool
    
    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(isCompleted ? Color.accentColor : (isActive ? Color.accentColor : Color.secondary.opacity(0.3)))
                    .frame(width: 28, height: 28)
                
                if isCompleted {
                    Image(systemName: "checkmark")
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                } else {
                    Text("\(step.rawValue + 1)")
                        .font(.caption.bold())
                        .foregroundStyle(isActive ? .white : .secondary)
                }
            }
            
            Text(step.title)
                .font(.caption2)
                .foregroundStyle(isActive ? .primary : .secondary)
        }
    }
}

/// Step 1: Select ISOs
struct SelectISOsStepView: View {
    @Binding var selectedISOs: [ISOFile]
    let availableISOs: [ISOFile]
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Select ISOs to include on the bootable USB:")
                .font(.subheadline)
            
            if availableISOs.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "opticaldisc")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("No ISOs in library")
                        .foregroundStyle(.secondary)
                    Text("Add ISOs to your library first from the ISO Library tab")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(availableISOs) { iso in
                            ISOSelectionRow(
                                iso: iso,
                                isSelected: selectedISOs.contains(where: { $0.id == iso.id })
                            ) { isSelected in
                                if isSelected {
                                    selectedISOs.append(iso)
                                } else {
                                    selectedISOs.removeAll { $0.id == iso.id }
                                }
                            }
                        }
                    }
                }
            }
            
            if !selectedISOs.isEmpty {
                HStack {
                    Text("\(selectedISOs.count) ISO(s) selected")
                    Spacer()
                    Text(totalSizeString)
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                .padding(.top, 8)
            }
        }
        .padding()
    }
    
    var totalSizeString: String {
        let total = selectedISOs.reduce(0) { $0 + $1.size }
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }
}

/// Row for ISO selection
struct ISOSelectionRow: View {
    let iso: ISOFile
    let isSelected: Bool
    let onToggle: (Bool) -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            Toggle("", isOn: Binding(
                get: { isSelected },
                set: { onToggle($0) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            
            DistroIconView(distro: iso.distroType, size: 24)
            
            VStack(alignment: .leading) {
                Text(iso.name)
                    .fontWeight(.medium)
                Text(iso.distroType.displayName)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            
            Spacer()
            
            Text(iso.formattedSize)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? Color.accentColor.opacity(0.1) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.2))
        )
    }
}

/// Step 2: Configure options
struct ConfigureStepView: View {
    @Binding var config: BootCraftConfiguration
    @Binding var wipeDrive: Bool
    let isBootCraftReady: Bool
    
    var body: some View {
        Form {
            if isBootCraftReady {
                Section("Installation Mode") {
                    Toggle("Erase and Recreate Drive (Format)", isOn: $wipeDrive)
                        .tint(.red)
                    
                    if !wipeDrive {
                        Label("Update Mode: ISOs will be added to existing drive.", systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Label("Warning: All data on drive will be lost.", systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }
            
            Section("Volume Settings") {
                TextField("Volume Label", text: $config.volumeLabel)
                    .textFieldStyle(.roundedBorder)
                    .disabled(!wipeDrive) // Disable label editing if not formatting
            }
            
            Section("Boot Menu") {
                Stepper("Timeout: \(config.bootMenuTimeout)s", value: $config.bootMenuTimeout, in: 0...120)
                
                Toggle("Show countdown", isOn: $config.showCountdown)
                
                Picker("Resolution", selection: $config.resolution) {
                    ForEach(GRUBResolution.allCases, id: \.self) { res in
                        Text(res.displayName).tag(res)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }
}

/// Step 3: Confirmation
struct ConfirmStepView: View {
    let device: USBDevice
    let selectedISOs: [ISOFile]
    let config: BootCraftConfiguration
    let wipeDrive: Bool
    
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Warning or Info
            HStack(spacing: 12) {
                Image(systemName: wipeDrive ? "exclamationmark.triangle.fill" : "info.circle.fill")
                    .font(.title)
                    .foregroundStyle(wipeDrive ? .yellow : .blue)
                
                VStack(alignment: .leading) {
                    Text(wipeDrive ? "Warning: All data will be erased" : "Updating Existing Drive")
                        .font(.headline)
                    Text(wipeDrive ? 
                         "The USB drive will be completely formatted. Make sure you have backed up any important files." :
                         "New ISOs will be added to the existing installation. Existing data will be preserved."
                    )
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .padding()
            .background(
                (wipeDrive ? Color.yellow : Color.blue).opacity(0.1), 
                in: RoundedRectangle(cornerRadius: 12)
            )
            
            // Summary
            VStack(alignment: .leading, spacing: 12) {
                SummaryRow(label: "Target Device", value: device.displayName)
                SummaryRow(label: "Volume Label", value: config.volumeLabel)
                SummaryRow(label: "ISOs to Copy", value: "\(selectedISOs.count)")
                SummaryRow(label: "Total Size", value: totalSizeString)
            }
            
            Spacer()
        }
        .padding()
    }
    
    var totalSizeString: String {
        let total = selectedISOs.reduce(0) { $0 + $1.size }
        return ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
    }
}

struct SummaryRow: View {
    let label: String
    let value: String
    
    var body: some View {
        HStack {
            Text(label)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .fontWeight(.medium)
        }
    }
}

/// Step 4: Creating
struct CreatingStepView: View {
    let state: USBCreationState
    let progress: Double
    
    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            
            if case .failed(let error) = state {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.red)
                
                Text("Creation Failed")
                    .font(.title2)
                    .fontWeight(.bold)
                
                Text(error)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                ProgressView(value: progress) {
                    Text(state.description)
                }
                .progressViewStyle(.linear)
                .frame(maxWidth: 400)
                
                Text("\(Int(progress * 100))%")
                    .font(.title)
                    .fontWeight(.bold)
                    .foregroundStyle(.secondary)
            }
            
            Spacer()
        }
        .padding()
    }
}

/// Step 5: Complete
struct CompleteStepView: View {
    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green)
            
            Text("USB Drive Ready!")
                .font(.title)
                .fontWeight(.bold)
            
            Text("Your bootable USB drive has been created successfully.\nYou can now boot from it on any compatible computer.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            
            Spacer()
        }
        .padding()
    }
}

/// Footer with navigation buttons
struct WizardFooterView: View {
    @Binding var currentStep: WizardStep
    let canProgress: Bool
    let isCreating: Bool
    let onBack: () -> Void
    let onNext: () -> Void
    let onCancel: () -> Void
    
    var body: some View {
        HStack {
            if currentStep != .complete && currentStep != .creating {
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.escape)
            }
            
            Spacer()
            
            if currentStep != .selectISOs && currentStep != .creating && currentStep != .complete {
                Button("Back", action: onBack)
            }
            
            if currentStep == .complete {
                Button("Done", action: onNext)
                    .keyboardShortcut(.return)
                    .buttonStyle(.borderedProminent)
            } else if currentStep != .creating {
                Button(currentStep == .confirm ? "Create USB" : "Next", action: onNext)
                    .keyboardShortcut(.return)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canProgress)
            }
        }
        .padding()
    }
}

#Preview {
    CreateUSBWizard(device: USBDevice(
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
