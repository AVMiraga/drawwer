import SwiftUI
import drawwer_coreFFI

struct FileTileView: View {
    let file: StagedFile
    @Environment(DrawwerState.self) private var state
    @State private var isHovered = false
    @State private var isDelivering = false

    var body: some View {
        VStack(spacing: 2) {
            thumbnailView
                .frame(width: 38, height: 38)
                .overlay(alignment: .center) {
                    if isDelivering {
                        ProgressView()
                            .scaleEffect(0.6)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 6))
                    }
                }

            Text(file.displayName)
                .font(.system(size: 8))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 50)
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(.white.opacity(isHovered ? 0.12 : 0.05))
        )
        .scaleEffect(isHovered ? 1.07 : 1.0)
        .animation(.spring(response: 0.22, dampingFraction: 0.7), value: isHovered)
        .onHover { isHovered = $0 }
        .overlay(
            FileDragSource(url: file.url) { operation in
                let autoClear = ConfigService.shared.config.autoClear
                guard autoClear else {
                    // Auto-clear off: keep entry. For drag-out moves the URL
                    // becomes stale (OS drag has no destination feedback);
                    // SPEC F-02 edge case will surface a warning indicator.
                    return
                }
                if operation.contains(.move) || operation.contains(.copy) {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                        state.selectedTab?.files.removeAll { $0.id == file.id }
                    }
                    DrawerStateBridge.shared.save()
                }
            }
        )
        .contextMenu { contextMenuContent }
        .task { await loadThumbnail() }
    }

    @ViewBuilder
    private var thumbnailView: some View {
        if let thumb = file.thumbnail {
            Image(nsImage: thumb)
                .resizable()
                .scaledToFill()
                .clipShape(RoundedRectangle(cornerRadius: 6))
        } else {
            Image(nsImage: file.icon)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }

    @ViewBuilder
    private var contextMenuContent: some View {
        // Pinned destinations (F-06) — uses defaultOp from config
        let pinned = PinnedDestinationService.shared.destinations
        if !pinned.isEmpty {
            ForEach(pinned) { dest in
                Button("Send to \(dest.name)") {
                    Task { @MainActor in await deliverToPinned(dest) }
                }
            }
            Divider()
        }

        Button("Copy to Folder…") {
            Task { @MainActor in await deliver(op: Operation.copy) }
        }
        Button("Move to Folder…") {
            Task { @MainActor in await deliver(op: Operation.move) }
        }

        let otherTabs = state.tabs.filter { $0.id != state.selectedTabID }
        if !otherTabs.isEmpty {
            Divider()
            ForEach(otherTabs) { tab in
                Button("Move to \(tab.name)") {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.7)) {
                        state.moveFile(file, to: tab)
                    }
                }
            }
        }

        Divider()
        Button("Remove", role: .destructive) {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                state.selectedTab?.files.removeAll { $0.id == file.id }
            }
            DrawerStateBridge.shared.save()
        }
    }

    @MainActor
    private func deliver(op: Operation) async {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        let isCopy = op == Operation.copy
        panel.prompt = isCopy ? "Copy Here" : "Move Here"
        panel.message = isCopy ? "Choose where to copy \"\(file.url.lastPathComponent)\"" : "Choose where to move \"\(file.url.lastPathComponent)\""

        guard panel.runModal() == .OK, let destFolder = panel.url else { return }

        let config = ConfigService.shared.config
        isDelivering = true
        defer { isDelivering = false }

        do {
            let report = try await StagingService.shared.deliver(
                file: file,
                to: destFolder,
                op: op,
                conflict: config.conflict
            )
            applyPostDelivery(op: op, autoClear: config.autoClear, report: report)
        } catch is CancellationError {
            // user cancelled conflict dialog
        } catch {
            let alert = NSAlert()
            alert.messageText = "Delivery failed"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .critical
            alert.runModal()
        }
    }

    @MainActor
    private func deliverToPinned(_ dest: PinnedDestination) async {
        let config = ConfigService.shared.config
        isDelivering = true
        defer { isDelivering = false }
        do {
            let report = try await StagingService.shared.deliver(
                file: file,
                to: dest.url,
                op: config.defaultOp,
                conflict: config.conflict
            )
            applyPostDelivery(op: config.defaultOp, autoClear: config.autoClear, report: report)
        } catch is CancellationError {
        } catch {
            print("Error Type: \(type(of: error))")
            
            print("Error localizedDesc: \(String(reflecting: error))")
            
            let alert = NSAlert()
            alert.messageText = "Delivery failed"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .critical
            alert.runModal()
        }
    }

    /// Post-delivery drawer rules:
    ///   autoClear = true  → remove tile
    ///   autoClear = false + .move → repoint tile URL to the new destination
    ///   autoClear = false + .copy → keep tile as-is (file still at original)
    @MainActor
    private func applyPostDelivery(op: Operation, autoClear: Bool, report: FfiStagingReport) {
        if autoClear {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                state.selectedTab?.files.removeAll { $0.id == file.id }
            }
        } else if op == Operation.move {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                file.url = URL(fileURLWithPath: report.destination)
                file.thumbnail = nil
            }
            Task { await loadThumbnail() }
        }
        DrawerStateBridge.shared.save()
    }

    private func loadThumbnail() async {
        let thumb = await ThumbnailService.shared.thumbnail(for: file.url)
        await MainActor.run { file.thumbnail = thumb }
    }
}
