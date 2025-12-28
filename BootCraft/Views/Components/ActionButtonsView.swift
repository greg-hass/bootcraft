import SwiftUI

/// Action buttons for USB device operations (Format, Add ISO, Eject)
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
                    
                    Button(role: .destructive) {
                        showingFormatConfirmation = true
                    } label: {
                        if isFormatting {
                            HStack {
                                ProgressView().controlSize(.small)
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
                            ProgressView().controlSize(.small)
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
            let isosPath = URL(fileURLWithPath: mountPoint).appendingPathComponent(BootCraftConfiguration.isoDirectoryName)
            NSWorkspace.shared.open(FileManager.default.fileExists(atPath: isosPath.path) ? isosPath : URL(fileURLWithPath: mountPoint))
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
