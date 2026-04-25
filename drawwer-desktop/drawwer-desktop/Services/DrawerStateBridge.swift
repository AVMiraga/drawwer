import Foundation
import AppKit
import drawwer_coreFFI

/// Best-effort bridge between in-memory `DrawwerState` (multi-tab desktop
/// concept) and the shared CLI-compatible drawer state at
/// `~/.config/drawwer/state.json`. We persist only the active tab's paths
/// since tabs are desktop-only.
final class DrawerStateBridge {
    static let shared = DrawerStateBridge()
    private init() {}

    /// Load persisted paths and seed the first tab. Idempotent.
    func loadIntoState() {
        guard let loaded = try? ffiStateLoad() else { return }
        let urls = loaded.paths.map { URL(fileURLWithPath: $0) }
        guard let tab = DrawwerState.shared.tabs.first else { return }
        for url in urls where !tab.files.contains(where: { $0.url == url }) {
            tab.files.append(StagedFile(url: url))
        }
    }

    /// Persist the active tab's paths.
    func save() {
        guard let tab = DrawwerState.shared.selectedTab else {
            try? ffiStateSave(state: DrawerState(paths: []))
            return
        }
        let paths = tab.files.map(\.url.path)
        try? ffiStateSave(state: DrawerState(paths: paths))
    }

    /// Called after a delivery so the persisted set reflects auto-clear /
    /// move semantics that already removed the file from the in-memory tab.
    func fileDelivered(originalPath: String) {
        // The view layer is the source of truth for what's in the tab; just
        // re-serialize on the next runloop tick after it has updated.
        DispatchQueue.main.async { [weak self] in
            self?.save()
        }
    }
}
