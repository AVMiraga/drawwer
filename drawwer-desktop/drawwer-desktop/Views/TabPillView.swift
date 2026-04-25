import SwiftUI

struct TabPillView: View {
    let tab: DrawwerTab
    @Environment(DrawwerState.self) private var state
    @EnvironmentObject var coordinator: AppCoordinator
    @State private var isEditing = false
    @State private var editName = ""
    @State private var isDropTargeted = false

    private var isSelected: Bool { state.selectedTabID == tab.id }

    var body: some View {
        Group {
            if isEditing {
                editingField
            } else {
                tabButton
            }
        }
        .background(pillBackground)
        .scaleEffect(isDropTargeted ? 1.06 : 1.0)
        .animation(.spring(response: 0.2, dampingFraction: 0.8), value: isSelected)
        .animation(.spring(response: 0.2, dampingFraction: 0.7), value: isDropTargeted)
        .dropDestination(for: String.self) { items, _ in
            guard let uuidString = items.first,
                  let fileID = UUID(uuidString: uuidString),
                  let file = state.findFile(id: fileID),
                  !tab.files.contains(where: { $0.id == fileID }) else { return false }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                state.moveFile(file, to: tab)
            }
            return true
        } isTargeted: { targeted in
            withAnimation(.spring(response: 0.2, dampingFraction: 0.8)) {
                isDropTargeted = targeted
            }
        }
    }

    // Instant selection via Button — no gesture delay
    private var tabButton: some View {
        Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.85)) {
                state.selectedTabID = tab.id
            }
        } label: {
            Text(tab.name)
                .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 80)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .foregroundStyle(isSelected ? .primary : .secondary)
        }
        .buttonStyle(.plain)
        // Double-tap to rename — only allowed on the active tab
        .simultaneousGesture(
            TapGesture(count: 2).onEnded {
                guard isSelected else { return }
                editName = tab.name
                isEditing = true
                coordinator.makePanelKey()
            }
        )
        .contextMenu {
            Button("Rename") {
                editName = tab.name
                isEditing = true
                coordinator.makePanelKey()
            }
            .disabled(!isSelected)

            Divider()

            Button("Clear Tab", role: .destructive) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                    tab.files.removeAll()
                }
            }
            .disabled(tab.files.isEmpty)

            if state.tabs.count > 1 {
                Button("Remove Tab", role: .destructive) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                        state.removeTab(tab)
                    }
                }
            }
        }
    }

    private var editingField: some View {
        TextField("", text: $editName)
            .textFieldStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .multilineTextAlignment(.center)
            .frame(width: 64)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .onSubmit { commitRename() }
            .onExitCommand {
                isEditing = false
                coordinator.resignPanelKey()
            }
    }

    private var pillBackground: some View {
        Capsule()
            .fill(isSelected ? .white.opacity(0.14) : .clear)
            .overlay(
                Capsule().stroke(
                    isDropTargeted ? Color.accentColor.opacity(0.8) :
                        isSelected ? .white.opacity(0.22) : .clear,
                    lineWidth: 1
                )
            )
    }

    private func commitRename() {
        let trimmed = editName.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { tab.name = trimmed }
        isEditing = false
        coordinator.resignPanelKey()
    }
}
