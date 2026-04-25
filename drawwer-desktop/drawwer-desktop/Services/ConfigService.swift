import Foundation

@Observable
final class ConfigService {
    static let shared = ConfigService()

    var config: Config

    private init() {
        config = (try? ffiLoadConfig()) ?? Config(
            defaultOp: .move,
            conflict: .ask,
            autoClear: true,
            historyLimit: 500
        )
    }

    func save() {
        try? ffiSaveConfig(config: config)
    }
}
