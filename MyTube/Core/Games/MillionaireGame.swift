import Foundation

/// Rumbo al billón: concurso de 15 preguntas de dificultad creciente con 4 opciones, niveles seguros
/// y 3 comodines por voz ("cincuenta", "llamar a un amigo", "preguntar al público") o "me planto".
/// Escena de concurso propia: reflectores, barras de respuesta que se iluminan al fijarlas y se vuelven
/// verdes o rojas al revelar, escalera de premios hasta el billón y suspenso original sintetizado.
struct MillionaireGame: VoiceGame {
    static let prizes = [1_000, 2_000, 5_000, 10_000, 25_000, 50_000, 100_000, 250_000, 500_000, 1_000_000,
                         5_000_000, 25_000_000, 100_000_000, 500_000_000, 1_000_000_000]
    static let safeLevels: Set<Int> = [4, 9]

    enum Lifeline: String { case fifty = "50", friend, audience }

    func play(_ s: GameSession) async throws {
        let lang = s.language
        let questions = MillionaireBank.ladder(language: lang)
        var lifelines: Set<Lifeline> = [.fifty, .friend, .audience]
        var banked = 0
        defer { SoundFX.shared.stopLoop() }

        s.headline = s.t("Rumbo al billón", "Road to a Billion")
        s.detail = ""
        s.visual = .quizShow(QuizShowState(question: s.t("¿Listo para el billón?", "Ready for the billion?"), options: [], visible: [],
                                           selected: nil, correct: nil, level: 0, prize: Self.money(Self.prizes[0], lang),
                                           lifelines: Self.names(lifelines)))
        try await s.sfx(.fanfare)
        try await s.say(s.t(
            "¡Bienvenido a Rumbo al billón! Quince preguntas te separan del billón. Tienes tres comodines: cincuenta cincuenta, llamar a un amigo y preguntar al público. Y si dudas, puedes decir: me planto.",
            "Welcome to Road to a Billion! Fifteen questions stand between you and the billion. You have three lifelines: fifty-fifty, phone a friend and ask the audience. And if in doubt, say: I'll stop here."))

        for (level, question) in questions.enumerated() {
            let prize = Self.money(Self.prizes[level], lang)
            let labels = question.options(lang)
            var visible = Array(labels.indices)
            var stage = QuizShowState(question: question.text(lang), options: labels, visible: visible, selected: nil, correct: nil,
                                      level: level, prize: prize, lifelines: Self.names(lifelines))
            s.visual = .quizShow(stage)
            s.headline = ""
            s.detail = ""
            s.options = []
            try await s.sfx(.whoosh)
            if level == 5 || level == 10 {
                try await s.say(s.t("Subimos de nivel. Las preguntas se ponen difíciles.", "We're moving up. The questions get harder."))
            }
            SoundFX.shared.startLoop(.suspense)
            var prompt = s.t("Pregunta \(level + 1), por \(prize). ", "Question \(level + 1), for \(prize). ") + question.text(lang) + " " + spoken(labels, visible)

            answering: while true {
                guard let answer = try await s.ask(prompt, timeout: 15) else {
                    prompt = s.t("¿Cuál es tu respuesta? ", "What's your answer? ") + spoken(labels, visible)
                    continue
                }
                let text = GameText.normalize(answer)

                if let lifeline = Self.lifeline(in: text, lang) {
                    guard lifelines.contains(lifeline) else {
                        prompt = s.t("Ya usaste ese comodín. ¿Tu respuesta?", "You already used that lifeline. Your answer?")
                        continue
                    }
                    lifelines.remove(lifeline)
                    stage.lifelines = Self.names(lifelines)
                    prompt = try await use(lifeline, question: question, labels: labels, visible: &visible, level: level, stage: &stage, s: s)
                    continue
                }
                if Self.isWalkAway(text, lang) {
                    SoundFX.shared.stopLoop()
                    stage.correct = question.answer
                    s.visual = .quizShow(stage)
                    try await s.sfx(.reveal)
                    let won = level > 0 ? Self.prizes[level - 1] : 0
                    try await s.say(s.t("Te plantas con \(Self.money(won, lang)). La respuesta correcta era \(labels[question.answer]). ¡Gran juego!",
                                        "You walk away with \(Self.money(won, lang)). The right answer was \(labels[question.answer]). Great game!"))
                    return
                }

                let visibleLabels = visible.map { labels[$0] }
                // Primero la letra (A–D se conservan tras el 50:50), luego el texto de la respuesta.
                guard let picked = Self.letterIndex(text, visible: visible, lang)
                        ?? GameText.option(from: answer, options: visibleLabels, language: lang) else {
                    prompt = s.t("No te entendí. Di A, B, C o D.", "I didn't get that. Say A, B, C or D.")
                    continue
                }
                let choice = visible[min(picked, visible.count - 1)]
                stage.selected = choice
                s.visual = .quizShow(stage)
                if level >= 4 {
                    let sure = try await s.confirm(s.t("¿\(GameText.optionLetters[choice]), \(labels[choice])? ¿Es tu respuesta final?",
                                                       "\(GameText.optionLetters[choice]), \(labels[choice])? Is that your final answer?"))
                    if sure == false {
                        stage.selected = nil
                        s.visual = .quizShow(stage)
                        prompt = s.t("Muy bien, piénsalo. ¿Tu respuesta?", "Okay, think it over. Your answer?")
                        continue
                    }
                }
                // Respuesta fijada: suspenso y revelación.
                try await s.sfx(.lockIn)
                try await s.say(s.pick(["Respuesta fijada…", "Veamos…", "Mmm…"], ["Locked in…", "Let's see…", "Hmm…"]))
                try await Task.sleep(for: .seconds(level >= 10 ? 2.4 : 1.4))
                SoundFX.shared.stopLoop()
                stage.correct = question.answer
                s.visual = .quizShow(stage)

                if choice == question.answer {
                    if Self.safeLevels.contains(level) { banked = Self.prizes[level] }
                    try await s.sfx(.stingCorrect)
                    if level == questions.count - 1 {
                        s.visual = .emoji("🏆")
                        s.headline = Self.money(Self.prizes.last!, lang)
                        try await s.sfx(.fanfare)
                        try await s.say(s.t("¡Increíble! ¡Llegaste al billón! ¡Eres leyenda!", "Incredible! You reached the billion! You're a legend!"))
                        return
                    }
                    try await s.say(s.pick(["¡Correcto! Tienes \(prize).", "¡Es correcta! Ya tienes \(prize)."],
                                           ["Correct! You have \(prize).", "That's right! You now have \(prize)."]))
                    if Self.safeLevels.contains(level) {
                        try await s.say(s.t("¡Y llegaste a un nivel seguro!", "And you reached a safe level!"))
                    }
                    try await Task.sleep(for: .milliseconds(700))
                    break answering
                } else {
                    try await s.sfx(.stingWrong)
                    try await s.say(s.t("No… la correcta era la \(GameText.optionLetters[question.answer]), \(labels[question.answer]). Te llevas \(Self.money(banked, lang)).",
                                        "No… the right answer was \(GameText.optionLetters[question.answer]), \(labels[question.answer]). You take home \(Self.money(banked, lang))."))
                    return
                }
            }
        }
    }

    private func spoken(_ labels: [String], _ visible: [Int]) -> String {
        visible.map { "\(GameText.optionLetters[$0]), \(labels[$0])." }.joined(separator: " ")
    }

    static func names(_ lifelines: Set<Lifeline>) -> [String] {
        [Lifeline.fifty, .friend, .audience].filter(lifelines.contains).map(\.rawValue)
    }

    /// Aplica el comodín y devuelve lo que se debe preguntar a continuación.
    private func use(_ lifeline: Lifeline, question: MillionaireQuestion, labels: [String], visible: inout [Int],
                     level: Int, stage: inout QuizShowState, s: GameSession) async throws -> String {
        try await s.sfx(.reveal)
        switch lifeline {
        case .fifty:
            let wrong = visible.filter { $0 != question.answer }.shuffled()
            visible = [question.answer, wrong[0]].sorted()
            stage.visible = visible
            s.visual = .quizShow(stage)
            try await s.say(s.t("Cincuenta cincuenta: quedan dos opciones. ", "Fifty-fifty: two options left. ") + spoken(labels, visible))
            return s.t("¿Cuál es tu respuesta?", "What's your answer?")
        case .friend:
            s.visual = .quizShow(stage)
            let accuracy = level < 5 ? 0.9 : (level < 10 ? 0.7 : 0.5)
            let hint = Double.random(in: 0...1) < accuracy ? question.answer : visible.filter { $0 != question.answer }.randomElement()!
            let letter = GameText.optionLetters[hint]
            try await s.say(s.pick(
                ["Tu amigo dice: «Uf, creo que es la \(letter), \(labels[hint]). Bastante seguro.»", "Tu amigo dice: «Mmm, yo diría la \(letter), pero no apostaría la casa.»"],
                ["Your friend says: “Hmm, I think it's \(letter), \(labels[hint]). Pretty sure.”", "Your friend says: “I'd go with \(letter), but I wouldn't bet the house.”"]))
            return s.t("¿Cuál es tu respuesta?", "What's your answer?")
        case .audience:
            let votes = Self.audienceVotes(correct: question.answer, visible: visible, level: level)
            stage.audience = votes
            s.visual = .quizShow(stage)
            let spokenVotes = visible.map { "\(GameText.optionLetters[$0]), \(votes[$0] ?? 0) por ciento" }.joined(separator: ", ")
            let spokenEN = visible.map { "\(GameText.optionLetters[$0]), \(votes[$0] ?? 0) percent" }.joined(separator: ", ")
            try await s.say(s.t("El público votó: \(spokenVotes).", "The audience voted: \(spokenEN)."))
            return s.t("¿Cuál es tu respuesta?", "What's your answer?")
        }
    }

    static func audienceVotes(correct: Int, visible: [Int], level: Int) -> [Int: Int] {
        let confidence = level < 5 ? Int.random(in: 55...80) : (level < 10 ? Int.random(in: 38...60) : Int.random(in: 28...48))
        var votes: [Int: Int] = [correct: confidence]
        var remaining = 100 - confidence
        let others = visible.filter { $0 != correct }
        for (i, option) in others.enumerated() {
            let share = i == others.count - 1 ? remaining : Int.random(in: 0...remaining)
            votes[option] = share
            remaining -= share
        }
        return votes
    }

    static func lifeline(in text: String, _ lang: GameLanguage) -> Lifeline? {
        if text.contains("cincuenta") || text.contains("50") || text.contains("fifty") { return .fifty }
        if text.contains("amigo") || text.contains("llamar") || text.contains("llamada") || text.contains("friend") || text.contains("phone") || text.contains("call") { return .friend }
        if text.contains("publico") || text.contains("audiencia") || text.contains("audience") { return .audience }
        return nil
    }

    static func isWalkAway(_ text: String, _ lang: GameLanguage) -> Bool {
        ["me planto", "me retiro", "plantarme", "retirarme", "stop here", "walk away", "i ll stop", "i quit the game", "take the money"]
            .contains { text.contains($0) }
    }

    static func letterIndex(_ text: String, visible: [Int], _ lang: GameLanguage) -> Int? {
        let names: [[String]] = [["a"], ["b", "be", "bee"], ["c", "ce", "se", "see"], ["d", "de", "dee"]]
        var stripped = text
        for prefix in ["la ", "opcion ", "option ", "letra ", "letter ", "es la ", "the "] where stripped.hasPrefix(prefix) {
            stripped.removeFirst(prefix.count)
        }
        guard let index = names.firstIndex(where: { $0.contains(stripped) }), visible.contains(index) else { return nil }
        return visible.firstIndex(of: index)
    }

    static func money(_ value: Int, _ lang: GameLanguage) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: lang.localeIdentifier)
        let number = formatter.string(from: NSNumber(value: value)) ?? "\(value)"
        return lang.t("\(number) puntos", "\(number) points")
    }
}

struct MillionaireQuestion {
    let tier: Int
    let es: String
    let en: String
    let optionsES: [String]
    let optionsEN: [String]
    let answer: Int

    func text(_ language: GameLanguage) -> String { language == .es ? es : en }
    func options(_ language: GameLanguage) -> [String] { language == .es ? optionsES : optionsEN }

    /// Misma pregunta con las opciones en otro orden (la correcta no queda siempre en la A).
    func shuffledOptions() -> MillionaireQuestion {
        let order = Array(optionsES.indices).shuffled()
        return MillionaireQuestion(tier: tier, es: es, en: en, optionsES: order.map { optionsES[$0] },
                                   optionsEN: order.map { optionsEN[$0] }, answer: order.firstIndex(of: answer) ?? answer)
    }
}

enum MillionaireBank {
    /// 5 fáciles, 5 medias y 5 difíciles, al azar.
    static func ladder(language: GameLanguage = .es) -> [MillionaireQuestion] {
        let all = questions + KnowledgeBase.millionaire
        return (1...3).flatMap { tier -> [MillionaireQuestion] in
            var picked = Array(all.filter { $0.tier == tier }.shuffled().prefix(4))
            // Una pregunta generada por nivel (capitales, monedas, elementos…) para variar aún más.
            if let generated = QuestionGenerator.random(language: language, optionCount: 4, tier: tier) {
                picked.append(MillionaireQuestion(tier: tier, es: generated.text, en: generated.text,
                                                  optionsES: generated.options, optionsEN: generated.options, answer: generated.answer))
            } else if let extra = all.filter({ $0.tier == tier }).shuffled().first(where: { q in !picked.contains { $0.es == q.es } }) {
                picked.append(extra)
            }
            return picked.shuffled().map { $0.shuffledOptions() }
        }
    }

    static let questions: [MillionaireQuestion] = [
        .init(tier: 1, es: "¿Cuántas patas tiene una araña?", en: "How many legs does a spider have?",
              optionsES: ["Seis", "Ocho", "Diez", "Cuatro"], optionsEN: ["Six", "Eight", "Ten", "Four"], answer: 1),
        .init(tier: 1, es: "¿Qué animal dice miau?", en: "Which animal says meow?",
              optionsES: ["Perro", "Gato", "Vaca", "Pato"], optionsEN: ["Dog", "Cat", "Cow", "Duck"], answer: 1),
        .init(tier: 1, es: "¿Cuántos días tiene una semana?", en: "How many days are in a week?",
              optionsES: ["Cinco", "Seis", "Siete", "Ocho"], optionsEN: ["Five", "Six", "Seven", "Eight"], answer: 2),
        .init(tier: 1, es: "¿Qué fruta es amarilla y alargada?", en: "Which fruit is yellow and long?",
              optionsES: ["Manzana", "Banano", "Uva", "Fresa"], optionsEN: ["Apple", "Banana", "Grape", "Strawberry"], answer: 1),
        .init(tier: 1, es: "¿Cuál es lo contrario de frío?", en: "What is the opposite of cold?",
              optionsES: ["Caliente", "Húmedo", "Oscuro", "Lento"], optionsEN: ["Hot", "Wet", "Dark", "Slow"], answer: 0),
        .init(tier: 1, es: "¿Cuántas ruedas tiene un auto normal?", en: "How many wheels does a regular car have?",
              optionsES: ["Dos", "Tres", "Cuatro", "Seis"], optionsEN: ["Two", "Three", "Four", "Six"], answer: 2),
        .init(tier: 1, es: "¿De qué color es una esmeralda?", en: "What color is an emerald?",
              optionsES: ["Roja", "Azul", "Verde", "Amarilla"], optionsEN: ["Red", "Blue", "Green", "Yellow"], answer: 2),
        .init(tier: 1, es: "¿Qué estación viene después del invierno?", en: "Which season comes after winter?",
              optionsES: ["Verano", "Otoño", "Primavera", "Ninguna"], optionsEN: ["Summer", "Autumn", "Spring", "None"], answer: 2),
        .init(tier: 2, es: "¿Cuál es la capital de Canadá?", en: "What is the capital of Canada?",
              optionsES: ["Toronto", "Ottawa", "Vancouver", "Montreal"], optionsEN: ["Toronto", "Ottawa", "Vancouver", "Montreal"], answer: 1),
        .init(tier: 2, es: "¿Qué planeta tiene los anillos más visibles?", en: "Which planet has the most visible rings?",
              optionsES: ["Marte", "Saturno", "Venus", "Mercurio"], optionsEN: ["Mars", "Saturn", "Venus", "Mercury"], answer: 1),
        .init(tier: 2, es: "¿Cuántos minutos tiene un día?", en: "How many minutes are in a day?",
              optionsES: ["1.440", "1.200", "1.000", "2.400"], optionsEN: ["1,440", "1,200", "1,000", "2,400"], answer: 0),
        .init(tier: 2, es: "¿Qué instrumento tiene 88 teclas?", en: "Which instrument has 88 keys?",
              optionsES: ["Piano", "Acordeón", "Arpa", "Violín"], optionsEN: ["Piano", "Accordion", "Harp", "Violin"], answer: 0),
        .init(tier: 2, es: "¿En qué continente está Marruecos?", en: "On which continent is Morocco?",
              optionsES: ["Asia", "Europa", "África", "Oceanía"], optionsEN: ["Asia", "Europe", "Africa", "Oceania"], answer: 2),
        .init(tier: 2, es: "¿Qué elemento químico tiene el símbolo O?", en: "Which chemical element has the symbol O?",
              optionsES: ["Oro", "Oxígeno", "Osmio", "Ozono"], optionsEN: ["Gold", "Oxygen", "Osmium", "Ozone"], answer: 1),
        .init(tier: 2, es: "¿Quién pintó el Guernica?", en: "Who painted Guernica?",
              optionsES: ["Pablo Picasso", "Salvador Dalí", "Francisco de Goya", "Diego Velázquez"],
              optionsEN: ["Pablo Picasso", "Salvador Dalí", "Francisco Goya", "Diego Velázquez"], answer: 0),
        .init(tier: 2, es: "¿Cuál es el idioma oficial de Brasil?", en: "What is the official language of Brazil?",
              optionsES: ["Español", "Portugués", "Francés", "Inglés"], optionsEN: ["Spanish", "Portuguese", "French", "English"], answer: 1),
        .init(tier: 3, es: "¿Cuál es el hueso más pequeño del cuerpo humano?", en: "What is the smallest bone in the human body?",
              optionsES: ["Estribo", "Martillo", "Yunque", "Falange"], optionsEN: ["Stapes", "Malleus", "Incus", "Phalanx"], answer: 0),
        .init(tier: 3, es: "¿En qué año se hundió el Titanic?", en: "In what year did the Titanic sink?",
              optionsES: ["1912", "1905", "1920", "1898"], optionsEN: ["1912", "1905", "1920", "1898"], answer: 0),
        .init(tier: 3, es: "¿A qué velocidad aproximada viaja la luz?", en: "Roughly how fast does light travel?",
              optionsES: ["300.000 km por segundo", "150.000 km por segundo", "30.000 km por segundo", "Un millón de km por segundo"],
              optionsEN: ["300,000 km per second", "150,000 km per second", "30,000 km per second", "One million km per second"], answer: 0),
        .init(tier: 3, es: "¿Qué científica ganó premios Nobel en dos ciencias distintas?", en: "Which scientist won Nobel Prizes in two different sciences?",
              optionsES: ["Marie Curie", "Rosalind Franklin", "Ada Lovelace", "Lise Meitner"],
              optionsEN: ["Marie Curie", "Rosalind Franklin", "Ada Lovelace", "Lise Meitner"], answer: 0),
        .init(tier: 3, es: "¿Cuál es la capital de Mongolia?", en: "What is the capital of Mongolia?",
              optionsES: ["Ulán Bator", "Astaná", "Biskek", "Taskent"], optionsEN: ["Ulaanbaatar", "Astana", "Bishkek", "Tashkent"], answer: 0),
        .init(tier: 3, es: "¿Cuántos corazones tiene un pulpo?", en: "How many hearts does an octopus have?",
              optionsES: ["Uno", "Dos", "Tres", "Cuatro"], optionsEN: ["One", "Two", "Three", "Four"], answer: 2),
        .init(tier: 3, es: "¿Qué compositor siguió componiendo después de quedar sordo?", en: "Which composer kept composing after going deaf?",
              optionsES: ["Beethoven", "Chopin", "Vivaldi", "Haydn"], optionsEN: ["Beethoven", "Chopin", "Vivaldi", "Haydn"], answer: 0),
        .init(tier: 3, es: "¿Qué gas es el más abundante en la atmósfera de la Tierra?", en: "Which gas is most abundant in Earth's atmosphere?",
              optionsES: ["Oxígeno", "Nitrógeno", "Dióxido de carbono", "Argón"], optionsEN: ["Oxygen", "Nitrogen", "Carbon dioxide", "Argon"], answer: 1),
    ]
}
