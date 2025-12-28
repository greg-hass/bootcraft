import SwiftUI

/// Device header with icon and storage info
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
                
                // USB Space indicator
                if device.isBootCraftFormatted, let mountPoint = device.mountPoints.first(where: { $0.volumeName.contains("BOOTCRAFT") }) {
                    USBSpaceIndicator(path: mountPoint.path)
                        .padding(.top, 4)
                }
            }
            
            Spacer()
        }
    }
}

/// Visual indicator for USB storage space usage
struct USBSpaceIndicator: View {
    let path: String
    @State private var usedSpace: Int64 = 0
    @State private var totalSpace: Int64 = 0
    
    var freeSpace: Int64 { totalSpace - usedSpace }
    var usedPercentage: Double { 
        totalSpace > 0 ? Double(usedSpace) / Double(totalSpace) : 0 
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(.quaternary)
                    
                    RoundedRectangle(cornerRadius: 4)
                        .fill(usedPercentage > 0.9 ? .red : usedPercentage > 0.75 ? .orange : .blue)
                        .frame(width: geometry.size.width * usedPercentage)
                }
            }
            .frame(height: 8)
            
            HStack {
                Text("\(formatBytes(usedSpace)) used")
                    .foregroundStyle(.primary)
                Spacer()
                Text("\(formatBytes(freeSpace)) free of \(formatBytes(totalSpace))")
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
        }
        .frame(maxWidth: 300)
        .onAppear { refreshSpace() }
        .onReceive(NotificationCenter.default.publisher(for: NSWorkspace.didMountNotification)) { _ in
            refreshSpace()
        }
        .onReceive(NotificationCenter.default.publisher(for: .init("isoOperationCompleted"))) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                refreshSpace()
            }
        }
    }
    
    private func refreshSpace() {
        let url = URL(fileURLWithPath: path)
        if let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]) {
            totalSpace = Int64(values.volumeTotalCapacity ?? 0)
            let available = Int64(values.volumeAvailableCapacity ?? 0)
            usedSpace = totalSpace - available
        }
    }
    
    private func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
