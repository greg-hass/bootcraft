import Foundation
import SwiftUI

/// Console log entry
struct ConsoleLog: Identifiable, Equatable {
    let id: UUID
    let timestamp: Date
    let message: String
    let type: ConsoleLogType

    init(id: UUID = UUID(), timestamp: Date = Date(), message: String, type: ConsoleLogType) {
        self.id = id
        self.timestamp = timestamp
        self.message = message
        self.type = type
    }

    var formattedTimestamp: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: timestamp)
    }
}

/// Console log types
enum ConsoleLogType: String, CaseIterable {
    case info
    case success
    case warning
    case error
    case command

    var color: Color {
        switch self {
        case .info: return .primary
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        case .command: return .cyan
        }
    }

    var prefix: String {
        switch self {
        case .info: return "ℹ️"
        case .success: return "✅"
        case .warning: return "⚠️"
        case .error: return "❌"
        case .command: return "▶"
        }
    }
}
