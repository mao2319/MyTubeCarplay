import Foundation

/// Trivia en familia: preguntas con tres opciones, por turnos de 1 a 4 jugadores.
struct TriviaGame: VoiceGame {
    static let questionsPerPlayer = 4

    func play(_ s: GameSession) async throws {
        let lang = s.language
        try await s.say(s.t("Trivia en familia. Respondan con la letra o con la respuesta.",
                            "Family trivia. Answer with the letter or the answer itself."))
        var players = 1
        s.headline = s.t("¿Cuántos jugadores?", "How many players?")
        s.options = ["1", "2", "3", "4"]
        if let answer = try await s.ask(s.t("¿Cuántos jugadores? Di un número del uno al cuatro.",
                                            "How many players? Say a number from one to four.")),
           let count = GameText.number(from: answer, language: lang), (1...4).contains(count) {
            players = count
        }
        s.options = []

        var scores = Array(repeating: 0, count: players)
        let questions = TriviaBank.questions.shuffled().prefix(players * Self.questionsPerPlayer)
        for (number, question) in questions.enumerated() {
            let player = number % players
            // Las opciones se barajan en cada partida.
            let order = Array(question.options(lang).indices).shuffled()
            let labels = order.map { question.options(lang)[$0] }
            let correct = order.firstIndex(of: question.answer) ?? 0

            let who = players > 1 ? s.t("Jugador \(player + 1). ", "Player \(player + 1). ") : ""
            s.headline = question.text(lang)
            s.detail = players > 1 ? s.t("Turno del jugador \(player + 1)", "Player \(player + 1)'s turn") : ""
            let prompt = who + question.text(lang) + " " + s.present(options: labels)
            let answer = try await s.ask(prompt, timeout: 10)
            let index = answer.flatMap { GameText.option(from: $0, options: labels, language: lang) }
            if index == correct {
                scores[player] += 1
                try await s.say(s.t("¡Correcto!", "Correct!"))
            } else {
                try await s.say(s.t("No. Era \(labels[correct]).", "No. It was \(labels[correct])."))
            }
            s.options = []
            s.score = scoreLine(scores, s)
        }

        s.options = []
        s.headline = s.t("Resultados", "Results")
        s.detail = scoreLine(scores, s)
        if players == 1 {
            try await s.say(s.t("Fin. Acertaste \(scores[0]) de \(questions.count).",
                                "Done. You got \(scores[0]) out of \(questions.count)."))
        } else {
            let best = scores.max() ?? 0
            let winners = scores.indices.filter { scores[$0] == best }.map { "\($0 + 1)" }
            let text = winners.count == 1
                ? s.t("¡Gana el jugador \(winners[0]) con \(best) puntos!", "Player \(winners[0]) wins with \(best) points!")
                : s.t("¡Empate entre los jugadores \(winners.joined(separator: " y "))!",
                      "It's a tie between players \(winners.joined(separator: " and "))!")
            try await s.say(text)
        }
    }

    private func scoreLine(_ scores: [Int], _ s: GameSession) -> String {
        if scores.count == 1 { return s.t("Puntos: \(scores[0])", "Score: \(scores[0])") }
        return scores.enumerated().map { "J\($0.offset + 1): \($0.element)" }.joined(separator: "  ·  ")
    }
}

struct TriviaQuestion {
    let es: String
    let en: String
    let optionsES: [String]
    let optionsEN: [String]
    let answer: Int

    func text(_ language: GameLanguage) -> String { language == .es ? es : en }
    func options(_ language: GameLanguage) -> [String] { language == .es ? optionsES : optionsEN }
}

enum TriviaBank {
    static let questions: [TriviaQuestion] = [
        .init(es: "¿Cuál es la capital de Australia?", en: "What is the capital of Australia?",
              optionsES: ["Sídney", "Canberra", "Melbourne"], optionsEN: ["Sydney", "Canberra", "Melbourne"], answer: 1),
        .init(es: "¿Cuál es el planeta más grande del sistema solar?", en: "What is the largest planet in the solar system?",
              optionsES: ["Saturno", "Júpiter", "Neptuno"], optionsEN: ["Saturn", "Jupiter", "Neptune"], answer: 1),
        .init(es: "¿Cuántos jugadores tiene un equipo de fútbol en la cancha?", en: "How many players does a soccer team have on the field?",
              optionsES: ["Nueve", "Once", "Diez"], optionsEN: ["Nine", "Eleven", "Ten"], answer: 1),
        .init(es: "¿Quién pintó la Mona Lisa?", en: "Who painted the Mona Lisa?",
              optionsES: ["Leonardo da Vinci", "Pablo Picasso", "Vincent van Gogh"],
              optionsEN: ["Leonardo da Vinci", "Pablo Picasso", "Vincent van Gogh"], answer: 0),
        .init(es: "¿Cuál es el río más caudaloso del mundo?", en: "Which river carries the most water in the world?",
              optionsES: ["Nilo", "Amazonas", "Misisipi"], optionsEN: ["Nile", "Amazon", "Mississippi"], answer: 1),
        .init(es: "¿En qué país están las pirámides de Guiza?", en: "In which country are the pyramids of Giza?",
              optionsES: ["México", "Egipto", "Perú"], optionsEN: ["Mexico", "Egypt", "Peru"], answer: 1),
        .init(es: "¿Cuál es el océano más grande?", en: "Which is the largest ocean?",
              optionsES: ["Atlántico", "Índico", "Pacífico"], optionsEN: ["Atlantic", "Indian", "Pacific"], answer: 2),
        .init(es: "¿Qué gas toman las plantas del aire para la fotosíntesis?", en: "Which gas do plants take from the air for photosynthesis?",
              optionsES: ["Oxígeno", "Dióxido de carbono", "Helio"], optionsEN: ["Oxygen", "Carbon dioxide", "Helium"], answer: 1),
        .init(es: "¿Cuántos lados tiene un hexágono?", en: "How many sides does a hexagon have?",
              optionsES: ["Cinco", "Seis", "Ocho"], optionsEN: ["Five", "Six", "Eight"], answer: 1),
        .init(es: "¿Qué instrumento tocaba Jimi Hendrix?", en: "Which instrument did Jimi Hendrix play?",
              optionsES: ["Batería", "Guitarra", "Piano"], optionsEN: ["Drums", "Guitar", "Piano"], answer: 1),
        .init(es: "¿Cuál es el animal terrestre más rápido?", en: "What is the fastest land animal?",
              optionsES: ["León", "Guepardo", "Caballo"], optionsEN: ["Lion", "Cheetah", "Horse"], answer: 1),
        .init(es: "¿En qué año llegó el ser humano a la Luna?", en: "In what year did humans first land on the Moon?",
              optionsES: ["1969", "1975", "1959"], optionsEN: ["1969", "1975", "1959"], answer: 0),
        .init(es: "¿Qué país ganó el Mundial de fútbol de 2022?", en: "Which country won the 2022 FIFA World Cup?",
              optionsES: ["Francia", "Argentina", "Brasil"], optionsEN: ["France", "Argentina", "Brazil"], answer: 1),
        .init(es: "¿Quién escribió Cien años de soledad?", en: "Who wrote One Hundred Years of Solitude?",
              optionsES: ["Gabriel García Márquez", "Pablo Neruda", "Mario Vargas Llosa"],
              optionsEN: ["Gabriel García Márquez", "Pablo Neruda", "Mario Vargas Llosa"], answer: 0),
        .init(es: "¿Qué metal tiene el símbolo químico Au?", en: "Which metal has the chemical symbol Au?",
              optionsES: ["Plata", "Oro", "Cobre"], optionsEN: ["Silver", "Gold", "Copper"], answer: 1),
        .init(es: "¿Cuántos huesos tiene el cuerpo humano adulto?", en: "How many bones does the adult human body have?",
              optionsES: ["206", "186", "226"], optionsEN: ["206", "186", "226"], answer: 0),
        .init(es: "¿Qué planeta es conocido como el planeta rojo?", en: "Which planet is known as the red planet?",
              optionsES: ["Venus", "Marte", "Mercurio"], optionsEN: ["Venus", "Mars", "Mercury"], answer: 1),
        .init(es: "¿En qué deporte se usa un disco llamado puck?", en: "In which sport is a puck used?",
              optionsES: ["Hockey sobre hielo", "Curling", "Polo"], optionsEN: ["Ice hockey", "Curling", "Polo"], answer: 0),
        .init(es: "¿A quién llaman el Rey del Pop?", en: "Who is called the King of Pop?",
              optionsES: ["Elvis Presley", "Michael Jackson", "Prince"], optionsEN: ["Elvis Presley", "Michael Jackson", "Prince"], answer: 1),
        .init(es: "¿Cuál es la montaña más alta del mundo?", en: "What is the highest mountain in the world?",
              optionsES: ["K2", "Everest", "Aconcagua"], optionsEN: ["K2", "Everest", "Aconcagua"], answer: 1),
        .init(es: "¿Cuántas cuerdas tiene una guitarra clásica?", en: "How many strings does a classical guitar have?",
              optionsES: ["Cuatro", "Seis", "Doce"], optionsEN: ["Four", "Six", "Twelve"], answer: 1),
        .init(es: "¿Qué vitamina produce el cuerpo con la luz del sol?", en: "Which vitamin does the body make from sunlight?",
              optionsES: ["Vitamina C", "Vitamina D", "Vitamina A"], optionsEN: ["Vitamin C", "Vitamin D", "Vitamin A"], answer: 1),
        .init(es: "¿En qué ciudad está la Torre Eiffel?", en: "In which city is the Eiffel Tower?",
              optionsES: ["Londres", "París", "Roma"], optionsEN: ["London", "Paris", "Rome"], answer: 1),
        .init(es: "¿Cuál es el país más grande del mundo?", en: "What is the largest country in the world?",
              optionsES: ["Canadá", "Rusia", "China"], optionsEN: ["Canada", "Russia", "China"], answer: 1),
        .init(es: "¿Cuál es el animal más grande del planeta?", en: "What is the largest animal on Earth?",
              optionsES: ["Elefante africano", "Ballena azul", "Tiburón ballena"], optionsEN: ["African elephant", "Blue whale", "Whale shark"], answer: 1),
        .init(es: "¿Quién formuló la teoría de la relatividad?", en: "Who developed the theory of relativity?",
              optionsES: ["Isaac Newton", "Albert Einstein", "Nikola Tesla"], optionsEN: ["Isaac Newton", "Albert Einstein", "Nikola Tesla"], answer: 1),
        .init(es: "¿Cuál es la moneda de Japón?", en: "What is the currency of Japan?",
              optionsES: ["Yuan", "Yen", "Won"], optionsEN: ["Yuan", "Yen", "Won"], answer: 1),
        .init(es: "¿De qué país es originaria la pizza?", en: "Which country does pizza come from?",
              optionsES: ["Italia", "Grecia", "España"], optionsEN: ["Italy", "Greece", "Spain"], answer: 0),
        .init(es: "¿Qué banda grabó el álbum Abbey Road?", en: "Which band recorded the album Abbey Road?",
              optionsES: ["The Rolling Stones", "The Beatles", "Queen"], optionsEN: ["The Rolling Stones", "The Beatles", "Queen"], answer: 1),
        .init(es: "¿Cuál es el desierto cálido más grande del mundo?", en: "What is the largest hot desert in the world?",
              optionsES: ["Sahara", "Gobi", "Atacama"], optionsEN: ["Sahara", "Gobi", "Atacama"], answer: 0),
        .init(es: "¿Cuántos días tiene un año bisiesto?", en: "How many days are in a leap year?",
              optionsES: ["365", "366", "364"], optionsEN: ["365", "366", "364"], answer: 1),
        .init(es: "¿Qué país tiene forma de bota?", en: "Which country is shaped like a boot?",
              optionsES: ["Italia", "Chile", "Portugal"], optionsEN: ["Italy", "Chile", "Portugal"], answer: 0),
        .init(es: "¿Cuál es el hueso más largo del cuerpo?", en: "What is the longest bone in the body?",
              optionsES: ["Fémur", "Húmero", "Tibia"], optionsEN: ["Femur", "Humerus", "Tibia"], answer: 0),
        .init(es: "¿Qué idioma tiene más hablantes nativos?", en: "Which language has the most native speakers?",
              optionsES: ["Inglés", "Chino mandarín", "Español"], optionsEN: ["English", "Mandarin Chinese", "Spanish"], answer: 1),
        .init(es: "¿Cuántos colores tiene el arcoíris?", en: "How many colors are in a rainbow?",
              optionsES: ["Seis", "Siete", "Ocho"], optionsEN: ["Six", "Seven", "Eight"], answer: 1),
        .init(es: "¿Qué ave es símbolo de la paz?", en: "Which bird is a symbol of peace?",
              optionsES: ["Paloma", "Águila", "Búho"], optionsEN: ["Dove", "Eagle", "Owl"], answer: 0),
    ]
}
