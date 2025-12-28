import SwiftUI

/// View showing the list of ISOs currently installed on the USB device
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
                EmptyISOStateView()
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

private struct EmptyISOStateView: View {
    var body: some View {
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
    }
}

struct ISORowView: View {
    let iso: ISOFile
    let onDelete: () -> Void
    @EnvironmentObject private var appState: AppState
    @State private var showingPersistenceSheet = false
    @State private var persistenceSizeMB: Double = 4096
    @State private var hasPersistence = false
    @State private var isCreatingPersistence = false
    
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
                    
                    if hasPersistence {
                        PersistenceBadge()
                    }
                }
            }
            
            Spacer()
            
            if iso.distroType.supportsPersistence && !hasPersistence {
                Button {
                    showingPersistenceSheet = true
                } label: {
                    Label("Add Persistence", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isCreatingPersistence)
            }
            
            if isCreatingPersistence {
                ProgressView().controlSize(.small)
            }
            
            Button(action: onDelete) {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.red)
        }
        .padding()
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .onAppear { checkPersistence() }
        .sheet(isPresented: $showingPersistenceSheet) {
            PersistenceCreationSheet(
                iso: iso,
                sizeMB: $persistenceSizeMB,
                onCreate: { createPersistence() },
                isCreating: isCreatingPersistence
            )
        }
    }
    
    private func checkPersistence() {
        guard let device = appState.selectedDevice,
              let mountPoint = device.mountPoints.first(where: { $0.volumeName.contains("BOOTCRAFT") }) else {
            return
        }
        hasPersistence = appState.persistenceService.persistenceExists(
            for: iso,
            at: URL(fileURLWithPath: mountPoint.path)
        )
    }
    
    private func createPersistence() {
        guard let device = appState.selectedDevice,
              let mountPoint = device.mountPoints.first(where: { $0.volumeName.contains("BOOTCRAFT") }) else {
            return
        }
        
        isCreatingPersistence = true
        showingPersistenceSheet = false
        
        Task {
            do {
                try await appState.persistenceService.createPersistenceFile(
                    for: iso,
                    at: URL(fileURLWithPath: mountPoint.path),
                    sizeMB: Int(persistenceSizeMB)
                )
                hasPersistence = true
                appState.log("Persistence created for \(iso.name)!", type: .success)
                try await appState.grubService.updateGRUBConfig(
                    for: URL(fileURLWithPath: mountPoint.path),
                    config: BootCraftConfiguration()
                )
            } catch {
                appState.log("Failed to create persistence: \(error.localizedDescription)", type: .error)
            }
            isCreatingPersistence = false
        }
    }
}

private struct PersistenceBadge: View {
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "arrow.triangle.2.circlepath")
            Text("Persistent")
        }
        .font(.caption)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(.green.opacity(0.2), in: Capsule())
        .foregroundStyle(.green)
    }
}
