import SwiftUI
import UniformTypeIdentifiers

/// View for managing the ISO file library
struct ISOLibraryView: View {
    @EnvironmentObject private var appState: AppState
    @State private var searchText = ""
    @State private var showingFilePicker = false
    @State private var showingDownloadView = false
    @State private var isDropTargeted = false
    @State private var sortOrder: ISOSortOrder = .name
    
    var filteredISOs: [ISOFile] {
        var isos = appState.isoLibrary
        
        // Filter by search
        if !searchText.isEmpty {
            isos = isos.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
        }
        
        // Sort
        switch sortOrder {
        case .name:
            isos.sort { $0.name < $1.name }
        case .size:
            isos.sort { $0.size > $1.size }
        case .distro:
            isos.sort { $0.distroType.displayName < $1.distroType.displayName }
        }
        
        return isos
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Toolbar
            HStack {
                // Search
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search ISOs...", text: $searchText)
                        .textFieldStyle(.plain)
                }
                .padding(8)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                .frame(maxWidth: 300)
                
                Spacer()
                
                // Sort picker
                Picker("Sort by", selection: $sortOrder) {
                    ForEach(ISOSortOrder.allCases, id: \.self) { order in
                        Text(order.rawValue).tag(order)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
                
                // Download button
                Button {
                    showingDownloadView = true
                } label: {
                    Label("Download", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.bordered)
                
                // Add button
                Button {
                    showingFilePicker = true
                } label: {
                    Label("Add ISOs", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
            
            Divider()
            
            // ISO Grid
            if appState.isoLibrary.isEmpty {
                EmptyISOLibraryView(showingFilePicker: $showingFilePicker)
            } else if filteredISOs.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary)
                    Text("No ISOs match '\(searchText)'")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ISOGridView(isos: filteredISOs)
            }
        }
        .navigationTitle("ISO Library")
        .fileImporter(
            isPresented: $showingFilePicker,
            allowedContentTypes: [UTType(filenameExtension: "iso")!],
            allowsMultipleSelection: true
        ) { result in
            handleFileImport(result)
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers)
        }
        .overlay {
            if isDropTargeted {
                DropOverlayView()
            }
        }
        .sheet(isPresented: $showingDownloadView) {
            DistroDownloadView()
                .environmentObject(appState)
        }
    }
    
    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            addISOs(from: urls)
        case .failure(let error):
            appState.errorMessage = error.localizedDescription
        }
    }
    
    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            let _ = provider.loadObject(ofClass: URL.self) { url, error in
                if let url = url {
                    DispatchQueue.main.async {
                        addISOs(from: [url])
                    }
                }
            }
        }
        return true
    }
    
    private func addISOs(from urls: [URL]) {
        for url in urls {
            // Start accessing security-scoped resource
            guard url.startAccessingSecurityScopedResource() else { continue }
            defer { url.stopAccessingSecurityScopedResource() }
            
            if let iso = try? ISOFile(url: url) {
                // Add if not already in library
                if !appState.isoLibrary.contains(where: { $0.url == url }) {
                    appState.isoLibrary.append(iso)
                }
            }
        }
    }
}

/// Sort options for ISO library
enum ISOSortOrder: String, CaseIterable {
    case name = "Name"
    case size = "Size"
    case distro = "Distro"
}

/// Empty state for ISO library
struct EmptyISOLibraryView: View {
    @Binding var showingFilePicker: Bool
    
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "opticaldisc")
                .font(.system(size: 64))
                .foregroundStyle(.secondary)
            
            Text("No ISOs in Library")
                .font(.title2)
                .fontWeight(.semibold)
            
            Text("Add Linux ISO files to your library to include them\nwhen creating bootable USB drives.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            
            Button {
                showingFilePicker = true
            } label: {
                Label("Add ISOs", systemImage: "plus.circle.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            
            Text("or drag and drop ISO files here")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Grid view for displaying ISOs
struct ISOGridView: View {
    let isos: [ISOFile]
    @EnvironmentObject private var appState: AppState
    
    let columns = [
        GridItem(.adaptive(minimum: 200, maximum: 280), spacing: 16)
    ]
    
    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(isos) { iso in
                    ISOCardView(iso: binding(for: iso))
                }
            }
            .padding()
        }
    }
    
    private func binding(for iso: ISOFile) -> Binding<ISOFile> {
        guard let index = appState.isoLibrary.firstIndex(where: { $0.id == iso.id }) else {
            return .constant(iso)
        }
        return $appState.isoLibrary[index]
    }
}

/// Card view for a single ISO in the grid
struct ISOCardView: View {
    @Binding var iso: ISOFile
    @EnvironmentObject private var appState: AppState
    @State private var isHovering = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Icon
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(distroColor.opacity(0.15))
                    .frame(width: 50, height: 50)

                DistroIconView(distro: iso.distroType, size: 32)
            }
            
            // Name
            Text(iso.name)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.middle)
            
            // Distro badge and size
            HStack {
                Text(iso.distroType.displayName)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(distroColor.opacity(0.2), in: Capsule())
                    .foregroundStyle(distroColor)
                
                Spacer()
                
                Text(iso.formattedSize)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(.background)
                .shadow(color: .black.opacity(isHovering ? 0.15 : 0.05), radius: isHovering ? 8 : 4)
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
        .contextMenu {
            Button("Show in Finder") {
                NSWorkspace.shared.selectFile(iso.url.path, inFileViewerRootedAtPath: "")
            }
            
            Button("Remove from Library", role: .destructive) {
                appState.isoLibrary.removeAll { $0.id == iso.id }
            }
        }
    }
    
    var distroColor: Color {
        switch iso.distroType {
        case .ubuntu: return .orange
        case .debian: return .red
        case .fedora: return .blue
        case .archlinux: return .cyan
        case .linuxMint: return .green
        case .manjaro: return .green
        case .opensuse: return .green
        case .centos: return .purple
        case .kali: return .blue
        case .pop_os: return .teal
        case .elementary: return .blue
        case .zorin: return .blue
        case .endeavouros: return .purple
        case .cachyos: return .teal
        case .unknown: return .gray
        }
    }
}

/// Overlay shown when dragging files over the view
struct DropOverlayView: View {
    var body: some View {
        ZStack {
            Color.accentColor.opacity(0.1)
            
            VStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(Color.accentColor)
                
                Text("Drop ISO files here")
                    .font(.headline)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Distro Icon View
struct DistroIconView: View {
    let distro: LinuxDistro
    var size: CGFloat = 32

    var body: some View {
        Group {
            if let iconName = distro.iconName {
                Image(iconName)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                fallbackIcon
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    var fallbackIcon: some View {
        Image(systemName: "opticaldisc")
            .resizable()
            .aspectRatio(contentMode: .fit)
            .foregroundStyle(.orange)
    }
}

#Preview {
    ISOLibraryView()
        .environmentObject(AppState())
}
