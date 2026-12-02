import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Trivia en familia con ruleta: gira (con sonido de clics que se frenan), cae en una categoría
/// y hace una pregunta de 3 opciones. 1 a 4 jugadores por turnos. Con Apple Intelligence
/// se generan preguntas nuevas; si no, se usa el banco local (sin repetir en la partida).
struct TriviaGame: VoiceGame {
    static let questionsPerPlayer = 4

    func play(_ s: GameSession) async throws {
        let lang = s.language
        let slices = TriviaCategory.allCases.map { WheelSlice(name: $0.name(lang), symbol: $0.symbol, colorHex: $0.colorHex) }
        s.visual = .wheel(slices: slices, selected: 0, spin: 0)
        try await s.say(s.pick(
            ["¡Bienvenidos a la trivia en familia! Giro la ruleta y les hago una pregunta. Respondan con la letra o con la respuesta.",
             "¡Hora de la trivia! La ruleta elige la categoría. Contesten con A, B o C, o diciendo la respuesta."],
            ["Welcome to family trivia! I spin the wheel and ask a question. Answer with the letter or the answer itself.",
             "Trivia time! The wheel picks the category. Answer with A, B or C, or say the answer."]))

        var players = 1
        s.headline = s.t("¿Cuántos jugadores?", "How many players?")
        s.options = ["1", "2", "3", "4"]
        if let answer = try await s.ask(s.t("¿Cuántos jugadores? Del uno al cuatro.", "How many players? One to four.")),
           let count = GameText.number(from: answer, language: lang), (1...4).contains(count) {
            players = count
        }
        s.options = []

        var scores = Array(repeating: 0, count: players)
        var used = Set<String>()
        let total = players * Self.questionsPerPlayer
        for turn in 0..<total {
            let player = turn % players
            // Girar la ruleta
            let category = TriviaCategory.allCases.randomElement()!
            let selected = TriviaCategory.allCases.firstIndex(of: category)!
            s.headline = players > 1 ? s.t("Turno del jugador \(player + 1)", "Player \(player + 1)'s turn") : s.t("¡Gira la ruleta!", "Spin the wheel!")
            s.detail = ""
            s.visual = .wheel(slices: slices, selected: selected, spin: turn + 1)
            try await s.sfx(.wheelSpin(seconds: 2.6))
            try await s.sfx(.reveal)
            let who = players > 1 ? s.t("Jugador \(player + 1), ", "Player \(player + 1), ") : ""
            try await s.say(who + s.pick(["te tocó \(category.name(lang)).", "¡\(category.name(lang))!", "la ruleta dice: \(category.name(lang))."],
                                         ["you got \(category.name(lang)).", "\(category.name(lang))!", "the wheel says: \(category.name(lang))."]))

            let question = await TriviaSource.question(in: category, language: lang, excluding: used)
            used.insert(question.text)
            let order = Array(question.options.indices).shuffled()
            let labels = order.map { question.options[$0] }
            let correct = order.firstIndex(of: question.answer) ?? 0

            s.headline = question.text
            s.detail = category.name(lang)
            let answer = try await s.ask(question.text + " " + s.present(options: labels), timeout: 10)
            let index = answer.flatMap { GameText.option(from: $0, options: labels, language: lang) }
            if index == correct {
                scores[player] += 1
                try await s.cheer()
            } else {
                try await s.groan(s.t("Era \(labels[correct]).", "It was \(labels[correct])."))
            }
            s.options = []
            s.score = scoreLine(scores, s)
        }

        s.options = []
        s.visual = .emoji("🏆")
        s.headline = s.t("Resultados", "Results")
        s.detail = scoreLine(scores, s)
        try await s.sfx(.fanfare)
        if players == 1 {
            try await s.say(s.t("Fin del juego. Acertaste \(scores[0]) de \(total).", "Game over. You got \(scores[0]) out of \(total)."))
        } else {
            let best = scores.max() ?? 0
            let winners = scores.indices.filter { scores[$0] == best }.map { "\($0 + 1)" }
            try await s.say(winners.count == 1
                ? s.t("¡Gana el jugador \(winners[0]) con \(best) puntos!", "Player \(winners[0]) wins with \(best) points!")
                : s.t("¡Empate entre los jugadores \(winners.joined(separator: " y "))!", "It's a tie between players \(winners.joined(separator: " and "))!"))
        }
    }

    private func scoreLine(_ scores: [Int], _ s: GameSession) -> String {
        if scores.count == 1 { return s.t("Puntos: \(scores[0])", "Score: \(scores[0])") }
        return scores.enumerated().map { "J\($0.offset + 1): \($0.element)" }.joined(separator: "  ·  ")
    }
}

enum TriviaCategory: String, CaseIterable {
    case geography, history, science, art, sports, entertainment

    func name(_ language: GameLanguage) -> String {
        switch self {
        case .geography: language.t("Geografía", "Geography")
        case .history: language.t("Historia", "History")
        case .science: language.t("Ciencia", "Science")
        case .art: language.t("Arte", "Art")
        case .sports: language.t("Deportes", "Sports")
        case .entertainment: language.t("Entretenimiento", "Entertainment")
        }
    }

    var symbol: String {
        switch self {
        case .geography: "globe.americas.fill"
        case .history: "building.columns.fill"
        case .science: "atom"
        case .art: "paintpalette.fill"
        case .sports: "soccerball"
        case .entertainment: "popcorn.fill"
        }
    }

    var colorHex: String {
        switch self {
        case .geography: "#0A84FF"
        case .history: "#FFD60A"
        case .science: "#34C759"
        case .art: "#FF453A"
        case .sports: "#FF9F0A"
        case .entertainment: "#BF5AF2"
        }
    }
}

/// Pregunta lista para jugar en un idioma.
struct TriviaItem {
    let text: String
    let options: [String]
    let answer: Int
}

enum TriviaSource {
    /// Una de cada tres preguntas se genera con Apple Intelligence si está disponible.
    @MainActor
    static func question(in category: TriviaCategory, language: GameLanguage, excluding used: Set<String>) async -> TriviaItem {
        if Int.random(in: 0..<3) == 0, let generated = await generate(category: category, language: language),
           !used.contains(generated.text) {
            return generated
        }
        // Geografía y ciencia también salen de los generadores (capitales, monedas, elementos…).
        if category == .geography || category == .science, Bool.random(),
           let generated = QuestionGenerator.random(language: language, optionCount: 3, category: category),
           !used.contains(generated.text) {
            return TriviaItem(text: generated.text, options: generated.options, answer: generated.answer)
        }
        let all = TriviaBank.all
        let pool = all.filter { $0.category == category && !used.contains($0.text(language)) }
        let fallback = all.filter { !used.contains($0.text(language)) }
        let question = pool.randomElement() ?? fallback.randomElement() ?? TriviaBank.questions[0]
        return TriviaItem(text: question.text(language), options: question.options(language), answer: question.answer)
    }

    @MainActor
    private static func generate(category: TriviaCategory, language: GameLanguage) async -> TriviaItem? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability else { return nil }
            let session = LanguageModelSession(instructions: language.t(
                "Creas preguntas de trivia para toda la familia, fáciles de entender al oído. Responde en una sola línea con el formato: pregunta|opción 1|opción 2|opción 3|número de la correcta (1-3). Solo datos muy conocidos y verificables.",
                "You write family-friendly trivia questions that are easy to understand when spoken. Reply in one line formatted as: question|option 1|option 2|option 3|number of the correct one (1-3). Only well-known, verifiable facts."))
            let prompt = language.t("Una pregunta de \(category.name(language)).", "One \(category.name(language)) question.")
            guard let response = try? await session.respond(to: prompt) else { return nil }
            return parse(response.content)
        }
        #endif
        return nil
    }

    /// "pregunta|a|b|c|2" → TriviaItem.
    static func parse(_ line: String) -> TriviaItem? {
        let parts = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard parts.count == 5, parts[0].count > 8, let number = Int(parts[4].prefix(1)), (1...3).contains(number),
              parts[1...3].allSatisfy({ !$0.isEmpty }) else { return nil }
        return TriviaItem(text: parts[0], options: Array(parts[1...3]), answer: number - 1)
    }
}

struct TriviaQuestion {
    let category: TriviaCategory
    let es: String
    let en: String
    let optionsES: [String]
    let optionsEN: [String]
    let answer: Int

    func text(_ language: GameLanguage) -> String { language == .es ? es : en }
    func options(_ language: GameLanguage) -> [String] { language == .es ? optionsES : optionsEN }
}

enum TriviaBank {
    /// Banco del código + archivo `trivia.json`.
    static var all: [TriviaQuestion] { questions + KnowledgeBase.trivia }

    static let questions: [TriviaQuestion] = [
        // Geografía
        .init(category: .geography, es: "¿Cuál es la capital de Australia?", en: "What is the capital of Australia?",
              optionsES: ["Sídney", "Canberra", "Melbourne"], optionsEN: ["Sydney", "Canberra", "Melbourne"], answer: 1),
        .init(category: .geography, es: "¿Cuál es el río más caudaloso del mundo?", en: "Which river carries the most water in the world?",
              optionsES: ["Nilo", "Amazonas", "Misisipi"], optionsEN: ["Nile", "Amazon", "Mississippi"], answer: 1),
        .init(category: .geography, es: "¿En qué país están las pirámides de Guiza?", en: "In which country are the pyramids of Giza?",
              optionsES: ["México", "Egipto", "Perú"], optionsEN: ["Mexico", "Egypt", "Peru"], answer: 1),
        .init(category: .geography, es: "¿Cuál es el océano más grande?", en: "Which is the largest ocean?",
              optionsES: ["Atlántico", "Índico", "Pacífico"], optionsEN: ["Atlantic", "Indian", "Pacific"], answer: 2),
        .init(category: .geography, es: "¿En qué ciudad está la Torre Eiffel?", en: "In which city is the Eiffel Tower?",
              optionsES: ["Londres", "París", "Roma"], optionsEN: ["London", "Paris", "Rome"], answer: 1),
        .init(category: .geography, es: "¿Cuál es el país más grande del mundo?", en: "What is the largest country in the world?",
              optionsES: ["Canadá", "Rusia", "China"], optionsEN: ["Canada", "Russia", "China"], answer: 1),
        .init(category: .geography, es: "¿Qué país tiene forma de bota?", en: "Which country is shaped like a boot?",
              optionsES: ["Italia", "Chile", "Portugal"], optionsEN: ["Italy", "Chile", "Portugal"], answer: 0),
        .init(category: .geography, es: "¿Cuál es el desierto cálido más grande del mundo?", en: "What is the largest hot desert in the world?",
              optionsES: ["Sahara", "Gobi", "Atacama"], optionsEN: ["Sahara", "Gobi", "Atacama"], answer: 0),
        .init(category: .geography, es: "¿Cuál es la montaña más alta del mundo?", en: "What is the highest mountain in the world?",
              optionsES: ["K2", "Everest", "Aconcagua"], optionsEN: ["K2", "Everest", "Aconcagua"], answer: 1),
        .init(category: .geography, es: "¿Cuál es la moneda de Japón?", en: "What is the currency of Japan?",
              optionsES: ["Yuan", "Yen", "Won"], optionsEN: ["Yuan", "Yen", "Won"], answer: 1),
        // Historia
        .init(category: .history, es: "¿En qué año llegó el ser humano a la Luna?", en: "In what year did humans first land on the Moon?",
              optionsES: ["1969", "1975", "1959"], optionsEN: ["1969", "1975", "1959"], answer: 0),
        .init(category: .history, es: "¿Quién fue el primer presidente de Estados Unidos?", en: "Who was the first president of the United States?",
              optionsES: ["George Washington", "Abraham Lincoln", "Thomas Jefferson"],
              optionsEN: ["George Washington", "Abraham Lincoln", "Thomas Jefferson"], answer: 0),
        .init(category: .history, es: "¿En qué año cayó el Muro de Berlín?", en: "In what year did the Berlin Wall fall?",
              optionsES: ["1989", "1991", "1985"], optionsEN: ["1989", "1991", "1985"], answer: 0),
        .init(category: .history, es: "¿Qué civilización construyó Machu Picchu?", en: "Which civilization built Machu Picchu?",
              optionsES: ["Los incas", "Los mayas", "Los aztecas"], optionsEN: ["The Incas", "The Maya", "The Aztecs"], answer: 0),
        .init(category: .history, es: "¿Quién llegó a América en 1492?", en: "Who reached the Americas in 1492?",
              optionsES: ["Cristóbal Colón", "Fernando de Magallanes", "Américo Vespucio"],
              optionsEN: ["Christopher Columbus", "Ferdinand Magellan", "Amerigo Vespucci"], answer: 0),
        .init(category: .history, es: "¿En qué país comenzó la Revolución Industrial?", en: "In which country did the Industrial Revolution begin?",
              optionsES: ["Inglaterra", "Francia", "Alemania"], optionsEN: ["England", "France", "Germany"], answer: 0),
        .init(category: .history, es: "¿Qué imperio tenía su capital en Tenochtitlan?", en: "Which empire had its capital at Tenochtitlan?",
              optionsES: ["Azteca", "Inca", "Romano"], optionsEN: ["Aztec", "Inca", "Roman"], answer: 0),
        .init(category: .history, es: "¿En qué año terminó la Segunda Guerra Mundial?", en: "In what year did World War II end?",
              optionsES: ["1945", "1939", "1950"], optionsEN: ["1945", "1939", "1950"], answer: 0),
        // Ciencia
        .init(category: .science, es: "¿Cuál es el planeta más grande del sistema solar?", en: "What is the largest planet in the solar system?",
              optionsES: ["Saturno", "Júpiter", "Neptuno"], optionsEN: ["Saturn", "Jupiter", "Neptune"], answer: 1),
        .init(category: .science, es: "¿Qué gas toman las plantas del aire para la fotosíntesis?", en: "Which gas do plants take from the air for photosynthesis?",
              optionsES: ["Oxígeno", "Dióxido de carbono", "Helio"], optionsEN: ["Oxygen", "Carbon dioxide", "Helium"], answer: 1),
        .init(category: .science, es: "¿Cuántos lados tiene un hexágono?", en: "How many sides does a hexagon have?",
              optionsES: ["Cinco", "Seis", "Ocho"], optionsEN: ["Five", "Six", "Eight"], answer: 1),
        .init(category: .science, es: "¿Cuál es el animal terrestre más rápido?", en: "What is the fastest land animal?",
              optionsES: ["León", "Guepardo", "Caballo"], optionsEN: ["Lion", "Cheetah", "Horse"], answer: 1),
        .init(category: .science, es: "¿Cuántos huesos tiene el cuerpo humano adulto?", en: "How many bones does the adult human body have?",
              optionsES: ["206", "186", "226"], optionsEN: ["206", "186", "226"], answer: 0),
        .init(category: .science, es: "¿Qué metal tiene el símbolo químico Au?", en: "Which metal has the chemical symbol Au?",
              optionsES: ["Plata", "Oro", "Cobre"], optionsEN: ["Silver", "Gold", "Copper"], answer: 1),
        .init(category: .science, es: "¿Qué planeta es conocido como el planeta rojo?", en: "Which planet is known as the red planet?",
              optionsES: ["Venus", "Marte", "Mercurio"], optionsEN: ["Venus", "Mars", "Mercury"], answer: 1),
        .init(category: .science, es: "¿Qué vitamina produce el cuerpo con la luz del sol?", en: "Which vitamin does the body make from sunlight?",
              optionsES: ["Vitamina C", "Vitamina D", "Vitamina A"], optionsEN: ["Vitamin C", "Vitamin D", "Vitamin A"], answer: 1),
        .init(category: .science, es: "¿Cuál es el animal más grande del planeta?", en: "What is the largest animal on Earth?",
              optionsES: ["Elefante africano", "Ballena azul", "Tiburón ballena"], optionsEN: ["African elephant", "Blue whale", "Whale shark"], answer: 1),
        .init(category: .science, es: "¿Quién formuló la teoría de la relatividad?", en: "Who developed the theory of relativity?",
              optionsES: ["Isaac Newton", "Albert Einstein", "Nikola Tesla"], optionsEN: ["Isaac Newton", "Albert Einstein", "Nikola Tesla"], answer: 1),
        .init(category: .science, es: "¿Cuál es el hueso más largo del cuerpo?", en: "What is the longest bone in the body?",
              optionsES: ["Fémur", "Húmero", "Tibia"], optionsEN: ["Femur", "Humerus", "Tibia"], answer: 0),
        // Arte
        .init(category: .art, es: "¿Quién pintó la Mona Lisa?", en: "Who painted the Mona Lisa?",
              optionsES: ["Leonardo da Vinci", "Pablo Picasso", "Vincent van Gogh"],
              optionsEN: ["Leonardo da Vinci", "Pablo Picasso", "Vincent van Gogh"], answer: 0),
        .init(category: .art, es: "¿Quién escribió Cien años de soledad?", en: "Who wrote One Hundred Years of Solitude?",
              optionsES: ["Gabriel García Márquez", "Pablo Neruda", "Mario Vargas Llosa"],
              optionsEN: ["Gabriel García Márquez", "Pablo Neruda", "Mario Vargas Llosa"], answer: 0),
        .init(category: .art, es: "¿Quién pintó La noche estrellada?", en: "Who painted The Starry Night?",
              optionsES: ["Vincent van Gogh", "Claude Monet", "Salvador Dalí"], optionsEN: ["Vincent van Gogh", "Claude Monet", "Salvador Dalí"], answer: 0),
        .init(category: .art, es: "¿Quién escribió Don Quijote de la Mancha?", en: "Who wrote Don Quixote?",
              optionsES: ["Miguel de Cervantes", "Lope de Vega", "Federico García Lorca"],
              optionsEN: ["Miguel de Cervantes", "Lope de Vega", "Federico García Lorca"], answer: 0),
        .init(category: .art, es: "¿Qué pintora mexicana es famosa por sus autorretratos?", en: "Which Mexican painter is famous for her self-portraits?",
              optionsES: ["Frida Kahlo", "Tarsila do Amaral", "Remedios Varo"], optionsEN: ["Frida Kahlo", "Tarsila do Amaral", "Remedios Varo"], answer: 0),
        .init(category: .art, es: "¿En qué museo está la Mona Lisa?", en: "In which museum is the Mona Lisa?",
              optionsES: ["El Louvre", "El Prado", "El MoMA"], optionsEN: ["The Louvre", "The Prado", "MoMA"], answer: 0),
        .init(category: .art, es: "¿Quién compuso la Quinta Sinfonía?", en: "Who composed the Fifth Symphony?",
              optionsES: ["Beethoven", "Mozart", "Bach"], optionsEN: ["Beethoven", "Mozart", "Bach"], answer: 0),
        .init(category: .art, es: "¿Quién esculpió el David?", en: "Who sculpted the David?",
              optionsES: ["Miguel Ángel", "Donatello", "Rodin"], optionsEN: ["Michelangelo", "Donatello", "Rodin"], answer: 0),
        // Deportes
        .init(category: .sports, es: "¿Cuántos jugadores tiene un equipo de fútbol en la cancha?", en: "How many players does a soccer team have on the field?",
              optionsES: ["Nueve", "Once", "Diez"], optionsEN: ["Nine", "Eleven", "Ten"], answer: 1),
        .init(category: .sports, es: "¿En qué deporte se usa un disco llamado puck?", en: "In which sport is a puck used?",
              optionsES: ["Hockey sobre hielo", "Curling", "Polo"], optionsEN: ["Ice hockey", "Curling", "Polo"], answer: 0),
        .init(category: .sports, es: "¿Qué país ganó el Mundial de fútbol de 2022?", en: "Which country won the 2022 FIFA World Cup?",
              optionsES: ["Francia", "Argentina", "Brasil"], optionsEN: ["France", "Argentina", "Brazil"], answer: 1),
        .init(category: .sports, es: "¿Cuántos anillos tiene la bandera olímpica?", en: "How many rings are on the Olympic flag?",
              optionsES: ["Cinco", "Seis", "Cuatro"], optionsEN: ["Five", "Six", "Four"], answer: 0),
        .init(category: .sports, es: "¿En qué deporte brilló Michael Jordan?", en: "Which sport did Michael Jordan star in?",
              optionsES: ["Baloncesto", "Béisbol", "Tenis"], optionsEN: ["Basketball", "Baseball", "Tennis"], answer: 0),
        .init(category: .sports, es: "¿Cada cuántos años se juega el Mundial de fútbol?", en: "How often is the FIFA World Cup held?",
              optionsES: ["Cada cuatro años", "Cada dos años", "Cada cinco años"], optionsEN: ["Every four years", "Every two years", "Every five years"], answer: 0),
        .init(category: .sports, es: "¿Qué país ha ganado más Mundiales de fútbol?", en: "Which country has won the most FIFA World Cups?",
              optionsES: ["Brasil", "Alemania", "Italia"], optionsEN: ["Brazil", "Germany", "Italy"], answer: 0),
        .init(category: .sports, es: "¿En qué deporte se batea un jonrón?", en: "In which sport do you hit a home run?",
              optionsES: ["Béisbol", "Críquet", "Golf"], optionsEN: ["Baseball", "Cricket", "Golf"], answer: 0),
        // Entretenimiento
        .init(category: .entertainment, es: "¿A quién llaman el Rey del Pop?", en: "Who is called the King of Pop?",
              optionsES: ["Elvis Presley", "Michael Jackson", "Prince"], optionsEN: ["Elvis Presley", "Michael Jackson", "Prince"], answer: 1),
        .init(category: .entertainment, es: "¿Qué banda grabó el álbum Abbey Road?", en: "Which band recorded the album Abbey Road?",
              optionsES: ["The Rolling Stones", "The Beatles", "Queen"], optionsEN: ["The Rolling Stones", "The Beatles", "Queen"], answer: 1),
        .init(category: .entertainment, es: "¿Qué instrumento tocaba Jimi Hendrix?", en: "Which instrument did Jimi Hendrix play?",
              optionsES: ["Batería", "Guitarra", "Piano"], optionsEN: ["Drums", "Guitar", "Piano"], answer: 1),
        .init(category: .entertainment, es: "¿Cómo se llama el ratón más famoso de Disney?", en: "What is the name of Disney's most famous mouse?",
              optionsES: ["Mickey", "Jerry", "Speedy"], optionsEN: ["Mickey", "Jerry", "Speedy"], answer: 0),
        .init(category: .entertainment, es: "¿Qué superhéroe protege Ciudad Gótica?", en: "Which superhero protects Gotham City?",
              optionsES: ["Batman", "Superman", "Spider-Man"], optionsEN: ["Batman", "Superman", "Spider-Man"], answer: 0),
        .init(category: .entertainment, es: "¿Cómo se llama el vaquero de Toy Story?", en: "What is the name of the cowboy in Toy Story?",
              optionsES: ["Woody", "Buzz", "Andy"], optionsEN: ["Woody", "Buzz", "Andy"], answer: 0),
        .init(category: .entertainment, es: "¿En qué saga aparece Darth Vader?", en: "In which saga does Darth Vader appear?",
              optionsES: ["Star Wars", "Star Trek", "Matrix"], optionsEN: ["Star Wars", "Star Trek", "The Matrix"], answer: 0),
        .init(category: .entertainment, es: "¿Cuántas cuerdas tiene una guitarra clásica?", en: "How many strings does a classical guitar have?",
              optionsES: ["Cuatro", "Seis", "Doce"], optionsEN: ["Four", "Six", "Twelve"], answer: 1),
    ]
}
