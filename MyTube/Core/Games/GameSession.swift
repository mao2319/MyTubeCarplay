import Foundation
import SwiftUI

/// Juegos disponibles en la sección Juegos (iPhone y CarPlay).
enum GameKind: String, CaseIterable, Identifiable, Sendable {
    case hangman, radio, song, trivia, words, karaoke

    /// Juegos de la sección Juegos (el karaoke tiene su propia sección).
    static var games: [GameKind] { allCases.filter { $0 != .karaoke } }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hangman: String(localized: "Ahorcado")
        case .radio: String(localized: "Adivina la radio")
        case .song: String(localized: "Adivina la canción")
        case .trivia: String(localized: "Trivia en familia")
        case .words: String(localized: "Palabras encadenadas")
        case .karaoke: String(localized: "Karaoke")
        }
    }

    var subtitle: String {
        switch self {
        case .hangman: String(localized: "Di letras hasta descubrir la palabra")
        case .radio: String(localized: "¿De qué país es la emisora?")
        case .song: String(localized: "15 segundos para reconocerla")
        case .trivia: String(localized: "Preguntas para todo el auto")
        case .words: String(localized: "Encadena palabras contra My Tube")
        case .karaoke: String(localized: "Canta cualquier canción de Apple Music")
        }
    }

    var symbol: String {
        switch self {
        case .hangman: "textformat.abc"
        case .radio: "globe.americas.fill"
        case .song: "music.note"
        case .trivia: "questionmark.bubble.fill"
        case .words: "link"
        case .karaoke: "music.mic"
        }
    }

    var colorHexes: [String] {
        switch self {
        case .hangman: ["#5B6CFF", "#3A2FB8"]
        case .radio: ["#FF7A45", "#C2187A"]
        case .song: ["#FF4FA3", "#B05CFF"]
        case .trivia: ["#34C759", "#0F8A6B"]
        case .words: ["#3FD0FF", "#1E6FD9"]
        case .karaoke: ["#FF3B6B", "#FF9F0A"]
        }
    }

    var gradient: LinearGradient {
        LinearGradient(colors: colorHexes.map { Color(hex: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    @MainActor
    func makeGame() -> any VoiceGame {
        switch self {
        case .hangman: return HangmanGame()
        case .radio: return RadioGuessGame()
        case .song: return SongGuessGame()
        case .trivia: return TriviaGame()
        case .words: return WordChainGame()
        case .karaoke: return KaraokeGame()
        }
    }
}

/// Un juego de voz: corre como una conversación (decir → escuchar → responder) hasta terminar.
@MainActor
protocol VoiceGame {
    func play(_ session: GameSession) async throws
}

/// Estado de una partida, compartido por la pantalla del iPhone y la de CarPlay.
@MainActor
final class GameSession: ObservableObject, Identifiable {
    let id = UUID()
    let kind: GameKind
    let language: GameLanguage
    /// Dónde se inició (para abrir el karaoke en la misma pantalla).
    let origin: KaraokePick.Origin
    let voice = VoiceEngine()

    @Published var headline = ""
    @Published var detail = ""
    @Published var options: [String] = []
    @Published var score = ""
    @Published private(set) var isFinished = false
    /// Canción elegida en el karaoke: el reproductor (iPhone o CarPlay) la abre.
    @Published var karaokePick: KaraokePick? {
        didSet { if let karaokePick { GameCenter.shared.karaokeToPlay = karaokePick } }
    }

    private var task: Task<Void, Never>?

    init(kind: GameKind, language: GameLanguage, origin: KaraokePick.Origin = .phone) {
        self.kind = kind
        self.language = language
        self.origin = origin
        headline = kind.title
    }

    func start() {
        guard task == nil, !isFinished else { return }
        RadioPlayer.shared.pause()
        task = Task { [weak self] in
            guard let self else { return }
            await self.voice.prepare(language: self.language)
            do {
                try await self.kind.makeGame().play(self)
            } catch {
                // Cancelado (Salir) o error de red: se cierra la partida.
            }
            self.finish()
        }
    }

    func stop() {
        task?.cancel()
        finish()
    }

    private func finish() {
        guard !isFinished else { return }
        isFinished = true
        options = []
        voice.stop()
    }

    // MARK: - API para los juegos

    func t(_ es: String, _ en: String) -> String { language.t(es, en) }

    func say(_ text: String) async throws {
        try Task.checkCancellation()
        await voice.speak(text)
        try Task.checkCancellation()
    }

    /// Dice la pregunta y escucha. Entiende "repetir" y "salir" en cualquier momento.
    /// Devuelve nil si no hubo respuesta a tiempo.
    func ask(_ prompt: String, timeout: TimeInterval = 8) async throws -> String? {
        var repeats = 0
        while true {
            try await say(prompt)
            let answer = await voice.listen(timeout: timeout)
            try Task.checkCancellation()
            guard let answer, !answer.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            let normalized = GameText.normalize(answer)
            if quitWords.contains(normalized) { throw CancellationError() }
            if repeatWords.contains(normalized), repeats < 3 {
                repeats += 1
                continue
            }
            return answer
        }
    }

    /// Botón "Repetir" en pantalla (iPhone o CarPlay).
    func repeatPrompt() {
        voice.submit(t("repetir", "repeat"))
    }

    /// Opciones A/B/C en pantalla y en voz: "A, Brasil. B, Japón. C, Francia."
    func present(options labels: [String]) -> String {
        options = zip(GameText.optionLetters, labels).map { "\($0). \($1)" }
        return zip(GameText.optionLetters, labels).map { "\($0), \($1)." }.joined(separator: " ")
    }

    private var quitWords: Set<String> {
        language == .es ? ["salir", "terminar", "termina", "parar", "para", "basta", "fin", "adios"]
                        : ["quit", "stop", "exit", "end game", "goodbye", "bye"]
    }

    private var repeatWords: Set<String> {
        language == .es ? ["repetir", "repite", "otra vez", "como", "que", "no escuche"]
                        : ["repeat", "again", "say again", "what", "pardon", "sorry"]
    }
}

/// Una sola partida activa a la vez, iniciada desde el iPhone, CarPlay o Siri.
@MainActor
final class GameCenter: ObservableObject {
    static let shared = GameCenter()

    @Published private(set) var active: GameSession?
    /// Juego pedido por Siri / Atajos para abrir en el iPhone.
    @Published var pendingLaunch: GameKind?
    /// Canción de karaoke lista para reproducir.
    @Published var karaokeToPlay: KaraokePick?

    @discardableResult
    func start(_ kind: GameKind, origin: KaraokePick.Origin = .phone) -> GameSession {
        active?.stop()
        let session = GameSession(kind: kind, language: GameLanguage.current, origin: origin)
        active = session
        session.start()
        return session
    }

    func stop() {
        active?.stop()
        active = nil
    }
}
