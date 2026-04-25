import SwiftUI
import AppKit
import drawwer_coreFFI

struct HistoryPanelView: View {
    @State private var service = HistoryService.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("History")
                    .font(.headline)
                Spacer()
                Button {
                    service.refresh()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh")
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 8)

            Divider()

            if service.entries.isEmpty {
                emptyState
            } else {
                List(service.entries, id: \.timestamp) { entry in
                    HistoryRow(entry: entry, service: service)
                        .listRowSeparator(.visible)
                }
                .listStyle(.plain)
            }
        }
        .frame(minWidth: 520, minHeight: 360)
        .onAppear { service.refresh() }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.tertiary)
            Text("No operations yet")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry
    let service: HistoryService

    private var sourceName: String {
        (entry.source as NSString).lastPathComponent
    }

    private var timeString: String {
        let date = Date(timeIntervalSince1970: TimeInterval(entry.timestamp))
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private var opIcon: String {
        switch entry.operation {
        case .move: return "arrow.right.circle"
        case .copy: return "doc.on.doc"
        }
    }

    private var opLabel: String {
        switch entry.operation {
        case .move: return "Moved"
        case .copy: return "Copied"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: opIcon)
                .foregroundStyle(.secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(sourceName)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(opLabel)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Text(entry.source)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("→ \(entry.destination)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(timeString)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button("Undo") {
                undo()
            }
            .controlSize(.small)
            .disabled(!service.recordedDuringSession(entry))
            .help(service.recordedDuringSession(entry)
                  ? "Reverse this operation"
                  : "Only operations from the current session can be undone")
        }
        .padding(.vertical, 4)
    }

    private func undo() {
        do {
            try service.undo(entry)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Undo failed"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.runModal()
        }
    }
}
