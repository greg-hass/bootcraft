import Foundation

/// Protocol for loggable entities
protocol Loggable: AnyObject {
    func log(_ message: String, type: ConsoleLogType)
    func clearLogs()
}
