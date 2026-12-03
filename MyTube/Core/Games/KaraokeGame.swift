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
/// 2. Se elige con la voz entre las 4 mejores coincidencias (número, título o artista).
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
            let results = Array(((try? await MusicPreviewClient.search(term: request, country: country)) ?? []).prefix(4))
            guard !results.isEmpty else {
                try await s.say(s.t("No encontré esa canción. Intenta de nuevo.", "I couldn't find that song. Try again."))
                continue
            }

            guard let index = try await choose(results, s) else { continue }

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

    /// Lee los resultados y escucha cuál quiere, con varios intentos sin repetir la búsqueda.
    /// nil = quiere buscar otra canción.
    private func choose(_ results: [MusicPreviewClient.Song], _ s: GameSession) async throws -> Int? {
        let titles = results.map { GameText.clean($0.title) }
        let artists = results.map(\.artist)
        let numbers = s.language == .es ? ["Uno", "Dos", "Tres", "Cuatro"] : ["One", "Two", "Three", "Four"]
        s.headline = s.t("¿Cuál cantamos?", "Which one shall we sing?")
        s.detail = s.t("Di el número, el título o el artista", "Say the number, the title or the artist")
        s.options = results.indices.map { "\($0 + 1). \(titles[$0]) · \(artists[$0])" }
        let spoken = results.indices.map { s.t("\(numbers[$0]): \(titles[$0]), de \(artists[$0])", "\(numbers[$0]): \(titles[$0]), by \(artists[$0])") }.joined(separator: ". ")
        var prompt = results.count == 1
            ? s.t("¿\(titles[0]), de \(artists[0])?", "\(titles[0]), by \(artists[0])?")
            : s.t("Encontré \(spoken). ¿Cuál quieres?", "I found \(spoken). Which one?")
        for _ in 0..<3 {
            if let answer = try await s.ask(prompt, timeout: 9) {
                if Self.noWords(s.language).contains(GameText.normalize(answer)) { return nil }
                if let index = s.options.firstIndex(of: answer) { return index } // tocada en pantalla
                if let index = Self.choice(in: answer, titles: titles, artists: artists, language: s.language) { return index }
                prompt = s.t("No te entendí. Di el número, por ejemplo «la dos», o «otra» para buscar de nuevo.",
                             "I didn't get that. Say the number, like “number two”, or “another one” to search again.")
            } else {
                prompt = s.t("¿Cuál quieres? Di uno, dos, tres o cuatro.", "Which one? Say one, two, three or four.")
            }
        }
        return nil
    }

    /// "la dos", "quiero la segunda", "la de Marc Anthony", "Vivir mi vida" o "sí" (la primera).
    static func choice(in answer: String, titles: [String], artists: [String], language: GameLanguage) -> Int? {
        let text = GameText.normalize(answer)
        if yesWords(language).contains(text) { return 0 }
        // Título y artista juntos primero (puede haber varias versiones de la misma canción).
        for index in titles.indices {
            let title = GameText.normalize(titles[index]), artist = GameText.normalize(artists[index])
            if !title.isEmpty, !artist.isEmpty, text.contains(title), text.contains(artist) { return index }
        }
        // Solo el título: si varias lo comparten, la mejor coincidencia es la primera.
        if let index = titles.firstIndex(where: { text == GameText.normalize($0) }) { return index }
        // Artista que solo aparece una vez.
        let byArtist = artists.indices.filter { index in
            let artist = GameText.normalize(artists[index])
            return artist.count >= 3 && " \(text) ".contains(" \(artist) ")
        }
        if byArtist.count == 1 { return byArtist[0] }
        return VoiceChoice.index(in: answer, names: zip(titles, artists).map { "\($0) \($1)" })
            ?? GameText.option(from: answer, options: titles, language: language)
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
