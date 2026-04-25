import AppKit
import SwiftUI

struct FileDragSource: NSViewRepresentable {
    let url: URL
    var onEnded: (NSDragOperation) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(url: url, onEnded: onEnded) }

    func makeNSView(context: Context) -> DragView {
        let v = DragView()
        v.coordinator = context.coordinator
        return v
    }

    func updateNSView(_ v: DragView, context: Context) {
        context.coordinator.url = url
        context.coordinator.onEnded = onEnded
    }

    // MARK: - Drag source

    final class Coordinator: NSObject, NSDraggingSource {
        var url: URL
        var onEnded: (NSDragOperation) -> Void

        init(url: URL, onEnded: @escaping (NSDragOperation) -> Void) {
            self.url = url; self.onEnded = onEnded
        }

        func draggingSession(_ session: NSDraggingSession,
                             sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            // Restrict to the user's configured operation so Finder honours it
            switch ConfigService.shared.config.defaultOp {
            case .move: return .move
            case .copy: return .copy
            }
        }

        func draggingSession(_ session: NSDraggingSession,
                             endedAt point: NSPoint, operation: NSDragOperation) {
            DispatchQueue.main.async { self.onEnded(operation) }
        }
    }

    // MARK: - Transparent overlay NSView

    final class DragView: NSView {
        weak var coordinator: Coordinator?
        private var downEvent: NSEvent?

        override var acceptsFirstResponder: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            downEvent = event
        }

        override func mouseUp(with event: NSEvent) {
            downEvent = nil
        }

        override func mouseDragged(with event: NSEvent) {
            guard let down = downEvent, let coord = coordinator else { return }
            let dx = event.locationInWindow.x - down.locationInWindow.x
            let dy = event.locationInWindow.y - down.locationInWindow.y
            guard sqrt(dx * dx + dy * dy) > 4 else { return }
            downEvent = nil

            let item = NSDraggingItem(pasteboardWriter: coord.url as NSURL)
            let icon = NSWorkspace.shared.icon(forFile: coord.url.path)
            icon.size = NSSize(width: 32, height: 32)
            item.setDraggingFrame(
                NSRect(x: event.locationInWindow.x - 16,
                       y: event.locationInWindow.y - 16,
                       width: 32, height: 32),
                contents: icon
            )
            beginDraggingSession(with: [item], event: down, source: coord)
        }

        // Right-click passes through to SwiftUI context menu
        override func rightMouseDown(with event: NSEvent) {
            nextResponder?.rightMouseDown(with: event)
        }
    }
}
