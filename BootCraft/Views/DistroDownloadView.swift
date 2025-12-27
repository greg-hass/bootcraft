import SwiftUI

/// View for browsing and downloading Linux distributions
struct DistroDownloadView: View {
    @EnvironmentObject private var appState: AppState
    @StateObject private var downloadService = DownloadService()
    @State private var searchText = ""
    @State private var selectedDistroType: LinuxDistro?
    @State private var downloadLocation: URL? = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
    @State private var showingLocationPicker = false
    @Environment(\.dismiss) private var dismiss
    
    var filteredDistros: [DownloadableDistro] {
        var distros = DistroCatalog.allDistros
        
        if let type = selectedDistroType {
            distros = distros.filter { $0.distroType == type }
        }
        
        if !searchText.isEmpty {
            distros = distros.filter {
                $0.displayName.localizedCaseInsensitiveContains(searchText) ||
                $0.distroType.displayName.localizedCaseInsensitiveContains(searchText)
            }
        }
        
        return distros
    }
    
    var distroTypes: [LinuxDistro] {
        Array(Set(DistroCatalog.allDistros.map { $0.distroType })).sorted { $0.displayName < $1.displayName }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Download Linux ISOs")
                    .font(.title2)
                    .fontWeight(.bold)
                
                Spacer()
                
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.escape)
            }
            .padding()
            
            Divider()
            
            // Filters
            HStack(spacing: 12) {
                // Search
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search distros...", text: $searchText)
                        .textFieldStyle(.plain)
                }
                .padding(8)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                
                // Distro type filter
                Picker("Distro", selection: $selectedDistroType) {
                    Text("All Distros").tag(nil as LinuxDistro?)
                    Divider()
                    ForEach(distroTypes, id: \.self) { type in
                        Text(type.displayName).tag(type as LinuxDistro?)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 150)
            }
            .padding()
            
            // Download Location
            HStack(spacing: 8) {
                Label("Save to:", systemImage: "folder")
                    .foregroundStyle(.secondary)
                
                Text(downloadLocation?.path ?? "Downloads")
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.primary)
                    .help(downloadLocation?.path ?? "Downloads folder")
                
                Spacer()
                
                Button("Change...") {
                    showingLocationPicker = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
            
            Divider()
            
            // Active downloads
            if !downloadService.activeDownloads.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Active Downloads")
                        .font(.headline)
                        .padding(.horizontal)
                        .padding(.top, 8)
                    
                    ForEach(Array(downloadService.activeDownloads.values)) { task in
                        ActiveDownloadRow(task: task) {
                            downloadService.cancelDownload(task.id)
                        }
                    }
                    .padding(.horizontal)
                }
                
                Divider()
                    .padding(.top, 8)
            }
            
            // Distro list
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(filteredDistros) { distro in
                        DistroDownloadRow(distro: distro, downloadService: downloadService, downloadLocation: downloadLocation)
                    }
                }
                .padding()
            }
        }
        .frame(minWidth: 600, minHeight: 500)
        .fileImporter(
            isPresented: $showingLocationPicker,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            if case .success(let urls) = result, let url = urls.first {
                downloadLocation = url
            }
        }
    }
}

/// Row displaying a single distro for download
struct DistroDownloadRow: View {
    let distro: DownloadableDistro
    @ObservedObject var downloadService: DownloadService
    let downloadLocation: URL?
    @State private var isDownloading = false
    @EnvironmentObject private var appState: AppState

    var isAlreadyDownloading: Bool {
        downloadService.activeDownloads.values.contains { $0.distro.downloadURL == distro.downloadURL }
    }

    var isDownloaded: Bool {
        // Check if ISO is in the library by matching filename
        let filename = distro.downloadURL.lastPathComponent
        return appState.isoLibrary.contains { iso in
            iso.url.lastPathComponent == filename
        }
    }
    
    var body: some View {
        HStack(spacing: 16) {
            // Distro icon
            ZStack {
                Circle()
                    .fill(distro.distroType.color.opacity(0.15))
                    .frame(width: 50, height: 50)
                
                DistroIconView(distro: distro.distroType, size: 32)
            }
            
            // Info
            VStack(alignment: .leading, spacing: 4) {
                Text(distro.displayName)
                    .font(.headline)
                
                HStack(spacing: 8) {
                    Text(distro.architecture)
                        .font(.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.secondary.opacity(0.2), in: Capsule())
                    
                    Text(distro.formattedSize)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            
            Spacer()
            
            // Download button
            Button {
                startDownload()
            } label: {
                if isAlreadyDownloading {
                    Label("Downloading", systemImage: "arrow.down.circle")
                } else if isDownloaded {
                    Label("Downloaded", systemImage: "checkmark.circle.fill")
                } else {
                    Label("Download", systemImage: "arrow.down.circle.fill")
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(isDownloaded ? .green : .accentColor)
            .disabled(isAlreadyDownloading || isDownloaded)
        }
        .padding()
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
    }
    
    private func startDownload() {
        do {
            let downloadDir: URL
            if let loc = downloadLocation {
                downloadDir = loc
            } else {
                downloadDir = try DownloadService.ensureDownloadDirectory()
            }
            _ = downloadService.downloadDistro(distro, to: downloadDir)
        } catch {
            print("Failed to start download: \(error)")
        }
    }
}

/// Row showing an active download
struct ActiveDownloadRow: View {
    let task: DownloadService.DownloadTask
    let onCancel: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            // Progress indicator
            ZStack {
                Circle()
                    .stroke(.secondary.opacity(0.3), lineWidth: 3)
                    .frame(width: 40, height: 40)
                
                Circle()
                    .trim(from: 0, to: task.progress)
                    .stroke(statusColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .frame(width: 40, height: 40)
                    .rotationEffect(.degrees(-90))
                
                if task.status == .downloading {
                    Text("\(Int(task.progress * 100))%")
                        .font(.system(size: 10, weight: .bold))
                } else {
                    Image(systemName: statusIcon)
                        .font(.caption)
                        .foregroundStyle(statusColor)
                }
            }
            
            // Info
            VStack(alignment: .leading, spacing: 2) {
                Text(task.distro.displayName)
                    .font(.subheadline)
                    .fontWeight(.medium)
                
                Text(task.formattedProgress)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            
            Spacer()
            
            // Status / Cancel
            if task.status == .downloading {
                Button(action: onCancel) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            } else {
                Text(task.status.rawValue)
                    .font(.caption)
                    .foregroundStyle(statusColor)
            }
        }
        .padding(8)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }
    
    var statusColor: Color {
        switch task.status {
        case .pending: return .secondary
        case .downloading: return .blue
        case .completed: return .green
        case .failed: return .red
        case .cancelled: return .orange
        }
    }
    
    var statusIcon: String {
        switch task.status {
        case .pending: return "clock"
        case .downloading: return "arrow.down"
        case .completed: return "checkmark"
        case .failed: return "exclamationmark.triangle"
        case .cancelled: return "xmark"
        }
    }
}

// MARK: - LinuxDistro Color Extension

extension LinuxDistro {
    var color: Color {
        switch self {
        case .ubuntu: return .orange
        case .debian: return .red
        case .fedora: return .blue
        case .archlinux: return .cyan
        case .linuxMint: return .green
        case .manjaro: return .teal
        case .opensuse: return .green
        case .centos: return .purple
        case .kali: return .blue
        case .pop_os: return .cyan
        case .elementary: return .pink
        case .zorin: return .blue
        case .endeavouros: return .purple
        case .cachyos: return .teal
        case .unknown: return .gray
        }
    }
}

#Preview {
    DistroDownloadView()
        .environmentObject(AppState())
}
