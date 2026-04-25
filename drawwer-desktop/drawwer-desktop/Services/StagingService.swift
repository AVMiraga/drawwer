import Foundation
import AppKit
import drawwer_coreFFI

final class StagingService {
    static let shared = StagingService()
    private init() {}

    @MainActor
    func deliver(
        file: StagedFile,
        to destFolder: URL,
        op: Operation,
        conflict: ConflictPolicy
    ) async throws -> FfiStagingReport {
        let sourcePath = file.url.path
        let destPath   = destFolder.path

        // 1) Ask core to attempt the operation under the user's policy.
        let result: FfiStageResult = try await Task.detached(priority: .userInitiated) {
            try ffiRunStagingOpWithPolicy(
                op: op,
                sourcePath: sourcePath,
                destPath: destPath,
                policy: conflict
            )
        }.value

        switch result {
        case .done(let report):
            HistoryService.shared.refresh()
            DrawerStateBridge.shared.fileDelivered(originalPath: sourcePath)
            return report

        case .needsResolution(let source, let proposedDest, let keepBothAlt):
            // 2) Policy was .ask and there was a conflict. Show NSAlert and re-call.
            let resolution = showConflictAlert(
                fileName: (proposedDest as NSString).lastPathComponent,
                keepBothAltName: (keepBothAlt as NSString).lastPathComponent
            )
            let report: FfiStagingReport? = try await Task.detached(priority: .userInitiated) {
                try ffiRunStagingResolved(
                    op: op,
                    sourcePath: source,
                    proposedDest: proposedDest,
                    resolution: resolution
                )
            }.value

            guard let report else { throw CancellationError() }
            HistoryService.shared.refresh()
            DrawerStateBridge.shared.fileDelivered(originalPath: sourcePath)
            return report
        }
    }

    @MainActor
    private func showConflictAlert(fileName: String, keepBothAltName: String) -> ConflictResolution {
        let alert = NSAlert()
        alert.messageText = "\"\(fileName)\" already exists"
        alert.informativeText = "Replace the existing file, or keep both (saved as \"\(keepBothAltName)\")?"
        alert.addButton(withTitle: "Replace")
        alert.addButton(withTitle: "Keep Both")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        switch alert.runModal() {
        case .alertFirstButtonReturn:  return .replace
        case .alertSecondButtonReturn: return .keepBoth
        default:                       return .cancel
        }
    }
}
