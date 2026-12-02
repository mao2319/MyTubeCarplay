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
        memory[key(iconKey(app))] ?? loadFromDisk(key(iconKey(app)))
    }

    /// Apps del App Store de cada servicio conocido: su icono oficial (512 px) se usa en vez del favicon.
    static let appStoreIDs: [String: Int] = [
        "youtube.com": 544007664, "music.youtube.com": 1017492454, "spotify.com": 324684580, "deezer.com": 292738169,
        "music.apple.com": 1108187390, "music.amazon.com": 510855668, "primevideo.com": 545519333,
        "tiktok.com": 835599320, "instagram.com": 389801252, "x.com": 333903271, "twitter.com": 333903271,
        "netflix.com": 363590051, "facebook.com": 284882215, "twitch.tv": 460177396, "waze.com": 323229106,
        "disneyplus.com": 1446075923, "max.com": 1666653815, "soundcloud.com": 336353151,
    ]

    /// Id del App Store para un dominio (también subdominios: m.youtube.com, open.spotify.com…).
    static func appStoreID(for host: String) -> Int? {
        let host = host.lowercased()
        if let exact = appStoreIDs[host] { return exact }
        let parts = host.split(separator: ".")
        for start in 1..<max(parts.count - 1, 1) {
            let candidate = parts[start...].joined(separator: ".")
            if let id = appStoreIDs[candidate] { return id }
        }
        return nil
    }

    private func iconKey(_ app: LinkedApp) -> String {
        if let remote = RemoteConfigStore.shared.iconURL(forHost: app.host) { return "r-\(remote.absoluteString)" }
        return "v2-\(app.host)"
    }

    /// Imagen ya descargada (memoria o disco) para una URL, sin red.
    func cachedImage(for url: URL) -> UIImage? {
        let cacheKey = key(url.absoluteString)
        return memory[cacheKey] ?? loadFromDisk(cacheKey)
    }

    /// Icono del sitio: metadatos (apple-touch-icon / favicon) vía LinkPresentation.
    func siteIcon(for app: LinkedApp) async -> UIImage? {
        let cacheKey = key(iconKey(app))
        if let image = cachedSiteIcon(for: app) { return image }
        let remote = RemoteConfigStore.shared.iconURL(forHost: app.host)
        return await dedupe(cacheKey) {
            if let remote, let image = await Self.download(remote) { return image }
            if let id = Self.appStoreID(for: app.host), let image = await Self.appStoreIcon(id: id) { return image }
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
        let cacheKey = key(iconKey(app))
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

    /// Icono oficial de la app en el App Store (API pública de búsqueda de Apple).
    private static func appStoreIcon(id: Int) async -> UIImage? {
        struct Lookup: Decodable {
            struct Item: Decodable { let artworkUrl512: String? }
            let results: [Item]
        }
        guard let url = URL(string: "https://itunes.apple.com/lookup?id=\(id)&entity=software"),
              let result = try? await URLSession.shared.data(from: url),
              let lookup = try? JSONDecoder().decode(Lookup.self, from: result.0),
              let artwork = lookup.results.first?.artworkUrl512,
              let artworkURL = URL(string: artwork) else { return nil }
        return await download(artworkURL)
    }

    private static func download(_ url: URL) async -> UIImage? {
        guard let result = try? await URLSession.shared.data(from: url),
              ((result.1 as? HTTPURLResponse)?.statusCode ?? 200) < 400 else { return nil }
        return UIImage(data: result.0)
    }
}
