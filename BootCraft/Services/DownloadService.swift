import Foundation

/// Service for downloading ISO files
class DownloadService: NSObject, ObservableObject {
    @Published var activeDownloads: [UUID: DownloadTask] = [:]
    
    private var urlSession: URLSession!
    private var downloadTasks: [URLSessionDownloadTask: UUID] = [:]
    
    override init() {
        super.init()
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForResource = 86400 // 24 hours for large files
        urlSession = URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }
    
    /// Represents an active download
    struct DownloadTask: Identifiable {
        let id: UUID
        let distro: DownloadableDistro
        let destinationURL: URL
        var progress: Double = 0
        var bytesDownloaded: Int64 = 0
        var totalBytes: Int64 = 0
        var status: DownloadStatus = .pending
        var error: String?
        
        var formattedProgress: String {
            let downloaded = ByteCountFormatter.string(fromByteCount: bytesDownloaded, countStyle: .file)
            let total = ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
            return "\(downloaded) / \(total)"
        }
    }
    
    enum DownloadStatus: String {
        case pending = "Pending"
        case downloading = "Downloading"
        case completed = "Completed"
        case failed = "Failed"
        case cancelled = "Cancelled"
    }
    
    /// Start downloading a distro ISO
    func downloadDistro(_ distro: DownloadableDistro, to destinationDirectory: URL) -> UUID {
        let taskId = UUID()
        let fileName = distro.downloadURL.lastPathComponent
        let destinationURL = destinationDirectory.appendingPathComponent(fileName)
        
        var task = DownloadTask(
            id: taskId,
            distro: distro,
            destinationURL: destinationURL,
            totalBytes: distro.size ?? 0
        )
        task.status = .downloading
        activeDownloads[taskId] = task
        
        let downloadTask = urlSession.downloadTask(with: distro.downloadURL)
        downloadTasks[downloadTask] = taskId
        downloadTask.resume()
        
        print("[DownloadService] Started downloading: \(distro.displayName)")
        return taskId
    }
    
    /// Cancel a download
    func cancelDownload(_ taskId: UUID) {
        guard var task = activeDownloads[taskId] else { return }
        
        // Find and cancel the URLSession task
        for (downloadTask, id) in downloadTasks where id == taskId {
            downloadTask.cancel()
            downloadTasks.removeValue(forKey: downloadTask)
            break
        }
        
        task.status = .cancelled
        activeDownloads[taskId] = task
        
        // Remove from active after a delay
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            self.activeDownloads.removeValue(forKey: taskId)
        }
    }
    
    /// Get default download directory
    static var defaultDownloadDirectory: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
            .appendingPathComponent("BootCraft ISOs", isDirectory: true)
    }
    
    /// Ensure download directory exists
    static func ensureDownloadDirectory() throws -> URL {
        let url = defaultDownloadDirectory
        if !FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
        return url
    }
}

// MARK: - URLSessionDownloadDelegate

extension DownloadService: URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let taskId = downloadTasks[downloadTask],
              var task = activeDownloads[taskId] else { return }
        
        do {
            // Remove existing file if present
            if FileManager.default.fileExists(atPath: task.destinationURL.path) {
                try FileManager.default.removeItem(at: task.destinationURL)
            }
            
            // Ensure parent directory exists
            try FileManager.default.createDirectory(
                at: task.destinationURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            
            // Move downloaded file to destination
            try FileManager.default.moveItem(at: location, to: task.destinationURL)
            
            task.status = .completed
            task.progress = 1.0
            activeDownloads[taskId] = task
            
            print("[DownloadService] Completed: \(task.distro.displayName)")
            
            // Post notification for completed download
            NotificationCenter.default.post(
                name: .isoDownloadCompleted,
                object: nil,
                userInfo: ["url": task.destinationURL, "distro": task.distro]
            )
            
            // Remove from active downloads after delay
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                self?.activeDownloads.removeValue(forKey: taskId)
            }
            
        } catch {
            task.status = .failed
            task.error = error.localizedDescription
            activeDownloads[taskId] = task
            print("[DownloadService] Failed to save: \(error)")
        }
        
        downloadTasks.removeValue(forKey: downloadTask)
    }
    
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let taskId = downloadTasks[downloadTask],
              var task = activeDownloads[taskId] else { return }
        
        task.bytesDownloaded = totalBytesWritten
        task.totalBytes = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : (task.distro.size ?? 0)
        task.progress = task.totalBytes > 0 ? Double(totalBytesWritten) / Double(task.totalBytes) : 0
        activeDownloads[taskId] = task
    }
    
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let downloadTask = task as? URLSessionDownloadTask,
              let taskId = downloadTasks[downloadTask],
              var downloadInfo = activeDownloads[taskId] else { return }
        
        if let error = error as? NSError, error.code != NSURLErrorCancelled {
            downloadInfo.status = .failed
            downloadInfo.error = error.localizedDescription
            activeDownloads[taskId] = downloadInfo
            print("[DownloadService] Error: \(error.localizedDescription)")
        }
        
        downloadTasks.removeValue(forKey: downloadTask)
    }
}

// MARK: - Notification Names

extension Notification.Name {
    static let isoDownloadCompleted = Notification.Name("isoDownloadCompleted")
}
