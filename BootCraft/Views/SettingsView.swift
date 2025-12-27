import SwiftUI

/// App settings view
struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @AppStorage("defaultVolumeLabel") private var defaultVolumeLabel = "BOOTCRAFT"
    @AppStorage("defaultTimeout") private var defaultTimeout = 30
    @AppStorage("autoRefreshDevices") private var autoRefreshDevices = true
    @AppStorage("showAdvancedOptions") private var showAdvancedOptions = false
    
    var body: some View {
        TabView {
            GeneralSettingsTab(
                defaultVolumeLabel: $defaultVolumeLabel,
                defaultTimeout: $defaultTimeout,
                autoRefreshDevices: $autoRefreshDevices
            )
            .tabItem {
                Label("General", systemImage: "gear")
            }
            
            AdvancedSettingsTab(
                showAdvancedOptions: $showAdvancedOptions
            )
            .tabItem {
                Label("Advanced", systemImage: "wrench.and.screwdriver")
            }
            
            AboutTab()
                .tabItem {
                    Label("About", systemImage: "info.circle")
                }
        }
        .frame(width: 450, height: 300)
        .padding()
    }
}

/// General settings
struct GeneralSettingsTab: View {
    @Binding var defaultVolumeLabel: String
    @Binding var defaultTimeout: Int
    @Binding var autoRefreshDevices: Bool
    
    var body: some View {
        Form {
            Section("USB Creation Defaults") {
                TextField("Default Volume Label", text: $defaultVolumeLabel)
                    .textFieldStyle(.roundedBorder)
                
                Stepper("Boot Menu Timeout: \(defaultTimeout)s", value: $defaultTimeout, in: 0...120)
            }
            
            Section("Device Monitoring") {
                Toggle("Auto-refresh connected devices", isOn: $autoRefreshDevices)
            }
        }
        .formStyle(.grouped)
    }
}

/// Advanced settings
struct AdvancedSettingsTab: View {
    @Binding var showAdvancedOptions: Bool
    
    var body: some View {
        Form {
            Section("Developer Options") {
                Toggle("Show advanced options in wizard", isOn: $showAdvancedOptions)
            }
            
            Section("GRUB") {
                Button("Reinstall GRUB files...") {
                    // TODO: Implement GRUB reinstallation
                }
                
                Button("Edit GRUB theme...") {
                    // TODO: Open theme editor
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// About tab
struct AboutTab: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "externaldrive.fill.badge.plus")
                .font(.system(size: 64))
                .foregroundStyle(Color.accentColor)
            
            Text("BootCraft")
                .font(.title)
                .fontWeight(.bold)
            
            Text("Version 1.0.0")
                .foregroundStyle(.secondary)
            
            Text("Multi-boot USB creator for macOS")
                .foregroundStyle(.secondary)
            
            Spacer()
            
            Text("© 2024 BootCraft")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding()
    }
}

#Preview {
    SettingsView()
        .environmentObject(AppState())
}
