import Foundation

struct PinnedDestination: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var path: String

    var url: URL { URL(fileURLWithPath: path) }
}
