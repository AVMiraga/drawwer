import SwiftUI

struct TabBarView: View {
    @Environment(DrawwerState.self) private var state

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(state.tabs) { tab in
                    TabPillView(tab: tab)
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.7).combined(with: .opacity),
                            removal: .scale(scale: 0.7).combined(with: .opacity)
                        ))
                }

                Button {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                        state.addTab()
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(.white.opacity(0.06), in: Circle())
                }
                .buttonStyle(.plain)
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: state.tabs.map(\.id))
            .padding(.horizontal, 1)
        }
        .frame(height: 26)
    }
}
