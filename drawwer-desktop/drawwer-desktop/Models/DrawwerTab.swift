import Foundation

@Observable final class DrawwerTab: Identifiable {
    let id = UUID()
    var name: String
    var files: [StagedFile] = []

    init(name: String) {
        self.name = name
    }
}
