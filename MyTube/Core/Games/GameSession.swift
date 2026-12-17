import Foundation
import SwiftUI

/// Juegos y experiencias de voz (iPhone y CarPlay).
enum GameKind: String, CaseIterable, Identifiable, Sendable {
    case trivia, millionaire, genie, hangman, song, film, radio, animals, ispy, boom, rps, words, jokes, audiobooks
    case karaoke, assistant

    var id: String { rawValue }

    /// Juegos de la sección Juegos (karaoke y el asistente tienen su propio acceso).
    static var games: [GameKind] { allCases.filter { $0 != .karaoke && $0 != .assistant } }

    var title: String {
        switch self {
        case .trivia: String(localized: "Trivia en familia")
        case .millionaire: String(localized: "Rumbo al billón")
        case .genie: String(localized: "Genio adivino")
        case .hangman: String(localized: "Ahorcado")
        case .song: String(localized: "Adivina la canción")
        case .film: String(localized: "Adivina la película")
        case .radio: String(localized: "Adivina la emisora")
        case .animals: String(localized: "Detective de animales")
        case .ispy: String(localized: "Veo veo")
        case .boom: String(localized: "Boom")
        case .rps: String(localized: "Piedra, papel o tijera")
        case .words: String(localized: "Palabras encadenadas")
        case .jokes: String(localized: "Chistes")
        case .audiobooks: String(localized: "Audiolibros")
        case .karaoke: String(localized: "Karaoke")
        case .assistant: String(localized: "Let's Go")
        }
    }

    var subtitle: String {
        switch self {
        case .trivia: String(localized: "Gira la ruleta y responde")
        case .millionaire: String(localized: "15 preguntas hasta el billón")
        case .genie: String(localized: "Piensa en un personaje y lo adivino")
        case .hangman: String(localized: "Di letras antes de que se complete el dibujo")
        case .song: String(localized: "15 segundos para reconocerla")
        case .film: String(localized: "Adivina la película por su música")
        case .radio: String(localized: "¿De qué país es la emisora?")
        case .animals: String(localized: "Pistas, sonidos y 10 animales")
        case .ispy: String(localized: "Una cosita que empieza con…")
        case .boom: String(localized: "Cálculo mental a contrarreloj")
        case .rps: String(localized: "Al mejor de 5 contra el asistente")
        case .words: String(localized: "Encadena palabras contra el asistente")
        case .jokes: String(localized: "Adivina el remate o cuenta el tuyo")
        case .audiobooks: String(localized: "Clásicos narrados, capítulo a capítulo")
        case .karaoke: String(localized: "Canta cualquier canción de Apple Music")
        case .assistant: String(localized: "Abre apps y juegos con tu voz")
        }
    }

    /// Nombres alternativos para abrir el juego por voz.
    var aliases: [String] {
        switch self {
        case .trivia: ["trivia", "preguntados", "preguntas", "ruleta", "quiz"]
        case .millionaire: ["rumbo al billon", "billon", "billonario", "millonario", "millon", "billionaire", "billion", "road to a billion"]
        case .genie: ["genio", "adivino", "akinator", "adivina el personaje", "personaje", "genie", "mind genie"]
        case .hangman: ["ahorcado", "el ahorcado", "hangman"]
        case .song: ["adivina la cancion", "cancion", "canciones", "guess the song", "song"]
        case .film: ["adivina la pelicula", "pelicula", "peliculas", "bandas sonoras", "film quiz", "guess the movie", "movie", "movies", "film"]
        case .radio: ["adivina la emisora", "adivina la radio", "guess the station", "guess the radio"]
        case .animals: ["detective de animales", "animales", "animal detective", "animals"]
        case .ispy: ["veo veo", "i spy", "ispy"]
        case .boom: ["boom", "bum", "calculo", "matematicas", "tablas", "math"]
        case .rps: ["piedra papel o tijera", "piedra papel tijera", "piedra", "rock paper scissors", "rock paper"]
        case .words: ["palabras encadenadas", "encadenadas", "word chain", "words"]
        case .jokes: ["chistes", "chiste", "cuentame un chiste", "jokes", "joke", "tell me a joke"]
        case .audiobooks: ["audiolibros", "audiolibro", "audio libros", "audio libro", "audiobooks", "audiobook", "audio books"]
        case .karaoke: ["karaoke", "cantar", "sing"]
        case .assistant: []
        }
    }

    var colorHexes: [String] {
        switch self {
        case .trivia: ["#7B5CFF", "#3A2FB8"]
        case .millionaire: ["#3B1E8F", "#07051F"]
        case .genie: ["#8E2DE2", "#4A00E0"]
        case .hangman: ["#5B6CFF", "#2B2F8F"]
        case .song: ["#FF4FA3", "#B05CFF"]
        case .film: ["#2C2C2E", "#000000"]
        case .radio: ["#FF7A45", "#C2187A"]
        case .animals: ["#34C759", "#0F7A4E"]
        case .ispy: ["#3FD0FF", "#1E6FD9"]
        case .boom: ["#FF453A", "#FF9F0A"]
        case .rps: ["#FFB340", "#FF6A00"]
        case .words: ["#00C7BE", "#0A7D8C"]
        case .jokes: ["#FFD53D", "#FF9500"]
        case .audiobooks: ["#FFB35C", "#E8590C"]
        case .karaoke: ["#FF3B6B", "#FF9F0A"]
        case .assistant: ["#F23D5C", "#7B2FF7"]
        }
    }

    var gradient: LinearGradient {
        LinearGradient(colors: colorHexes.map { Color(hex: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    @MainActor
    func makeGame() -> any VoiceGame {
        switch self {
        case .trivia: return TriviaGame()
        case .millionaire: return MillionaireGame()
        case .genie: return GenieGame()
        case .hangman: return HangmanGame()
        case .song: return SongGuessGame()
        case .film: return FilmQuizGame()
        case .radio: return RadioGuessGame()
        case .animals: return AnimalDetectiveGame()
        case .ispy: return ISpyGame()
        case .boom: return BoomGame()
        case .rps: return RockPaperScissorsGame()
        case .words: return WordChainGame()
        case .jokes: return JokesGame()
        case .audiobooks: return AudiobooksGame()
        case .karaoke: return KaraokeGame()
        case .assistant: return AssistantGame()
        }
    }
}

/// Un juego de voz: corre como una conversación (decir → escuchar → responder) hasta terminar.
@MainActor
protocol VoiceGame {
    func play(_ session: GameSession) async throws
}

/// Ilustración en vivo de cada juego (iPhone y CarPlay).
enum GameVisual: Equatable {
    case none
    case hangman(misses: Int, maxMisses: Int)
    /// Ruleta de categorías: `spin` cambia en cada giro para animar; `selected` es donde se detiene.
    case wheel(slices: [WheelSlice], selected: Int, spin: Int)
    /// Cuenta regresiva hasta `deadline`.
    case countdown(deadline: Date, total: Double)
    /// Escalera de premios: nivel actual (0…14) y niveles seguros.
    case ladder(level: Int)
    /// Dos jugadas enfrentadas (piedra, papel o tijera).
    case duel(player: String?, cpu: String?)
    /// Emoji grande (animales, pistas, resultados).
    case emoji(String)
    /// Bola de cristal con la confianza del genio (0…1).
    case crystal(confidence: Double)
    /// Pistas reveladas.
    case clues([String])
    /// Concurso de TV: escenario, pregunta, barras de respuesta y escalera de premios.
    case quizShow(QuizShowState)
    /// Planeta girando (cargando una emisora del mundo).
    case globe
    /// Radio sonando con ondas animadas.
    case radioOn
    /// Cinta de animales que corre mientras se dan pistas y se detiene en el animal al revelar.
    case animalCase(clues: [String], reveal: String?)
    /// Bomba de "Boom" con mecha, cuenta regresiva, racha y vidas.
    case bomb(BombState)
    /// Ojos que parpadean y miran a los lados (Veo veo) con las pistas debajo.
    case spyEyes(hints: [String])
}

struct QuizShowState: Equatable {
    var question: String
    var options: [String]
    /// Opciones visibles (después del 50:50 quedan dos).
    var visible: [Int]
    /// Respuesta fijada por el jugador (se ilumina mientras suena el suspenso).
    var selected: Int?
    /// Respuesta correcta revelada.
    var correct: Int?
    /// Nivel actual (0…14).
    var level: Int
    var prize: String
    /// Comodines disponibles: "50", "friend", "audience".
    var lifelines: [String]
    /// Porcentajes del público, si se usó.
    var audience: [Int: Int] = [:]
}

struct BombState: Equatable {
    var problem: String
    var deadline: Date
    var total: Double
    var exploded: Bool
    var streak: Int
    var lives: Int
    var score: Int
}

struct WheelSlice: Equatable, Hashable {
    let name: String
    let symbol: String
    let colorHex: String
}

/// Estado de una partida, compartido por la pantalla del iPhone y la de CarPlay.
@MainActor
final class GameSession: ObservableObject, Identifiable {
    let id = UUID()
    let kind: GameKind
    let language: GameLanguage
    /// Dónde se inició (para abrir el karaoke o una app en la misma pantalla).
    let origin: KaraokePick.Origin
    let voice = VoiceEngine()

    @Published var headline = ""
    @Published var detail = ""
    @Published var options: [String] = []
    @Published var score = ""
    @Published var visual: GameVisual = .none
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
        WebPlayback.shared.pause()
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
        SoundFX.shared.stop()
    }

    // MARK: - API para los juegos

    func t(_ es: String, _ en: String) -> String { language.t(es, en) }

    /// Frase al azar para que el asistente no suene repetitivo.
    func pick(_ es: [String], _ en: [String]) -> String {
        (language == .es ? es : en).randomElement() ?? ""
    }

    func say(_ text: String) async throws {
        try Task.checkCancellation()
        await voice.speak(text)
        try Task.checkCancellation()
    }

    func sfx(_ effect: SoundFX.Effect) async throws {
        try Task.checkCancellation()
        await SoundFX.shared.play(effect)
        try Task.checkCancellation()
    }

    /// Celebra un acierto con sonido y una frase variada.
    func cheer(_ extra: String = "") async throws {
        try await sfx(.correct)
        let base = pick(["¡Correcto!", "¡Eso es!", "¡Muy bien!", "¡Exacto!", "¡Bravo!", "¡Lo tienes!"],
                        ["Correct!", "That's it!", "Nice!", "Exactly!", "Well done!", "You got it!"])
        try await say(extra.isEmpty ? base : "\(base) \(extra)")
    }

    /// Lamenta un error con sonido y una frase variada.
    func groan(_ extra: String = "") async throws {
        try await sfx(.wrong)
        let base = pick(["¡Uy, no!", "Casi…", "Esa no era.", "¡Nooo!", "Incorrecto."],
                        ["Oops, no!", "So close…", "Not that one.", "Nope!", "Incorrect."])
        try await say(extra.isEmpty ? base : "\(base) \(extra)")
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

    /// Pregunta de sí o no. Devuelve nil si no se entendió.
    func confirm(_ prompt: String, timeout: TimeInterval = 7) async throws -> Bool? {
        guard let answer = try await ask(prompt, timeout: timeout) else { return nil }
        return GameText.yesNo(from: answer, language: language)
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
        language == .es ? ["salir", "terminar", "termina", "parar", "basta", "fin", "adios", "salir del juego"]
                        : ["quit", "stop", "exit", "end game", "goodbye", "bye"]
    }

    private var repeatWords: Set<String> {
        language == .es ? ["repetir", "repite", "otra vez", "como", "que", "no escuche", "repite la pregunta"]
                        : ["repeat", "again", "say again", "what", "pardon", "sorry", "repeat the question"]
    }
}

/// Una sola partida activa a la vez, iniciada desde el iPhone, CarPlay o Siri.
@MainActor
final class GameCenter: ObservableObject {
    static let shared = GameCenter()

    @Published private(set) var active: GameSession?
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
