import SwiftUI

struct ConsoleView: View {
    @EnvironmentObject private var appState: AppState
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            headerView
            scrollContent
        }
    }
    
    private var headerView: some View {
        HStack {
            Image(systemName: "terminal.fill")
                .foregroundStyle(.secondary)
            Text("Console Output")
                .font(.headline)
            Spacer()
            if !appState.consoleLogs.isEmpty {
                copyAllButton
                clearButton
            }
        }
    }
    
    private var copyAllButton: some View {
        Button("Copy All") {
            let allText = appState.consoleLogs.map { log in
                "[\(log.formattedTimestamp)] \(log.type.prefix) \(log.message)"
            }.joined(separator: "\n")
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(allText, forType: .string)
        }
        .font(.caption)
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
    }
    
    private var clearButton: some View {
        Button("Clear") {
            appState.clearLogs()
        }
        .font(.caption)
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
    }
    
    private var scrollContent: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(appState.consoleLogs) { log in
                        logRowView(for: log)
                            .id(log.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
            .onChange(of: appState.consoleLogs.count) { _ in
                // Auto-scroll to bottom when new logs are added
                if let lastLog = appState.consoleLogs.last {
                    withAnimation(.easeOut(duration: 0.2)) {
                        proxy.scrollTo(lastLog.id, anchor: .bottom)
                    }
                }
            }
        }
        .frame(height: 200)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.5))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
        )
    }
    
    private func logRowView(for log: ConsoleLog) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(log.type.prefix)
                .font(.system(.body, design: .monospaced))
            Text(log.formattedTimestamp)
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
            Text(log.message)
                .font(.system(.body, design: .monospaced))
                .foregroundStyle(log.type.color)
                .textSelection(.enabled)
        }
    }
}
