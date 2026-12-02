import UIKit
import LinkPresentation

/// Obtiene y cachea iconos: el del sitio de cada app vinculada y los favicons de las radios.
@MainActor
final class IconProvider {
    static let shared = IconProvider()

    private var memory: [String: UIImage] = [:]
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private let cacheDir: URL

    init() {
        cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("icons", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
    }

    func cachedSiteIcon(for app: LinkedApp) -> UIImage? {
        memory[key(app.host)] ?? loadFromDisk(key(app.host))
    }

    /// Icono del sitio: metadatos (apple-touch-icon / favicon) vía LinkPresentation.
    func siteIcon(for app: LinkedApp) async -> UIImage? {
        let cacheKey = key(app.host)
        if let image = cachedSiteIcon(for: app) { return image }
        return await dedupe(cacheKey) {
            if let image = await Self.fetchMetadataIcon(app.url) { return image }
            if let url = URL(string: "https://\(app.host)/apple-touch-icon.png") {
                return await Self.download(url)
            }
            return nil
        }
    }

    func image(from url: URL?) async -> UIImage? {
        guard let url else { return nil }
        let cacheKey = key(url.absoluteString)
        if let image = memory[cacheKey] ?? loadFromDisk(cacheKey) { return image }
        return await dedupe(cacheKey) { await Self.download(url) }
    }

    func clearSiteIcon(for app: LinkedApp) {
        let cacheKey = key(app.host)
        memory[cacheKey] = nil
        try? FileManager.default.removeItem(at: cacheDir.appendingPathComponent(cacheKey))
    }

    private func dedupe(_ cacheKey: String, _ work: @escaping @MainActor () async -> UIImage?) async -> UIImage? {
        if let task = inFlight[cacheKey] { return await task.value }
        let task = Task { await work() }
        inFlight[cacheKey] = task
        let image = await task.value
        inFlight[cacheKey] = nil
        if let image {
            memory[cacheKey] = image
            if let data = image.pngData() { try? data.write(to: cacheDir.appendingPathComponent(cacheKey)) }
        }
        return image
    }

    private func loadFromDisk(_ cacheKey: String) -> UIImage? {
        guard let image = UIImage(contentsOfFile: cacheDir.appendingPathComponent(cacheKey).path) else { return nil }
        memory[cacheKey] = image
        return image
    }

    private func key(_ raw: String) -> String {
        let safe = String(raw.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "_" })
        return String(safe.prefix(120)) + ".png"
    }

    private static func fetchMetadataIcon(_ url: URL) async -> UIImage? {
        let provider = LPMetadataProvider()
        provider.timeout = 8
        guard let metadata = try? await provider.startFetchingMetadata(for: url),
              let itemProvider = metadata.iconProvider ?? metadata.imageProvider else { return nil }
        return await withCheckedContinuation { continuation in
            itemProvider.loadObject(ofClass: UIImage.self) { object, _ in
                continuation.resume(returning: object as? UIImage)
            }
        }
    }

    private static func download(_ url: URL) async -> UIImage? {
        guard let result = try? await URLSession.shared.data(from: url),
              ((result.1 as? HTTPURLResponse)?.statusCode ?? 200) < 400 else { return nil }
        return UIImage(data: result.0)
    }
}
