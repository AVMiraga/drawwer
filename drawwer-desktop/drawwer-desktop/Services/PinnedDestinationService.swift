import Foundation
import SwiftUI

@Observable
final class PinnedDestinationService {
    static let shared = PinnedDestinationService()

    static let maxPins = 5
    var destinations: [PinnedDestination] = []

    private let key = "dw.pinnedDestinations"

    private init() { load() }

    func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([PinnedDestination].self, from: data)
        else { return }
        destinations = decoded
    }

    func add(name: String, url: URL) {
        guard destinations.count < Self.maxPins else { return }
        destinations.append(PinnedDestination(name: name, path: url.path))
        save()
    }

    func remove(at offsets: IndexSet) {
        destinations.remove(atOffsets: offsets)
        save()
    }

    func remove(_ dest: PinnedDestination) {
        destinations.removeAll { $0.id == dest.id }
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(destinations) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}
