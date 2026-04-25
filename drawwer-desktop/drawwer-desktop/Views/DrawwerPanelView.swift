import SwiftUI

struct DrawwerPanelView: View {
    @Environment(DrawwerState.self) private var state
    @EnvironmentObject var coordinator: AppCoordinator

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider().opacity(0.2)
            FileDropZoneView()
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
        }
        .frame(width: 480, height: 192)
        .background(.ultraThinMaterial)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(.white.opacity(0.12), lineWidth: 0.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var topBar: some View {
        HStack(spacing: 0) {
            TabBarView()
                .layoutPriority(1)

            Spacer(minLength: 6)

            HStack(spacing: 2) {
                clearButton
                settingsButton
            }
            .animation(
                .spring(response: 0.3, dampingFraction: 0.7),
                value: state.selectedTab?.files.isEmpty ?? true
            )
        }
        .padding(.horizontal, 10)
        .frame(height: 38)
    }

    @ViewBuilder
    private var clearButton: some View {
        let hasFiles = !(state.selectedTab?.files.isEmpty ?? true)
        if hasFiles {
            Button {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.72)) {
                    state.selectedTab?.files.removeAll()
                }
            } label: {
                iconButton("trash")
            }
            .buttonStyle(.plain)
            .help("Clear tab")
            .transition(.scale(scale: 0.6).combined(with: .opacity))
        }
    }

    private var settingsButton: some View {
        Button {
            coordinator.openSettings()
        } label: {
            iconButton("gear")
        }
        .buttonStyle(.plain)
        .help("Settings")
    }

    private func iconButton(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .frame(width: 26, height: 26)
            .background(.white.opacity(0.06), in: Circle())
    }
}
