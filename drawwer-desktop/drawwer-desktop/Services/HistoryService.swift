import Foundation
import AppKit
import drawwer_coreFFI

/// Wraps core history APIs and tracks a session-start cutoff so that
/// only entries recorded during the current run are eligible for Undo.
@Observable
final class HistoryService {
    static let shared = HistoryService()

    private(set) var entries: [HistoryEntry] = []
    let sessionStartTimestamp: UInt64

    private init() {
        self.sessionStartTimestamp = UInt64(Date().timeIntervalSince1970)
        self.refresh()
    }

    /// Reload the most recent 50 entries from disk.
    func refresh() {
        do {
            let recent = try ffiHistoryRecent(limit: 50)
            // ffi returns oldest → newest; UI prefers newest first.
            self.entries = recent.reversed()
        } catch {
            self.entries = []
        }
    }

    /// True when the entry was recorded during this app session.
    func recordedDuringSession(_ entry: HistoryEntry) -> Bool {
        entry.timestamp >= sessionStartTimestamp
    }

    /// Undo a specific entry. Refuses to undo entries from prior sessions.
    func undo(_ entry: HistoryEntry) throws {
        guard recordedDuringSession(entry) else {
            throw NSError(
                domain: "drawwer.history",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey:
                    "Cannot undo operations from previous sessions."]
            )
        }
        try ffiHistoryUndo(entry: entry)
        // Pop the matching trailing entry — best-effort; if the user undid an
        // older session entry the pop_last won't match, but the spec restricts
        // us to current session anyway.
        _ = try? ffiHistoryPopLast()
        refresh()
    }

    /// Cmd+Z handler: undo the most recent in-session entry.
    @discardableResult
    func undoLastInSession() -> Bool {
        guard let last = entries.first, recordedDuringSession(last) else {
            return false
        }
        do {
            try undo(last)
            return true
        } catch {
            let alert = NSAlert()
            alert.messageText = "Undo failed"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.runModal()
            return false
        }
    }
}
