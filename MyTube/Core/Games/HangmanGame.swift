import Foundation

/// Ahorcado por voz: la app dice la palabra oculta y el jugador dice letras o la palabra completa.
struct HangmanGame: VoiceGame {
    static let maxLives = 6

    func play(_ s: GameSession) async throws {
        let lang = s.language
        guard let category = HangmanBank.categories(lang).randomElement(),
              let word = category.words.randomElement() else { return }
        let letters = Array(word.uppercased())
        let target = Array(GameText.normalize(word))
        var found = Set<Character>()
        var wrong: [Character] = []
        var lives = Self.maxLives
        var silences = 0

        func masked() -> String {
            zip(letters, target).map { found.contains($0.1) ? String($0.0) : "_" }.joined(separator: " ")
        }
        func spokenMask() -> String {
            zip(letters, target).map { found.contains($0.1) ? String($0.0) : s.t("raya", "blank") }
                .joined(separator: ", ")
        }
        func refresh() {
            s.headline = masked()
            s.detail = wrong.isEmpty ? category.name : "\(category.name) · " + wrong.map { String($0).uppercased() }.joined(separator: " ")
            s.score = s.t("Intentos: \(lives)", "Tries left: \(lives)")
        }
        func solved() -> Bool { target.allSatisfy { found.contains($0) } }

        refresh()
        try await s.say(s.t(
            "Ahorcado. Categoría: \(category.name). La palabra tiene \(target.count) letras. Di una letra, o la palabra completa si ya la sabes.",
            "Hangman. Category: \(category.name). The word has \(target.count) letters. Say a letter, or the whole word if you know it."))

        while lives > 0 {
            refresh()
            let prompt = s.t("\(spokenMask()). Quedan \(lives) intentos.", "\(spokenMask()). \(lives) tries left.")
            guard let answer = try await s.ask(prompt) else {
                silences += 1
                if silences >= 3 {
                    try await s.say(s.t("No te escucho. La palabra era \(word). ¡Hasta la próxima!",
                                        "I can't hear you. The word was \(word). See you next time!"))
                    return
                }
                continue
            }
            silences = 0
            let compact = GameText.normalize(answer).replacingOccurrences(of: " ", with: "")
            if compact == String(target) {
                found.formUnion(target)
                refresh()
                try await s.say(s.t("¡Correcto! La palabra era \(word). ¡Ganaste!", "Correct! The word was \(word). You win!"))
                return
            }
            if let letter = GameText.letter(from: answer, language: lang) {
                let name = String(letter).uppercased()
                if found.contains(letter) || wrong.contains(letter) {
                    try await s.say(s.t("Ya dijiste la \(name).", "You already said \(name)."))
                } else if target.contains(letter) {
                    found.insert(letter)
                    let count = target.filter { $0 == letter }.count
                    refresh()
                    if solved() {
                        try await s.say(s.t("¡Sí! Completaste la palabra: \(word). ¡Ganaste!",
                                            "Yes! You completed the word: \(word). You win!"))
                        return
                    }
                    try await s.say(count == 1
                        ? s.t("¡Sí! Hay una \(name).", "Yes! There is one \(name).")
                        : s.t("¡Sí! Hay \(count) letras \(name).", "Yes! There are \(count) \(name)'s."))
                } else {
                    wrong.append(letter)
                    lives -= 1
                    refresh()
                    if lives > 0 { try await s.say(s.t("No hay \(name).", "No \(name).")) }
                }
            } else if compact.count >= 3 {
                lives -= 1
                refresh()
                if lives > 0 { try await s.say(s.t("No es esa palabra.", "That's not the word.")) }
            } else {
                try await s.say(s.t("No entendí. Di una letra, por ejemplo: la a.", "I didn't get that. Say a letter, like: the letter A."))
            }
        }
        found.formUnion(target)
        refresh()
        try await s.say(s.t("Se acabaron los intentos. La palabra era \(word).", "Out of tries. The word was \(word)."))
    }
}

enum HangmanBank {
    struct Category { let name: String; let words: [String] }

    static func categories(_ language: GameLanguage) -> [Category] {
        language == .es ? spanish : english
    }

    static let spanish: [Category] = [
        Category(name: "Animales", words: ["elefante", "jirafa", "tortuga", "mariposa", "delfín", "cocodrilo",
                                           "pingüino", "caballo", "conejo", "murciélago", "canguro", "ardilla"]),
        Category(name: "Frutas", words: ["manzana", "naranja", "sandía", "fresa", "piña", "mango", "cereza",
                                         "papaya", "guayaba", "banano", "durazno", "maracuyá"]),
        Category(name: "Objetos", words: ["paraguas", "lámpara", "tijeras", "almohada", "reloj", "cuaderno",
                                          "ventana", "teléfono", "bicicleta", "espejo", "linterna", "mochila"]),
        Category(name: "Lugares", words: ["montaña", "playa", "ciudad", "desierto", "volcán", "biblioteca",
                                          "hospital", "aeropuerto", "estadio", "mercado", "castillo", "isla"]),
        Category(name: "Comida", words: ["arepa", "empanada", "hamburguesa", "chocolate", "galleta", "sopa",
                                         "tamal", "ensalada", "queso", "helado", "pizza", "tortilla"]),
    ]

    static let english: [Category] = [
        Category(name: "Animals", words: ["elephant", "giraffe", "turtle", "butterfly", "dolphin", "crocodile",
                                          "penguin", "horse", "rabbit", "kangaroo", "squirrel", "octopus"]),
        Category(name: "Fruits", words: ["apple", "orange", "watermelon", "strawberry", "pineapple", "mango",
                                         "cherry", "banana", "grape", "peach", "coconut", "lemon"]),
        Category(name: "Objects", words: ["umbrella", "lamp", "scissors", "pillow", "clock", "notebook",
                                          "window", "telephone", "bicycle", "mirror", "flashlight", "backpack"]),
        Category(name: "Places", words: ["mountain", "beach", "city", "desert", "volcano", "library",
                                         "hospital", "airport", "stadium", "market", "castle", "island"]),
        Category(name: "Food", words: ["pancake", "sandwich", "hamburger", "chocolate", "cookie", "soup",
                                       "salad", "cheese", "pizza", "popcorn", "noodles", "burrito"]),
    ]
}
