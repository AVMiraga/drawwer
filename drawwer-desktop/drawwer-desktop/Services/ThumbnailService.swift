import QuickLookThumbnailing
import AppKit

actor ThumbnailService {
    static let shared = ThumbnailService()
    private var cache: [URL: NSImage] = [:]

    private init() {}

    func thumbnail(for url: URL, size: CGSize = CGSize(width: 60, height: 60)) async -> NSImage? {
        if let cached = cache[url] { return cached }
        let scale = await MainActor.run { NSScreen.main?.backingScaleFactor ?? 2.0 }
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: size,
            scale: scale,
            representationTypes: .thumbnail
        )
        guard let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) else {
            return nil
        }
        let image = rep.nsImage
        cache[url] = image
        return image
    }
}
