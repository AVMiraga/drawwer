import SwiftUI
import UniformTypeIdentifiers

struct FileDropZoneView: View {
    @Environment(DrawwerState.self) private var state
    @State private var isDropTargeted = false

    private let columns = [GridItem(.adaptive(minimum: 54), spacing: 6)]

    var body: some View {
        ZStack {
            if let tab = state.selectedTab, !tab.files.isEmpty {
                ScrollView(showsIndicators: false) {
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(tab.files) { file in
                            FileTileView(file: file)
                                .transition(.asymmetric(
                                    insertion: .scale(scale: 0.5).combined(with: .opacity),
                                    removal: .scale(scale: 0.5).combined(with: .opacity)
                                ))
                        }
                    }
                    .animation(.spring(response: 0.32, dampingFraction: 0.68), value: tab.files.map(\.id))
                }
            } else {
                emptyState
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isDropTargeted ? Color.accentColor.opacity(0.6) : .clear, lineWidth: 1.5)
        )
        .scaleEffect(isDropTargeted ? 1.01 : 1.0)
        .animation(.spring(response: 0.2, dampingFraction: 0.8), value: isDropTargeted)
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    private var emptyState: some View {
//        HStack(spacing: 6) {
//            Image(systemName: "arrow.down.doc")
//                .font(.system(size: 16, weight: .light))
//                .foregroundStyle(.tertiary)
//            Text("Drop files here")
//                .font(.subheadline)
//                .foregroundStyle(.tertiary)
//        }
        
        VStack(spacing: 8) {
            Image(systemName: isDropTargeted ? "tray.and.arrow.down.fill" : "tray")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.45))
                .contentTransition(.symbolEffect(.replace))
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isDropTargeted)

            Text("Drop files here")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isDropTargeted ? Color.accentColor : Color.secondary)
                .animation(.easeInOut(duration: 0.15), value: isDropTargeted)

            Text("Files stage here until you move or copy them")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(16)
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        guard let tab = state.selectedTab else { return false }
        for provider in providers {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                var url: URL?
                if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else if let u = item as? URL {
                    url = u
                }
                guard let url else { return }
                Task { @MainActor in
                    guard !tab.files.contains(where: { $0.url == url }) else { return }
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.68)) {
                        tab.files.append(StagedFile(url: url))
                    }
                    DrawerStateBridge.shared.save()
                }
            }
        }
        return true
    }
}
