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
            guard let station = await Self.pickStation(countryCode: correct) else { continue }
            let choices = ([correct] + Self.countries.filter { $0 != correct }.shuffled().prefix(2)).shuffled()

            s.headline = s.t("Ronda \(round) de \(Self.rounds)", "Round \(round) of \(Self.rounds)")
            s.detail = s.t("Escucha…", "Listen…")
            s.options = []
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
            if let index, choices[index] == correct {
                points += 1
                try await s.say(s.t("¡Correcto! Era \(reveal).", "Correct! It was \(reveal)."))
            } else {
                try await s.say(s.t("No. Era \(reveal).", "No. It was \(reveal)."))
            }
            s.options = []
            s.score = s.t("Puntos: \(points)/\(played)", "Score: \(points)/\(played)")
        }
        s.headline = s.t("\(points) de \(played)", "\(points) of \(played)")
        s.detail = ""
        try await s.say(s.t("Fin del juego. Acertaste \(points) de \(played).", "Game over. You got \(points) out of \(played)."))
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
            if let index, choices[index].id == song.id {
                points += 1
                try await s.say(s.t("¡Sí! Es \(reveal).", "Yes! It's \(reveal)."))
            } else {
                try await s.say(s.t("No. Era \(reveal).", "No. It was \(reveal)."))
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
    struct Song: Hashable, Sendable {
        let id: Int
        let title: String
        let artist: String
        let previewURL: URL
        var appleMusicURL: URL? = nil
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

    static func topSongs(country: String, limit: Int = 50) async throws -> [Song] {
        let cc = country.lowercased()
        var ids: [String] = []
        for host in ["rss.marketingtools.apple.com", "rss.applemarketingtools.com"] {
            guard let url = URL(string: "https://\(host)/api/v2/\(cc)/music/most-played/\(limit)/songs.json"),
                  let response = try? await URLSession.shared.data(from: url),
                  let feed = try? JSONDecoder().decode(Feed.self, from: response.0) else { continue }
            ids = feed.feed.results.map(\.id)
            if !ids.isEmpty { break }
        }

        var components: URLComponents
        if ids.isEmpty {
            components = URLComponents(string: "https://itunes.apple.com/search")!
            components.queryItems = [
                URLQueryItem(name: "term", value: "top hits"),
                URLQueryItem(name: "media", value: "music"),
                URLQueryItem(name: "entity", value: "song"),
                URLQueryItem(name: "limit", value: "\(limit)"),
                URLQueryItem(name: "country", value: cc),
            ]
        } else {
            components = URLComponents(string: "https://itunes.apple.com/lookup")!
            components.queryItems = [
                URLQueryItem(name: "id", value: ids.joined(separator: ",")),
                URLQueryItem(name: "country", value: cc),
                URLQueryItem(name: "entity", value: "song"),
            ]
        }
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        return parse(data)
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
        let (data, _) = try await URLSession.shared.data(from: components.url!)
        return parse(data)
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
