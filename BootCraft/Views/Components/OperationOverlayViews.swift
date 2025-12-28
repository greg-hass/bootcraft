import SwiftUI

/// Sheet for creating persistence storage for a live ISO
struct PersistenceCreationSheet: View {
    let iso: ISOFile
    @Binding var sizeMB: Double
    let onCreate: () -> Void
    let isCreating: Bool
    @Environment(\.dismiss) private var dismiss
    
    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: Int64(sizeMB) * 1024 * 1024, countStyle: .file)
    }
    
    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.title)
                    .foregroundStyle(.green)
                
                VStack(alignment: .leading) {
                    Text("Create Persistence")
                        .font(.headline)
                    Text("For \(iso.name)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            
            Divider()
            
            Text("Persistence allows you to save files and settings between reboots. Changes you make in the live session will be preserved.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Storage Size")
                        .font(.headline)
                    Spacer()
                    Text(formattedSize)
                        .font(.headline)
                        .monospacedDigit()
                }
                
                Slider(value: $sizeMB, in: 512...16384, step: 512)
                
                HStack {
                    Text("512 MB").font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text("16 GB").font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding()
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
            
            HStack {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
                Text("Creating persistence may take several minutes for large sizes.")
                    .font(.caption)
            }
            
            Spacer()
            
            HStack {
                Button("Cancel") { dismiss() }.buttonStyle(.bordered)
                Spacer()
                Button("Create Persistence") { onCreate() }
                    .buttonStyle(.borderedProminent)
                    .disabled(isCreating)
            }
        }
        .padding()
        .frame(width: 400, height: 400)
    }
}

/// Visual progress indicator for the ISO extraction process
struct ExtractionProgressView: View {
    @EnvironmentObject private var appState: AppState
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "arrow.down.doc").foregroundStyle(.blue)
                Text("Extracting ISO Files...").font(.headline)
                Spacer()
                Text("\(Int(appState.extractionProgress * 100))%")
                    .font(.headline)
                    .monospacedDigit()
            }
            
            ProgressView(value: appState.extractionProgress)
                .progressViewStyle(.linear)
                .tint(.blue)
            
            Text(appState.extractionStep)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(.blue.opacity(0.1)))
    }
}

/// Overlay shown when dragging ISO files over the device detail view
struct DropTargetOverlay: View {
    var body: some View {
        ZStack {
            Color.accentColor.opacity(0.15).ignoresSafeArea()
            
            VStack(spacing: 16) {
                ZStack {
                    Circle().fill(.blue.opacity(0.2)).frame(width: 100, height: 100)
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.blue)
                }
                
                Text("Drop ISO files here")
                    .font(.title2)
                    .fontWeight(.semibold)
                
                Text("They will be copied and extracted automatically")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(40)
            .background(RoundedRectangle(cornerRadius: 20).fill(.regularMaterial).shadow(radius: 20))
        }
    }
}
