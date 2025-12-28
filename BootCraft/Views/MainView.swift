import SwiftUI

/// Main application view with sidebar navigation
struct MainView: View {
    @EnvironmentObject private var appState: AppState
    @State private var selectedTab: SidebarTab = .devices
    @State private var showingCreateSheet = false
    @State private var showingSettings = false
    
    var body: some View {
        NavigationSplitView {
            SidebarView(selectedTab: $selectedTab)
                .navigationSplitViewColumnWidth(min: 220, ideal: 250, max: 300)
                .disabled(appState.isFormatting)
        } detail: {
            switch selectedTab {
            case .devices:
                if let device = appState.selectedDevice {
                    USBDeviceDetailView(device: device)
                } else {
                    EmptyDeviceView()
                }
            case .isoLibrary:
                ISOLibraryView()
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button(action: { Task { await appState.refreshDevices() } }) {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .help("Refresh USB devices (⌘R)")
                .disabled(appState.isFormatting)
                .keyboardShortcut("r", modifiers: .command)

                Button(action: { showingCreateSheet = true }) {
                    Label("Create USB", systemImage: "externaldrive.badge.plus")
                }
                .help("Create bootable USB (⌘N)")
                .disabled(appState.selectedDevice == nil || appState.isFormatting)
                .keyboardShortcut("n", modifiers: .command)
            }
        }
        .sheet(isPresented: $showingCreateSheet) {
            if let device = appState.selectedDevice {
                CreateUSBWizard(device: device)
                    .environmentObject(appState)
            }
        }
        .frame(minWidth: 800, minHeight: 500)
        // Keyboard shortcut for eject
        .onReceive(NotificationCenter.default.publisher(for: .init("ejectDevice"))) { _ in
            ejectSelectedDevice()
        }
    }
    
    private func ejectSelectedDevice() {
        guard let device = appState.selectedDevice else { return }
        Task {
            do {
                try await appState.diskService.ejectDevice(device)
                appState.log("Ejected \(device.displayName)", type: .success)
            } catch {
                appState.log("Eject failed: \(error.localizedDescription)", type: .error)
            }
        }
    }
}

/// Sidebar tab options
enum SidebarTab: String, CaseIterable {
    case devices = "USB Devices"
    case isoLibrary = "ISO Library"
    
    var icon: String {
        switch self {
        case .devices: return "externaldrive"
        case .isoLibrary: return "opticaldisc"
        }
    }
}

/// Sidebar with device list and navigation
struct SidebarView: View {
    @EnvironmentObject private var appState: AppState
    @Binding var selectedTab: SidebarTab
    
    var body: some View {
        List(selection: $selectedTab) {
            Section("Navigation") {
                ForEach(SidebarTab.allCases, id: \.self) { tab in
                    Label(tab.rawValue, systemImage: tab.icon)
                        .tag(tab)
                }
            }
            
            Section("Connected Devices") {
                if appState.connectedDevices.isEmpty {
                    Text("No USB devices connected")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                } else {
                    ForEach(appState.connectedDevices) { device in
                        USBDeviceRow(device: device)
                            .tag(device)
                            .onTapGesture {
                                appState.selectedDevice = device
                                selectedTab = .devices
                            }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("BootCraft")
        .onAppear {
            Task {
                await appState.refreshDevices()
            }
        }
    }
}

/// Row displaying a single USB device in the sidebar
struct USBDeviceRow: View {
    let device: USBDevice
    @EnvironmentObject private var appState: AppState
    
    var isSelected: Bool {
        appState.selectedDevice?.id == device.id
    }
    
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: device.isBootCraftFormatted ? "externaldrive.fill.badge.checkmark" : "externaldrive")
                .font(.title2)
                .foregroundStyle(device.isBootCraftFormatted ? .green : .primary)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(device.displayName)
                        .font(.headline)
                        .lineLimit(1)

                    if device.hasUnreadableFilesystems {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .help("Contains unsupported filesystem")
                    }
                }

                Text(device.formattedSize)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .background(isSelected ? Color.accentColor.opacity(0.1) : Color.clear)
        .cornerRadius(6)
    }
}

/// Empty state when no device is selected
struct EmptyDeviceView: View {
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "externaldrive.badge.questionmark")
                .font(.system(size: 64))
                .foregroundStyle(.secondary)
            
            Text("No USB Device Selected")
                .font(.title2)
                .fontWeight(.semibold)
            
            Text("Connect a USB drive and select it from the sidebar\nto view details or create a bootable drive.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
        }
        .padding()
    }
}

#Preview {
    MainView()
        .environmentObject(AppState())
}
