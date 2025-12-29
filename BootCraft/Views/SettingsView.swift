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
        Form {
            Section {
                HStack(spacing: 12) {
                    // App Icon with proper clipping to remove white corners
                    if let appIcon = NSImage(named: "AppIcon") {
                        Image(nsImage: appIcon)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    } else {
                        Image(systemName: "externaldrive.fill.badge.plus")
                            .font(.system(size: 32))
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 48, height: 48)
                    }
                    
                    VStack(alignment: .leading, spacing: 2) {
                        Text("BootCraft")
                            .font(.title2)
                            .fontWeight(.semibold)
                        Text("Version 1.0")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    
                    Spacer()
                }
            }
            
            Section("About") {
                Text("Multi-boot USB creator for macOS")
                    .foregroundStyle(.secondary)
                
                LabeledContent("Developer", value: "BootCraft Team")
                LabeledContent("Website", value: "github.com/bootcraft")
            }
            
            Section {
                NavigationLink(destination: AcknowledgementsView()) {
                    Text("Acknowledgements")
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Acknowledgements view
struct AcknowledgementsView: View {
    var body: some View {
        Form {
            Section("Open Source Libraries") {
                VStack(alignment: .leading, spacing: 4) {
                    Text("GRUB Bootloader")
                        .fontWeight(.medium)
                    Text("GNU General Public License v3")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("7-Zip / p7zip")
                        .fontWeight(.medium)
                    Text("LGPL License")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("e2fsprogs")
                        .fontWeight(.medium)
                    Text("GNU General Public License")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            
            Section("Distribution Logos") {
                Text("All distribution logos are trademarks of their respective owners and are used for identification purposes only.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Acknowledgements")
    }
}

#Preview {
    SettingsView()
        .environmentObject(AppState())
}
