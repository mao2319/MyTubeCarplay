import AVFoundation
import Foundation

// MARK: - Chistes

struct Joke: Equatable {
    let setup: String
    let punchline: String
}

/// El asistente cuenta chistes (se puede adivinar el remate) y también escucha los del conductor.
struct JokesGame: VoiceGame {
    func play(_ s: GameSession) async throws {
        var pool = KnowledgeBase.jokes(s.language).shuffled()
        guard !pool.isEmpty else { return }
        var told = 0
        s.visual = .emoji("🎤")
        s.headline = s.t("¡Hora de reír!", "Time to laugh!")
        try await s.say(s.pick(["¡Bienvenidos al show de los chistes! Si sabes el remate, dilo.", "¡A reír! Intenta adivinar cada remate."],
                               ["Welcome to the comedy show! If you know the punchline, say it.", "Let's laugh! Try to guess each punchline."]))

        while let joke = pool.popLast() {
            s.visual = .emoji("🤔")
            s.options = []
            s.headline = joke.setup
            s.detail = s.t("¿Sabes el remate?", "Know the punchline?")
            let guess = try await s.ask(joke.setup, timeout: 4)

            s.visual = .emoji("😂")
            s.headline = joke.punchline
            s.detail = joke.setup
            if let guess, Self.matches(guess, joke.punchline) {
                try await s.cheer(joke.punchline)
            } else {
                try await s.say(joke.punchline)
            }
            try await s.sfx(.fanfare)
            told += 1
            s.score = s.t("Chistes: \(told)", "Jokes: \(told)")

            s.detail = s.t("Di «otro», «yo cuento uno» o «salir»", "Say “another”, “my turn” or “quit”")
            s.options = [s.t("Otro chiste", "Another joke"), s.t("Yo cuento uno", "My turn"), s.t("Salir", "Quit")]
            let answer = try await s.ask(s.pick(["¿Otro, o cuentas tú uno?", "¿Quieres otro, o te animas a contar uno?"],
                                                ["Another one, or your turn?", "Want another, or will you tell one?"]), timeout: 7)
            s.options = []
            let text = GameText.normalize(answer ?? "")
            if Self.wantsTurn(text) {
                try await listenToPlayer(s)
            } else if text == "no" || text.hasPrefix("no ") {
                break
            }
        }
        s.visual = .emoji("👏")
        s.headline = s.t("¡Gracias por reír!", "Thanks for laughing!")
        s.detail = ""
        try await s.say(s.t("¡Hasta el próximo chiste!", "Until the next joke!"))
    }

    private func listenToPlayer(_ s: GameSession) async throws {
        s.visual = .emoji("👂")
        s.headline = s.t("Te escucho…", "I'm listening…")
        let told = try await s.ask(s.t("¡Venga! Cuéntame tu chiste.", "Go ahead! Tell me your joke."), timeout: 25)
        guard told != nil else {
            try await s.say(s.t("No te escuché. ¡Sigo yo!", "I didn't hear you. My turn!"))
            return
        }
        s.visual = .emoji("🤣")
        try await s.sfx(.fanfare)
        try await s.say(s.pick(["¡Jajaja! ¡Qué buen chiste!", "¡Jajaja! Ese me lo guardo.", "¡Buenísimo! Casi se me salta un tornillo."],
                               ["Ha ha ha! Great joke!", "Ha ha! I'm keeping that one.", "Love it! I almost blew a fuse."]))
    }

    static func wantsTurn(_ normalized: String) -> Bool {
        ["yo cuento", "cuento yo", "te cuento", "mi turno", "cuento uno", "my turn", "i tell", "i ll tell"].contains { normalized.contains($0) }
    }

    /// Adivinó si dijo al menos la mitad de las palabras importantes del remate.
    static func matches(_ guess: String, _ punchline: String) -> Bool {
        let important = Set(GameText.normalize(punchline).split(separator: " ").map(String.init).filter { $0.count >= 4 })
        guard !important.isEmpty else { return GameText.normalize(guess) == GameText.normalize(punchline) }
        let said = Set(GameText.normalize(guess).split(separator: " ").map(String.init))
        return Double(important.intersection(said).count) >= Double(important.count) / 2
    }
}

// MARK: - Audiolibros

struct Audiobook: Equatable {
    let id: String
    let title: String
    let author: String
    let emoji: String
}

/// Audiolibros de dominio público de LibriVox (grabados por voluntarios), alojados en archive.org.
enum AudiobookLibrary {
    private struct FileList: Decodable {
        struct Item: Decodable {
            let name: String
            let format: String?
        }
        let result: [Item]
    }

    /// Capítulos (MP3) de un libro, en orden.
    static func chapters(of id: String) async -> [URL] {
        guard let url = URL(string: "https://archive.org/metadata/\(id)/files"),
              let response = try? await URLSession.shared.data(from: url) else { return [] }
        return parse(response.0, id: id)
    }

    static func parse(_ data: Data, id: String) -> [URL] {
        guard let list = try? JSONDecoder().decode(FileList.self, from: data),
              let base = URL(string: "https://archive.org/download/\(id)") else { return [] }
        return list.result
            .filter { $0.format == "64Kbps MP3" }
            .map(\.name)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { base.appendingPathComponent($0) }
    }

    /// "la isla del tesoro", "algo de Julio Verne" → libro.
    static func find(_ spoken: String, in books: [Audiobook]) -> Audiobook? {
        let words = Set(GameText.normalize(spoken).split(separator: " ").map(String.init).filter { $0.count >= 4 })
        var best: Audiobook?
        var bestCount = 0
        for book in books {
            let terms = Set(GameText.normalize("\(book.title) \(book.author)").split(separator: " ").map(String.init))
            let count = terms.intersection(words).count
            if count > bestCount {
                best = book
                bestCount = count
            }
        }
        return best
    }

    static func savedChapter(_ id: String) -> Int { UserDefaults.standard.integer(forKey: "audiobook.\(id)") }
    static func save(chapter: Int, of id: String) { UserDefaults.standard.set(chapter, forKey: "audiobook.\(id)") }
}

struct AudiobooksGame: VoiceGame {
    private enum Outcome { case advance, previous, otherBook }

    func play(_ s: GameSession) async throws {
        let books = KnowledgeBase.audiobooks(s.language)
        guard !books.isEmpty else { return }
        let player = AVPlayer()
        defer { player.pause() }

        while let book = try await chooseBook(s, books) {
            s.visual = .emoji(book.emoji)
            s.headline = book.title
            s.detail = s.t("Abriendo el libro…", "Opening the book…")
            s.options = []
            let chapters = await AudiobookLibrary.chapters(of: book.id)
            try Task.checkCancellation()
            if chapters.isEmpty {
                try await s.say(s.t("No pude abrir ese libro. Revisa tu conexión y elige otro.", "I couldn't open that book. Check your connection and pick another."))
            } else {
                try await read(book, chapters, player, s)
            }
        }
    }

    private func chooseBook(_ s: GameSession, _ books: [Audiobook]) async throws -> Audiobook? {
        await s.voice.prepare(language: s.language)
        for _ in 0..<3 {
            let picks = Array(books.shuffled().prefix(4))
            let titles = picks.map(\.title)
            s.visual = .emoji("🎧")
            s.score = ""
            s.headline = s.t("¿Qué libro escuchamos?", "Which book shall we hear?")
            s.detail = s.t("Di un título, un autor o «sorpréndeme»", "Say a title, an author or “surprise me”")
            let spoken = s.present(options: titles)
            let answer = try await s.ask(s.t("¿Qué libro quieres? Por ejemplo: ", "Which book would you like? For example: ") + spoken, timeout: 9)
            s.options = []
            guard let answer else { continue }
            let text = GameText.normalize(answer)
            if ["sorprende", "cualquiera", "surprise", "any"].contains(where: { text.contains($0) }) { return books.randomElement() }
            if let found = AudiobookLibrary.find(answer, in: books) { return found }
            if let option = GameText.option(from: answer, options: titles, language: s.language) { return picks[option] }
            try await s.say(s.t("No tengo ese libro. Te propongo otros.", "I don't have that one. Here are some others."))
        }
        try await s.say(s.t("Cuando quieras, aquí están los libros.", "The books are here whenever you want."))
        return nil
    }

    /// Lee desde el último capítulo escuchado hasta el final o hasta que se pida otro libro.
    private func read(_ book: Audiobook, _ chapters: [URL], _ player: AVPlayer, _ s: GameSession) async throws {
        let saved = AudiobookLibrary.savedChapter(book.id)
        var index = chapters.indices.contains(saved) ? saved : 0
        try await s.say(s.t("\(book.title), de \(book.author). Capítulo \(index + 1).", "\(book.title), by \(book.author). Chapter \(index + 1)."))
        while index < chapters.count {
            AudiobookLibrary.save(chapter: index, of: book.id)
            s.score = s.t("Capítulo \(index + 1) de \(chapters.count)", "Chapter \(index + 1) of \(chapters.count)")
            s.detail = book.author
            let outcome = try await playChapter(chapters[index], player, s)
            switch outcome {
            case .advance: index += 1
            case .previous: index = max(0, index - 1)
            case .otherBook: return
            }
        }
        AudiobookLibrary.save(chapter: 0, of: book.id)
        try await s.say(s.t("Fin del libro.", "The end."))
    }

    /// Reproduce un capítulo con el micrófono apagado; los controles se tocan en pantalla.
    private func playChapter(_ url: URL, _ player: AVPlayer, _ s: GameSession) async throws -> Outcome {
        let pause = s.t("Pausar", "Pause"), resume = s.t("Continuar", "Resume")
        let next = s.t("Siguiente capítulo", "Next chapter"), previous = s.t("Capítulo anterior", "Previous chapter")
        let other = s.t("Otro libro", "Another book"), quit = s.t("Salir", "Quit")
        let again = s.t("repetir", "repeat")
        AudioSessionManager.configure()
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        player.play()
        defer { player.pause() }
        var playing = true

        while true {
            s.options = [playing ? pause : resume, next, previous, other, quit]
            let tapped = await s.voice.listen(timeout: 2, useMicrophone: false) ?? ""
            try Task.checkCancellation()
            if tapped == pause {
                player.pause()
                playing = false
            } else if tapped == resume {
                player.play()
                playing = true
            } else if tapped == next {
                return .advance
            } else if tapped == previous {
                return .previous
            } else if tapped == other {
                return .otherBook
            } else if tapped == quit {
                throw CancellationError()
            } else if tapped == again {
                _ = await player.seek(to: .zero)
                player.play()
                playing = true
            }
            if item.status == .failed {
                try await s.say(s.t("No pude reproducir este capítulo.", "I couldn't play this chapter."))
                return .otherBook
            }
            let length = item.duration.seconds
            if length.isFinite, length > 1, player.currentTime().seconds >= length - 0.6 { return .advance }
        }
    }
}
