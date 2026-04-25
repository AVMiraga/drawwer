import Foundation

@Observable final class DrawwerState {
    static let shared = DrawwerState()

    var tabs: [DrawwerTab] = []
    var selectedTabID: UUID

    private init() {
        let first = DrawwerTab(name: "Tab 1")
        tabs = [first]
        selectedTabID = first.id
    }

    var selectedTab: DrawwerTab? {
        tabs.first { $0.id == selectedTabID }
    }

    var totalFileCount: Int {
        tabs.reduce(0) { $0 + $1.files.count }
    }

    func addTab() {
        let tab = DrawwerTab(name: "Tab \(tabs.count + 1)")
        tabs.append(tab)
        selectedTabID = tab.id
    }

    func removeTab(_ tab: DrawwerTab) {
        guard tabs.count > 1 else { return }
        if let idx = tabs.firstIndex(where: { $0.id == tab.id }) {
            tabs.remove(at: idx)
            selectedTabID = tabs[max(0, idx - 1)].id
        }
    }

    func moveFile(_ file: StagedFile, to destTab: DrawwerTab) {
        for tab in tabs {
            if tab.files.contains(where: { $0.id == file.id }) {
                tab.files.removeAll { $0.id == file.id }
                break
            }
        }
        destTab.files.append(file)
    }

    func findFile(id: UUID) -> StagedFile? {
        tabs.compactMap { $0.files.first { $0.id == id } }.first
    }
}
