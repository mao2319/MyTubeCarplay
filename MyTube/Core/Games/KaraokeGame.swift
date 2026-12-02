import Foundation

/// Canción elegida para cantar: versión karaoke en el reproductor web (YouTube) y enlace a Apple Music.
struct KaraokePick: Identifiable, Equatable {
    enum Origin: Equatable { case phone, car }

    let id = UUID()
    let title: String
    let artist: String
    let videoURL: URL
    let appleMusicURL: URL?
    let origin: Origin

    /// La app de YouTube del catálogo (para usar su sesión guardada) o una temporal si no existe.
    @MainActor
    var app: LinkedApp {
        AppCatalogStore.shared.apps.first { $0.host.contains("youtube") }
            ?? LinkedApp(url: URL(string: "https://m.youtube.com")!, names: ["es": "YouTube", "en": "YouTube"],
                         symbolName: "play.rectangle.fill", tintHex: "#FF0033")
    }
}

/// Karaoke por voz:
/// 1. "¿Qué canción quieres cantar?" → busca en el catálogo de Apple Music (iTunes Search API).
/// 2. Confirma entre las 3 mejores coincidencias.
/// 3. Busca la versión karaoke (pista instrumental con letra) y la entrega al reproductor.
/// Apple no permite a otras apps activar Apple Music Sing ni bajar la voz de sus canciones;
/// por eso se ofrece además "Abrir en Apple Music".
struct KaraokeGame: VoiceGame {
    func play(_ s: GameSession) async throws {
        let lang = s.language
        let country = Locale.current.region?.identifier ?? "US"
        s.headline = s.t("¿Qué canción quieres cantar?", "What song do you want to sing?")

        for _ in 0..<3 {
            s.options = []
            s.detail = s.t("Di el título y el artista", "Say the title and the artist")
            guard let request = try await s.ask(s.t("¿Qué canción quieres cantar?", "What song do you want to sing?"),
                                                timeout: 10) else { continue }
            s.detail = s.t("Buscando «\(request)»…", "Searching “\(request)”…")
            let results = Array(((try? await MusicPreviewClient.search(term: request, country: country)) ?? []).prefix(3))
            guard !results.isEmpty else {
                try await s.say(s.t("No encontré esa canción. Intenta de nuevo.", "I couldn't find that song. Try again."))
                continue
            }

            let labels = results.map { s.t("\(GameText.clean($0.title)), de \($0.artist)", "\(GameText.clean($0.title)), by \($0.artist)") }
            s.headline = GameText.clean(results[0].title)
            s.detail = results[0].artist
            let prompt = results.count == 1
                ? s.t("¿\(labels[0])? Di sí o no.", "\(labels[0])? Say yes or no.")
                : s.t("Encontré: ", "I found: ") + s.present(options: labels) + s.t(" ¿Cuál quieres? Di sí para la primera.", " Which one? Say yes for the first.")
            guard let answer = try await s.ask(prompt) else { continue }

            let normalized = GameText.normalize(answer)
            let index: Int?
            if Self.yesWords(lang).contains(normalized) {
                index = 0
            } else if Self.noWords(lang).contains(normalized) {
                index = nil
            } else {
                index = GameText.option(from: answer, options: results.map { GameText.clean($0.title) }, language: lang)
                    ?? GameText.option(from: answer, options: labels, language: lang)
            }
            guard let index else { continue }

            let song = results[index]
            let title = GameText.clean(song.title)
            s.options = []
            s.headline = title
            s.detail = s.t("Buscando la versión karaoke…", "Finding the karaoke version…")
            let video = await KaraokeVideoFinder.find(title: title, artist: song.artist)
            try await s.say(s.t("¡A cantar! \(title).", "Let's sing! \(title)."))
            s.karaokePick = KaraokePick(title: title, artist: song.artist, videoURL: video,
                                        appleMusicURL: song.appleMusicURL, origin: s.origin)
            return
        }
        try await s.say(s.t("Cuando quieras cantar, vuelve a abrir el karaoke.", "Whenever you want to sing, open karaoke again."))
    }

    static func yesWords(_ language: GameLanguage) -> Set<String> {
        language == .es ? ["si", "sí", "claro", "esa", "esa misma", "dale", "correcto", "la primera", "si esa", "ok", "vale"]
                        : ["yes", "yeah", "yep", "sure", "that one", "correct", "ok", "okay", "the first one"]
    }

    static func noWords(_ language: GameLanguage) -> Set<String> {
        language == .es ? ["no", "ninguna", "otra", "otra cancion", "no esa"] : ["no", "nope", "none", "another one", "neither"]
    }
}

/// Busca la versión karaoke en YouTube y devuelve el primer video; si no puede, la página de resultados.
enum KaraokeVideoFinder {
    static func find(title: String, artist: String) async -> URL {
        let query = "\(title) \(artist) karaoke"
        if let id = await firstVideoID(query: query) {
            return URL(string: "https://m.youtube.com/watch?v=\(id)")!
        }
        return resultsURL(query: query)
    }

    static func resultsURL(query: String) -> URL {
        var components = URLComponents(string: "https://m.youtube.com/results")!
        components.queryItems = [URLQueryItem(name: "search_query", value: query)]
        return components.url!
    }

    static func firstVideoID(query: String) async -> String? {
        var components = URLComponents(string: "https://www.youtube.com/results")!
        components.queryItems = [URLQueryItem(name: "search_query", value: query)]
        guard let url = components.url else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 14_0) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15",
                         forHTTPHeaderField: "User-Agent")
        request.setValue(Locale.preferredLanguages.first ?? "es", forHTTPHeaderField: "Accept-Language")
        guard let response = try? await URLSession.shared.data(for: request),
              let html = String(data: response.0, encoding: .utf8) else { return nil }
        return videoID(inSearchHTML: html)
    }

    /// Primer `"videoId":"…"` de la página de resultados (11 caracteres).
    static func videoID(inSearchHTML html: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #""videoId":"([A-Za-z0-9_-]{11})""#),
              let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              let range = Range(match.range(at: 1), in: html) else { return nil }
        return String(html[range])
    }
}
