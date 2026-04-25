import Foundation
import AppKit

@Observable final class StagedFile: Identifiable {
    let id = UUID()
    var url: URL
    var thumbnail: NSImage?

    init(url: URL) {
        self.url = url
    }

    var displayName: String {
        let name = url.lastPathComponent
        return name.count > 24 ? String(name.prefix(21)) + "…" : name
    }

    var icon: NSImage {
        NSWorkspace.shared.icon(forFile: url.path)
    }
}
