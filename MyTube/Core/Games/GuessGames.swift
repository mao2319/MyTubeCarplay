import AVFoundation
import Foundation

/// Adivina la radio: suena una emisora real de algún país y el jugador elige de dónde es.
struct RadioGuessGame: VoiceGame {
    static let rounds = 5
    static let listenSeconds = 15.0
    /// Países con muchas emisoras activas en Radio Browser y sonido reconocible.
    static let countries = ["BR", "JP", "FR", "MX", "US", "GB", "IT", "DE", "ES", "AR", "CO", "IN", "KR",
                            "TR", "GR", "NG", "EG", "AU", "CA", "PT", "CU", "IE", "JM", "SN", "PE", "CL"]

    func play(_ s: GameSession) async throws {
        let player = RadioPlayer.shared
        defer { player.stop() }
        let names = Locale(identifier: s.language.localeIdentifier)
        func countryName(_ code: String) -> String { names.localizedString(forRegionCode: code) ?? code }

        try await s.say(s.t(
            "Adivina la radio. Vas a escuchar \(Int(Self.listenSeconds)) segundos de una emisora y me dices de qué país es. Son \(Self.rounds) rondas.",
            "Guess the radio. You'll hear \(Int(Self.listenSeconds)) seconds of a station, then tell me which country it's from. \(Self.rounds) rounds."))

        var points = 0
        var played = 0
        var usedCountries = Set<String>()
        for round in 1...Self.rounds {
            let available = Self.countries.filter { !usedCountries.contains($0) }.shuffled()
            guard let correct = available.first else { break }
            usedCountries.insert(correct)
            s.visual = .globe
            s.headline = s.t("Ronda \(round) de \(Self.rounds)", "Round \(round) of \(Self.rounds)")
            s.detail = s.t("Sintonizando una emisora del mundo…", "Tuning in a station somewhere in the world…")
            s.options = []
            guard let station = await Self.pickStation(countryCode: correct) else { continue }
            let choices = ([correct] + Self.countries.filter { $0 != correct }.shuffled().prefix(2)).shuffled()

            s.headline = s.t("Ronda \(round) de \(Self.rounds)", "Round \(round) of \(Self.rounds)")
            s.detail = s.t("Escucha…", "Listen…")
            s.options = []
            s.visual = .radioOn
            try await s.sfx(.whoosh)
            player.play(station)
            try await Self.waitUntilPlaying(player)
            try await Task.sleep(for: .seconds(Self.listenSeconds))
            player.stop()

            let labels = choices.map(countryName)
            s.detail = s.t("¿De qué país es?", "Which country?")
            let prompt = s.t("¿De qué país es? ", "Which country is it from? ") + s.present(options: labels)
            let answer = try await s.ask(prompt)
            let index = answer.flatMap { GameText.option(from: $0, options: labels, language: s.language) }
            played += 1
            let reveal = "\(station.name), \(countryName(correct))"
            s.visual = .emoji(Self.flag(correct))
            if let index, choices[index] == correct {
                points += 1
                try await s.cheer(s.t("Era \(reveal).", "It was \(reveal)."))
            } else {
                try await s.groan(s.t("Era \(reveal).", "It was \(reveal)."))
            }
            s.options = []
            s.score = s.t("Puntos: \(points)/\(played)", "Score: \(points)/\(played)")
        }
        s.headline = s.t("\(points) de \(played)", "\(points) of \(played)")
        s.detail = ""
        try await s.say(s.t("Fin del juego. Acertaste \(points) de \(played).", "Game over. You got \(points) out of \(played)."))
    }

    static func flag(_ code: String) -> String {
        code.uppercased().unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }.map(String.init).joined()
    }

    static func pickStation(countryCode: String) async -> RadioStation? {
        let stations = (try? await RadioBrowserClient.shared.topStations(countryCode: countryCode, limit: 40)) ?? []
        return stations
            .filter { $0.streamURL != nil && !($0.codec ?? "").localizedCaseInsensitiveContains("HLS") }
            .prefix(25)
            .randomElement()
    }

    /// Espera a que la emisora empiece a sonar (máx. 8 s) para no contar el tiempo de carga.
    @MainActor
    static func waitUntilPlaying(_ player: RadioPlayer) async throws {
        for _ in 0..<27 {
            if player.isPlaying && !player.isBuffering { return }
            try await Task.sleep(for: .milliseconds(300))
        }
    }
}

/// Adivina la canción: avances de 30 s del ranking de Apple Music del país del usuario.
struct SongGuessGame: VoiceGame {
    static let rounds = 5
    static let listenSeconds = 15.0

    func play(_ s: GameSession) async throws {
        try await s.say(s.t(
            "Adivina la canción. Escucha \(Int(Self.listenSeconds)) segundos y di el título, o elige A, B o C.",
            "Guess the song. Listen for \(Int(Self.listenSeconds)) seconds, then say the title or pick A, B or C."))
        s.detail = s.t("Cargando canciones…", "Loading songs…")
        let country = Locale.current.region?.identifier ?? "US"
        guard let songs = try? await MusicPreviewClient.topSongs(country: country), songs.count >= 4 else {
            try await s.say(s.t("No pude cargar canciones. Revisa tu conexión a internet.",
                                "I couldn't load songs. Check your internet connection."))
            return
        }

        let player = AVPlayer()
        defer { player.pause() }
        var points = 0
        var played = 0
        var pool = songs.shuffled()
        for round in 1...Self.rounds {
            guard !pool.isEmpty else { break }
            let song = pool.removeFirst()
            let decoys = songs.filter { $0.id != song.id && GameText.clean($0.title) != GameText.clean(song.title) }
                .shuffled().prefix(2)
            let choices = ([song] + decoys).shuffled()

            s.headline = s.t("Ronda \(round) de \(Self.rounds)", "Round \(round) of \(Self.rounds)")
            s.detail = s.t("Escucha…", "Listen…")
            s.options = []
            s.visual = .emoji("🎧")
            try await s.sfx(.whoosh)
            player.replaceCurrentItem(with: AVPlayerItem(url: song.previewURL))
            player.play()
            try await Task.sleep(for: .seconds(Self.listenSeconds))
            player.pause()

            let labels = choices.map { s.t("\(GameText.clean($0.title)), de \($0.artist)", "\(GameText.clean($0.title)), by \($0.artist)") }
            s.detail = s.t("¿Qué canción es?", "Which song is it?")
            let prompt = s.t("¿Qué canción es? ", "Which song is it? ") + s.present(options: labels)
            let answer = try await s.ask(prompt)
            // Acepta la letra, el título o el título con el artista.
            let titles = choices.map { GameText.clean($0.title) }
            let index = answer.flatMap {
                GameText.option(from: $0, options: titles, language: s.language)
                    ?? GameText.option(from: $0, options: labels, language: s.language)
            }
            played += 1
            let reveal = s.t("\(GameText.clean(song.title)), de \(song.artist)", "\(GameText.clean(song.title)) by \(song.artist)")
            s.visual = .emoji("🎵")
            if let index, choices[index].id == song.id {
                points += 1
                try await s.cheer(s.t("Es \(reveal).", "It's \(reveal)."))
            } else {
                try await s.groan(s.t("Era \(reveal).", "It was \(reveal)."))
            }
            s.options = []
            s.score = s.t("Puntos: \(points)/\(played)", "Score: \(points)/\(played)")
        }
        s.headline = s.t("\(points) de \(played)", "\(points) of \(played)")
        s.detail = ""
        try await s.say(s.t("Fin del juego. Reconociste \(points) de \(played) canciones.",
                            "Game over. You recognized \(points) of \(played) songs."))
    }
}

/// Avances de canciones sin cuenta ni clave:
/// 1. Ranking "most played" de Apple Music del país (RSS público).
/// 2. iTunes Lookup API para obtener el `previewUrl` (30 s, AAC) de cada canción.
/// Spotify dejó de entregar `preview_url` a apps nuevas en nov. 2024, por eso se usa Apple.
enum MusicPreviewClient {
    struct Song: Hashable, Sendable, Codable {
        let id: Int
        let title: String
        let artist: String
        let previewURL: URL
        var appleMusicURL: URL? = nil
    }

    /// Descarga con límite de espera corto: el ranking de Apple a veces tarda más de 20 s o responde 504,
    /// y sin límite el juego se quedaba en «Cargando canciones…» más de un minuto.
    private static func fetch(_ url: URL, timeout: TimeInterval) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
            throw URLError(.badServerResponse)
        }
        return data
    }

    // MARK: Última lista que funcionó (si Apple falla, el juego arranca igual)

    private struct CachedSongs: Codable { let date: Date; let songs: [Song] }

    private static func cacheURL(_ country: String) -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("top-songs-\(country).json")
    }

    private static func cached(_ country: String) -> [Song]? {
        guard let data = try? Data(contentsOf: cacheURL(country)),
              let saved = try? JSONDecoder().decode(CachedSongs.self, from: data),
              Date().timeIntervalSince(saved.date) < 14 * 86_400 else { return nil }
        return saved.songs
    }

    private static func saveCache(_ songs: [Song], _ country: String) {
        guard let data = try? JSONEncoder().encode(CachedSongs(date: Date(), songs: songs)) else { return }
        try? data.write(to: cacheURL(country), options: .atomic)
    }

    private struct Feed: Decodable {
        struct Inner: Decodable { let results: [Entry] }
        struct Entry: Decodable { let id: String }
        let feed: Inner
    }

    private struct LookupResponse: Decodable {
        struct Item: Decodable {
            let trackId: Int?
            let trackName: String?
            let artistName: String?
            let previewUrl: String?
            let trackViewUrl: String?
            let kind: String?
        }
        let results: [Item]
    }

    /// Las más escuchadas del país. Si Apple falla o tarda, usa la última lista que funcionó (hasta 14 días).
    static func topSongs(country: String, limit: Int = 50) async throws -> [Song] {
        let cc = country.lowercased()
        if let fresh = try? await loadTopSongs(cc, limit: limit), fresh.count >= 4 {
            saveCache(fresh, cc)
            return fresh
        }
        if let saved = cached(cc), saved.count >= 4 { return saved }
        throw URLError(.cannotLoadFromNetwork)
    }

    private static func loadTopSongs(_ cc: String, limit: Int) async throws -> [Song] {
        // 1. Ranking del país (un solo intento: el dominio viejo redirige al mismo servidor).
        if let url = URL(string: "https://rss.marketingtools.apple.com/api/v2/\(cc)/music/most-played/\(limit)/songs.json"),
           let data = try? await fetch(url, timeout: 8),
           let ids = (try? JSONDecoder().decode(Feed.self, from: data))?.feed.results.map(\.id), !ids.isEmpty {
            var lookup = URLComponents(string: "https://itunes.apple.com/lookup")!
            lookup.queryItems = [
                URLQueryItem(name: "id", value: ids.joined(separator: ",")),
                URLQueryItem(name: "country", value: cc),
                URLQueryItem(name: "entity", value: "song"),
            ]
            let songs = parse(try await fetch(lookup.url!, timeout: 10))
            if songs.count >= 4 { return songs }
        }
        // 2. Respaldo: éxitos del catálogo.
        var search = URLComponents(string: "https://itunes.apple.com/search")!
        search.queryItems = [
            URLQueryItem(name: "term", value: "top hits"),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "\(limit)"),
            URLQueryItem(name: "country", value: cc),
        ]
        return parse(try await fetch(search.url!, timeout: 10))
    }

    /// Búsqueda en el catálogo de Apple Music (para el karaoke).
    static func search(term: String, country: String, limit: Int = 10) async throws -> [Song] {
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "\(limit)"),
            URLQueryItem(name: "country", value: country.lowercased()),
        ]
        return parse(try await fetch(components.url!, timeout: 10))
    }

    static func parse(_ data: Data) -> [Song] {
        guard let response = try? JSONDecoder().decode(LookupResponse.self, from: data) else { return [] }
        var seen = Set<Int>()
        return response.results.compactMap { item in
            guard item.kind == nil || item.kind == "song",
                  let id = item.trackId, let title = item.trackName, let artist = item.artistName,
                  let preview = item.previewUrl, let url = URL(string: preview),
                  seen.insert(id).inserted else { return nil }
            return Song(id: id, title: title, artist: artist, previewURL: url,
                        appleMusicURL: item.trackViewUrl.flatMap(URL.init(string:)))
        }
    }
}

/// Adivina la película (Film Quiz): suena un fragmento de la banda sonora (avance de 30 s de Apple Music) y hay que
/// adivinar la película. Las películas y el orden cambian en cada partida.
struct FilmQuizGame: VoiceGame {
    static let rounds = 6
    static let listenSeconds = 14.0

    func play(_ s: GameSession) async throws {
        let lang = s.language
        s.visual = .emoji("🎬")
        try await s.say(s.pick(
            ["¡Luces, cámara, música! Escucha la banda sonora y dime de qué película es.",
             "Adivina la película: suena un fragmento de una banda sonora famosa. ¿Sabes de qué película es?"],
            ["Lights, camera, music! Listen to the soundtrack and tell me the movie.",
             "Film Quiz: a famous soundtrack plays. Can you name the movie?"]))

        let player = AVPlayer()
        defer { player.pause() }
        let country = Locale.current.region?.identifier ?? "US"
        var points = 0
        var played = 0
        let library = FilmBank.all
        var films = library.shuffled()
        while played < Self.rounds, let film = films.popLast() {
            guard let clip = try? await MusicPreviewClient.search(term: film.searchTerm, country: country, limit: 3).first else { continue }
            let decoys = library.filter { $0.title(lang) != film.title(lang) }.shuffled().prefix(2)
            let choices = ([film] + decoys).shuffled()
            let labels = choices.map { $0.title(lang) }

            played += 1
            s.visual = .emoji("🎞️")
            s.headline = s.t("Escena \(played) de \(Self.rounds)", "Scene \(played) of \(Self.rounds)")
            s.detail = s.t("Escucha…", "Listen…")
            s.options = []
            try await s.sfx(.whoosh)
            player.replaceCurrentItem(with: AVPlayerItem(url: clip.previewURL))
            player.play()
            try await Task.sleep(for: .seconds(Self.listenSeconds))
            player.pause()

            s.detail = s.t("¿Qué película es?", "Which movie is it?")
            let answer = try await s.ask(s.t("¿Qué película es? ", "Which movie is it? ") + s.present(options: labels), timeout: 10)
            let index = answer.flatMap { GameText.option(from: $0, options: labels, language: lang) }
            s.visual = .emoji(film.emoji)
            if let index, choices[index].title(lang) == film.title(lang) {
                points += 1
                try await s.cheer(s.t("Es \(film.title(lang)).", "It's \(film.title(lang))."))
            } else {
                try await s.groan(s.t("Era \(film.title(lang)).", "It was \(film.title(lang))."))
            }
            s.options = []
            s.score = s.t("Puntos: \(points)/\(played)", "Score: \(points)/\(played)")
        }
        s.visual = .emoji(points >= played / 2 ? "🏆" : "🍿")
        s.headline = s.t("\(points) de \(played)", "\(points) of \(played)")
        s.detail = ""
        try await s.sfx(.fanfare)
        try await s.say(s.t("¡Corten! Reconociste \(points) de \(played) películas.", "Cut! You recognized \(points) of \(played) movies."))
    }
}

struct Film {
    let es: String
    let en: String
    let searchTerm: String
    let emoji: String

    func title(_ language: GameLanguage) -> String { language == .es ? es : en }
}

enum FilmBank {
    /// Banco del código + archivo `films.json` (sin duplicados).
    static var all: [Film] {
        var seen = Set<String>()
        return (films + KnowledgeBase.films).filter { seen.insert(GameText.normalize($0.en)).inserted }
    }

    static let films: [Film] = [
        Film(es: "Star Wars", en: "Star Wars", searchTerm: "Star Wars Main Title John Williams", emoji: "⭐️"),
        Film(es: "Parque Jurásico", en: "Jurassic Park", searchTerm: "Jurassic Park Theme John Williams", emoji: "🦖"),
        Film(es: "Harry Potter", en: "Harry Potter", searchTerm: "Hedwig's Theme John Williams", emoji: "🪄"),
        Film(es: "Titanic", en: "Titanic", searchTerm: "My Heart Will Go On Celine Dion", emoji: "🚢"),
        Film(es: "Rocky", en: "Rocky", searchTerm: "Gonna Fly Now Bill Conti", emoji: "🥊"),
        Film(es: "Piratas del Caribe", en: "Pirates of the Caribbean", searchTerm: "He's a Pirate Klaus Badelt", emoji: "🏴‍☠️"),
        Film(es: "El rey león", en: "The Lion King", searchTerm: "Circle of Life Lion King", emoji: "🦁"),
        Film(es: "Frozen", en: "Frozen", searchTerm: "Let It Go Idina Menzel", emoji: "❄️"),
        Film(es: "Top Gun", en: "Top Gun", searchTerm: "Danger Zone Kenny Loggins", emoji: "✈️"),
        Film(es: "Los cazafantasmas", en: "Ghostbusters", searchTerm: "Ghostbusters Ray Parker Jr", emoji: "👻"),
        Film(es: "Misión imposible", en: "Mission: Impossible", searchTerm: "Mission Impossible Theme Lalo Schifrin", emoji: "🕶️"),
        Film(es: "Volver al futuro", en: "Back to the Future", searchTerm: "Back to the Future Alan Silvestri", emoji: "⏰"),
        Film(es: "Indiana Jones", en: "Indiana Jones", searchTerm: "Raiders March John Williams", emoji: "🤠"),
        Film(es: "Tiburón", en: "Jaws", searchTerm: "Jaws Main Title John Williams", emoji: "🦈"),
        Film(es: "Toy Story", en: "Toy Story", searchTerm: "You've Got a Friend in Me Randy Newman", emoji: "🤠"),
        Film(es: "Encanto", en: "Encanto", searchTerm: "We Don't Talk About Bruno Encanto", emoji: "🦋"),
        Film(es: "Coco", en: "Coco", searchTerm: "Remember Me Coco soundtrack", emoji: "💀"),
        Film(es: "La pantera rosa", en: "The Pink Panther", searchTerm: "The Pink Panther Theme Henry Mancini", emoji: "🐾"),
        Film(es: "Interestelar", en: "Interstellar", searchTerm: "Cornfield Chase Hans Zimmer", emoji: "🪐"),
        Film(es: "Gladiador", en: "Gladiator", searchTerm: "Now We Are Free Gladiator Hans Zimmer", emoji: "🗡️"),
        Film(es: "Shrek", en: "Shrek", searchTerm: "All Star Smash Mouth", emoji: "🧅"),
        Film(es: "Fiebre de sábado por la noche", en: "Saturday Night Fever", searchTerm: "Stayin' Alive Bee Gees", emoji: "🪩"),
        Film(es: "Grease", en: "Grease", searchTerm: "You're the One That I Want Grease", emoji: "🎸"),
        Film(es: "Barbie", en: "Barbie", searchTerm: "Dance the Night Dua Lipa", emoji: "💖"),
        Film(es: "El padrino", en: "The Godfather", searchTerm: "The Godfather Love Theme Nino Rota", emoji: "🌹"),
        Film(es: "Superman", en: "Superman", searchTerm: "Superman March John Williams", emoji: "🦸"),
    ]
}
