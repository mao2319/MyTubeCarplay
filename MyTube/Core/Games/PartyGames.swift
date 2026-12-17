import Foundation

// MARK: - Veo veo

/// Veo veo pensado para el viaje: el asistente "ve" algo del auto, la carretera o el cielo,
/// dice la letra inicial y da pistas (color, dónde está, para qué sirve, cuántas letras).
struct ISpyGame: VoiceGame {
    static let rounds = 5

    func play(_ s: GameSession) async throws {
        let lang = s.language
        var points = 0
        let things = Array(ISpyBank.all.shuffled().prefix(Self.rounds))
        s.visual = .spyEyes(hints: [])
        try await s.say(s.t("¡Juguemos veo veo! Yo veo algo dentro o fuera del auto y tú adivinas qué es.",
                            "Let's play I spy! I see something inside or outside the car and you guess what it is."))

        for (round, thing) in things.enumerated() {
            let name = thing.name(lang)
            let letter = String(GameText.normalize(name).prefix(1)).uppercased()
            var hints: [String] = [s.t("Empieza con \(letter)", "Starts with \(letter)")]
            s.headline = s.t("Veo veo… «\(letter)»", "I spy… “\(letter)”")
            s.visual = .spyEyes(hints: hints)
            let intro = s.t("Veo veo… ¿qué ves? Una cosita… que empieza con la letra \(letter).",
                            "I spy with my little eye… something beginning with \(letter).")
            var solved = false
            let extraHints = [s.t("Es de color \(thing.color(lang)).", "It's \(thing.color(lang))."),
                              s.t("Está \(thing.place(lang)).", "It's \(thing.place(lang))."),
                              s.t("Sirve para \(thing.use(lang)).", "It's used to \(thing.use(lang))."),
                              s.t("Tiene \(name.count) letras.", "It has \(name.count) letters.")]
            var prompt = intro
            for attempt in 0...extraHints.count {
                guard let answer = try await s.ask(prompt, timeout: 9) else {
                    if attempt < extraHints.count { prompt = extraHints[attempt]; hints.append(extraHints[attempt]); s.visual = .spyEyes(hints: hints) }
                    continue
                }
                if thing.matches(GameText.normalize(answer)) {
                    solved = true
                    let earned = max(1, 5 - attempt)
                    points += earned
                    s.visual = .emoji(thing.emoji)
                    try await s.cheer(s.t("¡Era \(name)!", "It was the \(name)!"))
                    break
                }
                guard attempt < extraHints.count else { break }
                try await s.sfx(.wrong)
                prompt = s.pick(["No es eso. Pista: ", "¡Frío, frío! Pista: "], ["Not that. Hint: ", "Cold, cold! Hint: "]) + extraHints[attempt]
                hints.append(extraHints[attempt])
                s.visual = .spyEyes(hints: hints)
            }
            if !solved {
                s.visual = .emoji(thing.emoji)
                try await s.say(s.t("¡Era \(name)!", "It was the \(name)!"))
            }
            s.score = s.t("Ronda \(round + 1)/\(Self.rounds) · \(points) pts", "Round \(round + 1)/\(Self.rounds) · \(points) pts")
        }
        s.visual = .emoji("🏁")
        s.headline = s.t("\(points) puntos", "\(points) points")
        try await s.sfx(.fanfare)
        try await s.say(s.t("¡Fin del veo veo! Hiciste \(points) puntos. ¡Qué buena vista!", "That's the end of I spy! You scored \(points) points. Sharp eyes!"))
    }
}

struct ISpyThing {
    let emoji: String
    let es: [String]
    let en: [String]
    let colorES: String, colorEN: String
    let placeES: String, placeEN: String
    let useES: String, useEN: String

    func name(_ l: GameLanguage) -> String { (l == .es ? es : en)[0] }
    func color(_ l: GameLanguage) -> String { l == .es ? colorES : colorEN }
    func place(_ l: GameLanguage) -> String { l == .es ? placeES : placeEN }
    func use(_ l: GameLanguage) -> String { l == .es ? useES : useEN }

    func matches(_ text: String) -> Bool {
        (es + en).map(GameText.normalize).contains { text == $0 || text.hasSuffix(" " + $0) || text.contains($0) }
    }
}

enum ISpyBank {
    /// Banco del código + archivo `ispy.json` (sin duplicados).
    static var all: [ISpyThing] {
        var seen = Set<String>()
        return (things + KnowledgeBase.ispy).filter { seen.insert(GameText.normalize($0.es[0])).inserted }
    }

    static let things: [ISpyThing] = [
        ISpyThing(emoji: "🛞", es: ["volante", "timon"], en: ["steering wheel", "wheel"], colorES: "negro", colorEN: "black",
                  placeES: "dentro del auto, frente al conductor", placeEN: "inside the car, in front of the driver", useES: "girar el auto", useEN: "turn the car"),
        ISpyThing(emoji: "🚦", es: ["semaforo"], en: ["traffic light"], colorES: "rojo, amarillo y verde", colorEN: "red, yellow and green",
                  placeES: "en la calle", placeEN: "on the street", useES: "ordenar el tráfico", useEN: "control traffic"),
        ISpyThing(emoji: "☁️", es: ["nube", "nubes"], en: ["cloud", "clouds"], colorES: "blanco", colorEN: "white",
                  placeES: "en el cielo", placeEN: "in the sky", useES: "traer la lluvia", useEN: "bring rain"),
        ISpyThing(emoji: "☀️", es: ["sol"], en: ["sun"], colorES: "amarillo", colorEN: "yellow",
                  placeES: "en el cielo", placeEN: "in the sky", useES: "dar luz y calor", useEN: "give light and warmth"),
        ISpyThing(emoji: "🌳", es: ["arbol", "arboles"], en: ["tree", "trees"], colorES: "verde", colorEN: "green",
                  placeES: "al lado de la carretera", placeEN: "by the road", useES: "dar sombra", useEN: "give shade"),
        ISpyThing(emoji: "🪞", es: ["espejo", "retrovisor", "espejo retrovisor"], en: ["mirror", "rearview mirror"], colorES: "plateado", colorEN: "silver",
                  placeES: "dentro del auto, arriba", placeEN: "inside the car, up top", useES: "ver lo que viene atrás", useEN: "see what's behind"),
        ISpyThing(emoji: "🔒", es: ["cinturon", "cinturon de seguridad"], en: ["seat belt", "seatbelt", "belt"], colorES: "negro", colorEN: "black",
                  placeES: "en cada asiento", placeEN: "on every seat", useES: "protegernos en el viaje", useEN: "keep us safe on the ride"),
        ISpyThing(emoji: "🛑", es: ["pare", "senal de pare", "stop"], en: ["stop sign", "stop"], colorES: "rojo", colorEN: "red",
                  placeES: "en las esquinas", placeEN: "on street corners", useES: "decir a los autos que se detengan", useEN: "tell cars to stop"),
        ISpyThing(emoji: "🌉", es: ["puente"], en: ["bridge"], colorES: "gris", colorEN: "gray",
                  placeES: "sobre los ríos y las vías", placeEN: "over rivers and roads", useES: "cruzar de un lado a otro", useEN: "cross from one side to the other"),
        ISpyThing(emoji: "⛰️", es: ["montana", "montanas", "cerro"], en: ["mountain", "mountains", "hill"], colorES: "verde o café", colorEN: "green or brown",
                  placeES: "a lo lejos en el paisaje", placeEN: "far away in the landscape", useES: "subir y ver todo desde arriba", useEN: "climb and see everything from above"),
        ISpyThing(emoji: "🚌", es: ["bus", "autobus", "buseta"], en: ["bus"], colorES: "de muchos colores", colorEN: "many colors",
                  placeES: "en la carretera", placeEN: "on the road", useES: "llevar a muchas personas", useEN: "carry lots of people"),
        ISpyThing(emoji: "🏍️", es: ["moto", "motocicleta"], en: ["motorcycle", "motorbike", "bike"], colorES: "de muchos colores", colorEN: "many colors",
                  placeES: "en la carretera", placeEN: "on the road", useES: "viajar en dos ruedas", useEN: "ride on two wheels"),
        ISpyThing(emoji: "📻", es: ["radio"], en: ["radio", "stereo"], colorES: "negro", colorEN: "black",
                  placeES: "en el tablero del auto", placeEN: "on the car's dashboard", useES: "escuchar música", useEN: "listen to music"),
        ISpyThing(emoji: "🪟", es: ["ventana", "vidrio", "ventanilla"], en: ["window", "glass"], colorES: "transparente", colorEN: "clear",
                  placeES: "en las puertas del auto", placeEN: "on the car doors", useES: "mirar hacia afuera", useEN: "look outside"),
        ISpyThing(emoji: "🐦", es: ["pajaro", "ave", "pajaros"], en: ["bird", "birds"], colorES: "de muchos colores", colorEN: "many colors",
                  placeES: "en el cielo o en los cables", placeEN: "in the sky or on the wires", useES: "volar y cantar", useEN: "fly and sing"),
        ISpyThing(emoji: "⛽️", es: ["gasolinera", "bomba", "estacion de gasolina"], en: ["gas station", "petrol station"], colorES: "de colores", colorEN: "colorful",
                  placeES: "al lado de la carretera", placeEN: "by the road", useES: "cargar combustible", useEN: "fill up the tank"),
        ISpyThing(emoji: "✈️", es: ["avion"], en: ["airplane", "plane"], colorES: "blanco", colorEN: "white",
                  placeES: "muy alto en el cielo", placeEN: "high in the sky", useES: "viajar muy lejos", useEN: "travel far away"),
        ISpyThing(emoji: "🏞️", es: ["rio", "quebrada"], en: ["river", "stream"], colorES: "azul", colorEN: "blue",
                  placeES: "debajo de los puentes", placeEN: "under the bridges", useES: "llevar agua", useEN: "carry water"),
        ISpyThing(emoji: "🚚", es: ["camion", "tractomula", "trailer"], en: ["truck", "lorry"], colorES: "grande y de muchos colores", colorEN: "big and colorful",
                  placeES: "en la carretera", placeEN: "on the highway", useES: "llevar carga", useEN: "carry cargo"),
        ISpyThing(emoji: "🚲", es: ["bicicleta", "bici"], en: ["bicycle", "bike"], colorES: "de muchos colores", colorEN: "many colors",
                  placeES: "en la ciclovía", placeEN: "in the bike lane", useES: "pedalear", useEN: "pedal around"),
        ISpyThing(emoji: "🌸", es: ["flor", "flores"], en: ["flower", "flowers"], colorES: "de muchos colores", colorEN: "colorful",
                  placeES: "en los jardines", placeEN: "in gardens", useES: "adornar y oler rico", useEN: "decorate and smell nice"),
        ISpyThing(emoji: "💺", es: ["asiento", "silla"], en: ["seat", "chair"], colorES: "gris o negro", colorEN: "gray or black",
                  placeES: "dentro del auto", placeEN: "inside the car", useES: "sentarse", useEN: "sit"),
        ISpyThing(emoji: "🌙", es: ["luna"], en: ["moon"], colorES: "blanco", colorEN: "white",
                  placeES: "en el cielo de noche", placeEN: "in the night sky", useES: "iluminar la noche", useEN: "light up the night"),
        ISpyThing(emoji: "🐄", es: ["vaca", "vacas"], en: ["cow", "cows"], colorES: "blanco y negro", colorEN: "black and white",
                  placeES: "en los potreros", placeEN: "in the fields", useES: "darnos leche", useEN: "give us milk"),
    ]
}

// MARK: - Boom (cálculo mental)

/// Boom: cálculo mental a contrarreloj. Modos: tablas, sumas, restas, divisiones o mezcla.
/// 12 operaciones que se vuelven más difíciles; con error o tiempo agotado: ¡BOOM! (3 vidas).
struct BoomGame: VoiceGame {
    enum Mode: CaseIterable { case tables, sums, subtractions, divisions, mixed }
    static let operations = 12
    static let lives = 3

    func play(_ s: GameSession) async throws {
        let lang = s.language
        s.visual = .bomb(BombState(problem: "", deadline: Date(), total: 1, exploded: false, streak: 0, lives: Self.lives, score: 0))
        s.headline = ""
        try await s.say(s.t("¡Boom! Resuelve las operaciones antes de que explote la bomba. Tienes tres vidas.",
                            "Boom! Solve each problem before the bomb goes off. You have three lives."))

        let labels = [s.t("Tablas de multiplicar", "Times tables"), s.t("Sumas", "Addition"), s.t("Restas", "Subtraction"),
                      s.t("Divisiones", "Division"), s.t("Mezcla", "Mixed")]
        var mode = Mode.mixed
        if let answer = try await s.ask(s.t("¿Qué quieres practicar? ", "What do you want to practice? ") + s.present(options: labels), timeout: 10),
           let index = GameText.option(from: answer, options: labels, language: lang) ?? Self.modeIndex(GameText.normalize(answer)) {
            mode = Mode.allCases[index]
        }
        s.options = []

        var lives = Self.lives
        var score = 0
        var streak = 0
        for number in 0..<Self.operations {
            let level = number / 3 // sube la dificultad cada 3 operaciones
            let problem = Self.problem(mode: mode, level: level)
            let seconds = max(5.0, 9.0 - Double(level))
            s.headline = ""
            s.detail = s.t("Operación \(number + 1) de \(Self.operations)", "Problem \(number + 1) of \(Self.operations)")
            var bomb = BombState(problem: problem.text, deadline: Date().addingTimeInterval(seconds + 2.5), total: seconds + 2.5,
                                 exploded: false, streak: streak, lives: lives, score: score)
            s.visual = .bomb(bomb)
            SoundFX.shared.startLoop(.fuse)
            let answer = try await s.ask(problem.spoken(lang), timeout: seconds)
            SoundFX.shared.stopLoop()
            let value = answer.flatMap { GameText.number(from: $0, language: lang) ?? Self.digits(in: $0) }
            if value == problem.result {
                streak += 1
                score += 10 + (streak >= 3 ? 5 : 0)
                bomb.streak = streak
                bomb.score = score
                bomb.deadline = Date()
                s.visual = .bomb(bomb)
                try await s.sfx(.correct)
                if streak == 3 || streak == 6 || streak == 9 {
                    try await s.say(s.pick(["¡Racha de \(streak)! ¡Imparable!", "¡\(streak) seguidas! ¡En llamas!"], ["\(streak) in a row! Unstoppable!", "\(streak) straight! On fire!"]))
                }
            } else {
                streak = 0
                lives -= 1
                bomb.exploded = true
                bomb.lives = lives
                bomb.streak = 0
                s.visual = .bomb(bomb)
                try await s.sfx(.boom)
                try await s.say(s.t("¡Boom! Era \(problem.result).", "Boom! It was \(problem.result).") +
                                (lives > 0 ? s.t(" Te quedan \(lives) vidas.", " \(lives) lives left.") : ""))
                if lives == 0 { break }
            }
            s.score = s.t("Puntos: \(score) · Vidas: \(String(repeating: "❤️", count: lives))", "Score: \(score) · Lives: \(String(repeating: "❤️", count: lives))")
        }
        s.visual = .emoji(lives > 0 ? "🏆" : "💣")
        s.headline = s.t("\(score) puntos", "\(score) points")
        s.detail = ""
        try await s.sfx(lives > 0 ? .fanfare : .reveal)
        try await s.say(lives > 0
            ? s.t("¡Desactivaste la bomba! Hiciste \(score) puntos.", "You defused the bomb! You scored \(score) points.")
            : s.t("¡Se acabaron las vidas! Hiciste \(score) puntos. ¡La próxima la desactivas!", "Out of lives! You scored \(score) points. You'll defuse it next time!"))
    }

    struct Problem {
        let text: String
        let result: Int
        let a: Int, b: Int, op: Character

        func spoken(_ l: GameLanguage) -> String {
            switch op {
            case "×": l.t("¿\(a) por \(b)?", "\(a) times \(b)?")
            case "+": l.t("¿\(a) más \(b)?", "\(a) plus \(b)?")
            case "−": l.t("¿\(a) menos \(b)?", "\(a) minus \(b)?")
            default: l.t("¿\(a) entre \(b)?", "\(a) divided by \(b)?")
            }
        }
    }

    static func problem(mode: Mode, level: Int) -> Problem {
        let chosen = mode == .mixed ? [Mode.tables, .sums, .subtractions, .divisions].randomElement()! : mode
        switch chosen {
        case .tables:
            let a = Int.random(in: 2...(5 + level * 2)), b = Int.random(in: 2...(6 + level))
            return Problem(text: "\(a) × \(b)", result: a * b, a: a, b: b, op: "×")
        case .sums:
            let top = [20, 50, 100, 200][min(level, 3)]
            let a = Int.random(in: 2...top), b = Int.random(in: 2...top)
            return Problem(text: "\(a) + \(b)", result: a + b, a: a, b: b, op: "+")
        case .subtractions:
            let top = [20, 50, 100, 200][min(level, 3)]
            let a = Int.random(in: 5...top), b = Int.random(in: 1...a)
            return Problem(text: "\(a) − \(b)", result: a - b, a: a, b: b, op: "−")
        default:
            let b = Int.random(in: 2...(5 + level * 2)), result = Int.random(in: 2...(6 + level))
            return Problem(text: "\(b * result) ÷ \(b)", result: result, a: b * result, b: b, op: "÷")
        }
    }

    static func digits(in text: String) -> Int? {
        Int(text.filter(\.isNumber))
    }

    static func modeIndex(_ text: String) -> Int? {
        if text.contains("tabla") || text.contains("multipl") || text.contains("times") { return 0 }
        if text.contains("suma") || text.contains("addition") || text.contains("plus") { return 1 }
        if text.contains("resta") || text.contains("subtract") || text.contains("minus") { return 2 }
        if text.contains("divis") || text.contains("divid") { return 3 }
        if text.contains("mezcla") || text.contains("todo") || text.contains("mix") { return 4 }
        return nil
    }
}

// MARK: - Piedra, papel o tijera

/// Piedra, papel o tijera al mejor de 5 (gana quien llegue a 3). El asistente elige ANTES de
/// escuchar (juego limpio) pero aprende tus jugadas más frecuentes para ponértela difícil.
struct RockPaperScissorsGame: VoiceGame {
    enum Move: Int, CaseIterable {
        case rock, paper, scissors

        var emoji: String { ["✊", "✋", "✌️"][rawValue] }
        func beats(_ other: Move) -> Bool { (rawValue + 2) % 3 == other.rawValue }
        var counter: Move { Move(rawValue: (rawValue + 1) % 3)! }
        func name(_ l: GameLanguage) -> String {
            switch self {
            case .rock: l.t("piedra", "rock")
            case .paper: l.t("papel", "paper")
            case .scissors: l.t("tijera", "scissors")
            }
        }
    }

    func play(_ s: GameSession) async throws {
        let lang = s.language
        var player = 0, cpu = 0
        var history: [Move] = []
        s.visual = .duel(player: nil, cpu: nil)
        s.headline = s.t("Al mejor de 5", "Best of 5")
        try await s.say(s.t("¡Piedra, papel o tijera al mejor de cinco! Cuando yo diga ya, di tu jugada.",
                            "Rock, paper, scissors, best of five! When I say shoot, say your move."))

        while player < 3 && cpu < 3 {
            // El asistente decide antes de escuchar.
            let predicted = history.count >= 3 ? Self.mostFrequent(history) : nil
            let mine: Move = (predicted != nil && Bool.random()) ? predicted!.counter : Move.allCases.randomElement()!
            s.visual = .duel(player: nil, cpu: nil)
            s.options = Move.allCases.map { "\($0.emoji) \($0.name(lang).capitalized)" }
            guard let answer = try await s.ask(s.t("Piedra… papel… o tijera… ¡ya!", "Rock… paper… scissors… shoot!"), timeout: 5),
                  let theirs = Self.move(in: GameText.normalize(answer)) else {
                try await s.say(s.t("No te escuché. ¡Otra vez!", "I didn't catch that. Again!"))
                continue
            }
            s.options = []
            history.append(theirs)
            s.visual = .duel(player: theirs.emoji, cpu: mine.emoji)
            try await s.sfx(.whoosh)
            let reveal = s.t("Yo saqué \(mine.name(lang)).", "I threw \(mine.name(lang)).")
            if theirs == mine {
                try await s.say(reveal + " " + s.pick(["¡Empate!", "¡Pensamos igual!"], ["Tie!", "Great minds think alike!"]))
            } else if theirs.beats(mine) {
                player += 1
                try await s.cheer(reveal + " " + s.t("\(theirs.name(lang).capitalized) gana. Punto para ti.", "\(theirs.name(lang).capitalized) wins. Your point."))
            } else {
                cpu += 1
                try await s.sfx(.wrong)
                try await s.say(reveal + " " + s.pick(["¡Punto para mí!", "¡Te leí la mente!", "¡Ja! Mío."], ["My point!", "I read your mind!", "Ha! Mine."]))
            }
            s.score = s.t("Tú \(player) – \(cpu) Asistente", "You \(player) – \(cpu) Assistant")
        }
        s.visual = .emoji(player > cpu ? "🏆" : "🤖")
        s.headline = s.t("Tú \(player) – \(cpu)", "You \(player) – \(cpu)")
        try await s.sfx(player > cpu ? .fanfare : .reveal)
        try await s.say(player > cpu ? s.t("¡Ganaste la partida! Eres difícil de leer.", "You won the match! You're hard to read.")
                                     : s.t("¡Gané yo! ¿Revancha otro día?", "I win! Rematch another time?"))
    }

    static func move(in text: String) -> Move? {
        if text.contains("piedra") || text.contains("rock") || text.contains("roca") { return .rock }
        if text.contains("papel") || text.contains("paper") { return .paper }
        if text.contains("tijera") || text.contains("scissor") { return .scissors }
        return nil
    }

    static func mostFrequent(_ moves: [Move]) -> Move? {
        Dictionary(grouping: moves.suffix(6), by: { $0 }).max { $0.value.count < $1.value.count }?.key
    }
}

// MARK: - Asistente "Let's Go"

/// "Let's Go, abre YouTube", "Let's Go, radio en vivo", "Let's Go, juego ahorcado".
struct AssistantGame: VoiceGame {
    func play(_ s: GameSession) async throws {
        s.visual = .none
        s.headline = s.t("¿Qué abro?", "What should I open?")
        s.detail = s.t("Ej.: «Abre YouTube», «Radio en vivo», «Juego ahorcado»", "E.g. “Open YouTube”, “Live radio”, “Play hangman”")
        for attempt in 0..<2 {
            let prompt = attempt == 0 ? s.pick(["¿Qué quieres abrir?", "Dime, ¿qué abro?"], ["What do you want to open?", "Tell me, what should I open?"])
                                      : s.t("No encontré eso. Prueba con el nombre de una app o un juego.", "I couldn't find that. Try the name of an app or a game.")
            guard let answer = try await s.ask(prompt, timeout: 8) else { continue }
            if let reply = await AlarmAssistant.respond(to: answer, s.language) ?? ExpenseAssistant.respond(to: answer, s.language) {
                s.headline = reply
                try await s.say(reply)
                return
            }
            if let target = LaunchCommand.parse(answer, apps: AppCatalogStore.shared.visibleApps) {
                s.headline = target.title
                try await s.sfx(.reveal)
                try await s.say(s.t("Abriendo \(target.title).", "Opening \(target.title)."))
                LaunchRouter.shared.route(target, origin: s.origin)
                return
            }
        }
        try await s.say(s.t("Cuando quieras, aquí estoy.", "I'm here whenever you need me."))
    }
}
