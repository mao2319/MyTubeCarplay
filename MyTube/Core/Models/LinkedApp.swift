import Foundation
import SwiftUI

/// Una app web vinculada por link (YouTube, TikTok, Instagram, X…).
struct LinkedApp: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var url: URL
    /// Nombre por código de idioma: ["es": "YouTube", "en": "YouTube"].
    var names: [String: String]
    var symbolName: String
    var tintHex: String
    var isEnabled: Bool = true
    var sortOrder: Int = 0
    var useDesktopMode: Bool = false
    /// Página de inicio de sesión (opcional). Si falta, se usa la conocida para el sitio o el link principal.
    var loginURL: URL?

    var displayName: String {
        LocalizedName.resolve(names, fallback: url.host ?? url.absoluteString)
    }

    var host: String { url.host ?? url.absoluteString }

    /// Apps de video: en movimiento se tapa la imagen y solo queda el audio.
    var isVideo: Bool {
        let host = self.host.lowercased()
        if host.hasPrefix("music.") { return false }
        return ["youtube.com", "netflix.com", "primevideo.com", "tiktok.com", "instagram.com", "disneyplus.com", "max.com",
                "twitch.tv", "facebook.com", "x.com", "vimeo.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }

    var effectiveLoginURL: URL {
        if let loginURL { return loginURL }
        let host = self.host.lowercased()
        let known: [(String, String)] = [
            ("music.youtube.com", "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F"),
            ("open.spotify.com", "https://accounts.spotify.com/login"),
            ("deezer.com", "https://www.deezer.com/login"),
            ("youtube.com", "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fm.youtube.com%2F"),
            ("instagram.com", "https://www.instagram.com/accounts/login/"),
            ("tiktok.com", "https://www.tiktok.com/login"),
            ("x.com", "https://x.com/i/flow/login"),
            ("netflix.com", "https://www.netflix.com/login"),
            ("twitter.com", "https://x.com/i/flow/login"),
        ]
        for (domain, login) in known where host == domain || host.hasSuffix("." + domain) {
            return URL(string: login)!
        }
        return url
    }
    var tint: Color { Color(hex: tintHex) }
}

enum LocalizedName {
    /// Elige el nombre según el idioma del dispositivo, luego inglés, luego cualquiera.
    static func resolve(_ names: [String: String],
                        fallback: String,
                        preferredLanguages: [String] = Locale.preferredLanguages) -> String {
        for tag in preferredLanguages {
            if let value = names[tag], !value.isEmpty { return value }
            let base = String(tag.split(separator: "-").first ?? Substring(tag))
            if let value = names[base], !value.isEmpty { return value }
        }
        if let value = names["en"], !value.isEmpty { return value }
        if let value = names.keys.sorted().compactMap({ names[$0] }).first(where: { !$0.isEmpty }) { return value }
        return fallback
    }

    static var deviceLanguageCode: String {
        let tag = Locale.preferredLanguages.first ?? "en"
        return String(tag.split(separator: "-").first ?? "en")
    }
}

extension LinkedApp {
    static let defaults: [LinkedApp] = [
        LinkedApp(url: URL(string: "https://m.youtube.com")!,
                  names: ["es": "YouTube", "en": "YouTube"],
                  symbolName: "play.rectangle.fill", tintHex: "#F23D5C",
                  isEnabled: true, sortOrder: 0),
        LinkedApp(url: URL(string: "https://www.tiktok.com")!,
                  names: ["es": "TikTok", "en": "TikTok"],
                  symbolName: "music.note", tintHex: "#1C1C1E",
                  isEnabled: false, sortOrder: 1),
        LinkedApp(url: URL(string: "https://www.instagram.com")!,
                  names: ["es": "Instagram", "en": "Instagram"],
                  symbolName: "camera.fill", tintHex: "#C13584",
                  isEnabled: false, sortOrder: 2),
        LinkedApp(url: URL(string: "https://x.com")!,
                  names: ["es": "X", "en": "X"],
                  symbolName: "bubble.left.fill", tintHex: "#000000",
                  isEnabled: false, sortOrder: 3),
        // Música y video (agregadas en la versión 2 del catálogo por defecto)
        LinkedApp(url: URL(string: "https://open.spotify.com")!,
                  names: ["es": "Spotify", "en": "Spotify"],
                  symbolName: "music.note.list", tintHex: "#1DB954",
                  isEnabled: true, sortOrder: 4),
        LinkedApp(url: URL(string: "https://www.deezer.com")!,
                  names: ["es": "Deezer", "en": "Deezer"],
                  symbolName: "waveform", tintHex: "#A238FF",
                  isEnabled: true, sortOrder: 5),
        LinkedApp(url: URL(string: "https://music.apple.com")!,
                  names: ["es": "Apple Music", "en": "Apple Music"],
                  symbolName: "music.note", tintHex: "#FA2D48",
                  isEnabled: true, sortOrder: 6),
        LinkedApp(url: URL(string: "https://music.amazon.com")!,
                  names: ["es": "Amazon Music", "en": "Amazon Music"],
                  symbolName: "headphones", tintHex: "#25D1DA",
                  isEnabled: true, sortOrder: 7),
        LinkedApp(url: URL(string: "https://www.primevideo.com")!,
                  names: ["es": "Prime Video", "en": "Prime Video"],
                  symbolName: "tv.fill", tintHex: "#1A98FF",
                  isEnabled: true, sortOrder: 8),
        LinkedApp(url: URL(string: "https://music.youtube.com")!,
                  names: ["es": "YouTube Music", "en": "YouTube Music"],
                  symbolName: "play.circle.fill", tintHex: "#FF0033",
                  isEnabled: true, sortOrder: 9),
        // Versión 3 del catálogo por defecto.
        LinkedApp(url: URL(string: "https://www.netflix.com")!,
                  names: ["es": "Netflix", "en": "Netflix"],
                  symbolName: "film.fill", tintHex: "#E50914",
                  isEnabled: true, sortOrder: 10, useDesktopMode: true,
                  loginURL: URL(string: "https://www.netflix.com/login")),
    ]

    /// Versión del catálogo por defecto: al subirla, las apps nuevas se agregan una vez a los catálogos existentes.
    static let defaultsVersion = 3
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        let r, g, b: Double
        if cleaned.count == 6 {
            r = Double((value >> 16) & 0xFF) / 255
            g = Double((value >> 8) & 0xFF) / 255
            b = Double(value & 0xFF) / 255
        } else {
            r = 0.5; g = 0.5; b = 0.5
        }
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }

    var hexString: String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        func c(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", c(r), c(g), c(b))
    }
}
