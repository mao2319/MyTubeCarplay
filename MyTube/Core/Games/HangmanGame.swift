import Foundation

/// Ahorcado por voz, mejorado:
/// - 3 palabras por partida (marcador acumulado) de categorías al azar de la base de conocimiento.
/// - Dibujo que se completa con cada error, sonidos de acierto/error y frases variadas.
/// - "Pista": revela una letra a cambio de un intento. "Deletrear": repite la palabra oculta.
struct HangmanGame: VoiceGame {
    static let maxLives = 6
    static let rounds = 3

    func play(_ s: GameSession) async throws {
        let lang = s.language
        var total = 0
        var usedWords = Set<String>()
        try await s.say(s.pick(
            ["¡Ahorcado! Tres palabras. Di una letra, la palabra completa, o pide una pista.",
             "¡Salvemos al muñeco! Adivina tres palabras. Puedes decir letras, la palabra o «pista»."],
            ["Hangman! Three words. Say a letter, the whole word, or ask for a hint.",
             "Let's save the stick figure! Guess three words. Say letters, the word, or “hint”."]))

        for round in 1...Self.rounds {
            guard let pick = HangmanBank.randomWord(lang, excluding: usedWords) else { break }
            let (category, word) = pick
            usedWords.insert(word)
            let won = try await playWord(word, category: category, round: round, s: s)
            if won { total += 1 }
            s.score = s.t("Palabras: \(total)/\(round)", "Words: \(total)/\(round)")
            if round < Self.rounds { try await Task.sleep(for: .milliseconds(600)) }
        }
        s.visual = .emoji(total == Self.rounds ? "🏆" : total > 0 ? "🙂" : "💀")
        s.headline = s.t("\(total) de \(Self.rounds)", "\(total) of \(Self.rounds)")
        s.detail = ""
        try await s.sfx(total > 0 ? .fanfare : .reveal)
        try await s.say(s.t("Fin del ahorcado. Adivinaste \(total) de \(Self.rounds) palabras.", "Hangman over. You guessed \(total) of \(Self.rounds) words."))
    }

    /// Juega una palabra; devuelve true si la adivinó.
    private func playWord(_ word: String, category: String, round: Int, s: GameSession) async throws -> Bool {
        let lang = s.language
        let letters = Array(word.uppercased())
        let target = Array(GameText.normalize(word))
        var found = Set<Character>()
        var wrong: [Character] = []
        var lives = Self.maxLives
        var hintsUsed = 0
        var silences = 0

        func masked() -> String {
            zip(letters, target).map { found.contains($0.1) || !$0.1.isLetter ? String($0.0) : "_" }.joined(separator: " ")
        }
        func positions(_ letter: Character) -> [Int] {
            target.enumerated().filter { $0.element == letter }.map { $0.offset + 1 }
        }
        func positionsText(_ list: [Int]) -> String {
            let numbers = list.map(String.init)
            let joined = numbers.count > 1 ? numbers.dropLast().joined(separator: ", ") + s.t(" y ", " and ") + numbers.last! : numbers.first ?? ""
            return list.count > 1 ? s.t("en las posiciones \(joined)", "in positions \(joined)") : s.t("en la posición \(joined)", "in position \(joined)")
        }
        func missing() -> Int { target.filter { $0.isLetter && !found.contains($0) }.count }
        /// Resumen hablado sin "rayas": letras encontradas con su posición y cuántas faltan.
        func progress() -> String {
            let known = Array(Set(target.filter { found.contains($0) })).sorted { (positions($0).first ?? 0) < (positions($1).first ?? 0) }
            guard !known.isEmpty else {
                return s.t("Aún no tienes letras. La palabra tiene \(target.count) letras.", "No letters yet. The word has \(target.count) letters.")
            }
            let parts = known.map { s.t("la \(String($0).uppercased()) ", "\(String($0).uppercased()) ") + positionsText(positions($0)) }
            return s.t("Tienes ", "You have ") + parts.joined(separator: "; ") + ". " + s.t("Faltan \(missing()) letras.", "\(missing()) letters to go.")
        }
        func refresh() {
            s.visual = .hangman(misses: Self.maxLives - lives, maxMisses: Self.maxLives)
            s.headline = masked()
            s.detail = wrong.isEmpty ? category : "\(category) · ✗ " + wrong.map { String($0).uppercased() }.joined(separator: " ")
            s.options = []
        }
        func solved() -> Bool { target.allSatisfy { !$0.isLetter || found.contains($0) } }

        refresh()
        try await s.sfx(.whoosh)
        try await s.say(s.t("Palabra \(round). Categoría: \(category). Tiene \(target.count) letras. Si te pierdes, pregunta: ¿cómo va?",
                            "Word \(round). Category: \(category). It has \(target.count) letters. If you get lost, ask: status."))

        while lives > 0 {
            refresh()
            let prompt = lives <= 2
                ? s.t("¡Cuidado, quedan \(lives) intentos! ¿Qué letra?", "Careful, \(lives) tries left! Which letter?")
                : s.pick(["¿Qué letra?", "Tu turno.", "Dime una letra.", "¿Otra letra?"], ["Which letter?", "Your turn.", "Give me a letter.", "Another letter?"])
            guard let answer = try await s.ask(prompt) else {
                silences += 1
                if silences >= 3 { break }
                continue
            }
            silences = 0
            let text = GameText.normalize(answer)
            let compact = text.replacingOccurrences(of: " ", with: "")

            if ["como va", "como voy", "estado", "deletrea", "deletrear", "que tengo", "repasa", "how is it going", "status", "spell it", "what do i have"].contains(text) {
                try await s.say(progress())
                continue
            }
            if ["pista", "una pista", "dame una pista", "ayuda", "hint", "a hint", "give me a hint", "help"].contains(text) {
                guard lives > 1, hintsUsed < 2, let hidden = target.first(where: { $0.isLetter && !found.contains($0) }) else {
                    try await s.say(s.t("Ya no puedo darte más pistas.", "I can't give you more hints."))
                    continue
                }
                hintsUsed += 1
                lives -= 1
                found.insert(hidden)
                try await s.sfx(.reveal)
                try await s.say(s.t("Pista: la palabra tiene la letra \(String(hidden).uppercased()). Te costó un intento.",
                                    "Hint: the word has the letter \(String(hidden).uppercased()). That cost you a try."))
                if solved() { break }
                continue
            }
            if compact == String(target).replacingOccurrences(of: " ", with: "") {
                found.formUnion(target)
                refresh()
                try await s.cheer(s.t("¡La palabra era \(word)!", "The word was \(word)!"))
                return true
            }
            if let letter = GameText.letter(from: answer, language: lang) {
                let name = String(letter).uppercased()
                if found.contains(letter) || wrong.contains(letter) {
                    try await s.say(s.pick(["Ya dijiste la \(name).", "La \(name) ya salió."], ["You already said \(name).", "\(name) was already used."]))
                } else if target.contains(letter) {
                    found.insert(letter)
                    let count = target.filter { $0 == letter }.count
                    refresh()
                    if solved() {
                        try await s.cheer(s.t("¡Completaste \(word)!", "You completed \(word)!"))
                        return true
                    }
                    try await s.sfx(.correct)
                    let left = missing()
                    let base = count == 1
                        ? s.pick(["¡Sí! La \(name) está \(positionsText(positions(letter))).", "¡Bien! \(name), \(positionsText(positions(letter)))."],
                                 ["Yes! \(name) is \(positionsText(positions(letter))).", "Nice! \(name), \(positionsText(positions(letter)))."])
                        : s.t("¡Sí! Hay \(count) letras \(name), \(positionsText(positions(letter))).", "Yes! There are \(count) \(name)'s, \(positionsText(positions(letter))).")
                    try await s.say(base + (left <= 3 ? s.t(" ¡Solo faltan \(left)!", " Only \(left) to go!") : ""))
                } else {
                    wrong.append(letter)
                    lives -= 1
                    refresh()
                    try await s.sfx(.wrong)
                    if lives > 0 { try await s.say(s.pick(["No hay \(name).", "Uy, la \(name) no está."], ["No \(name).", "Oops, no \(name)."])) }
                }
            } else if compact.count >= 3 {
                lives -= 1
                refresh()
                try await s.sfx(.wrong)
                if lives > 0 { try await s.say(s.t("No es esa palabra.", "That's not the word.")) }
            } else {
                try await s.say(s.t("No entendí. Di una letra, por ejemplo: la eme.", "I didn't get that. Say a letter, like: the letter M."))
            }
        }
        found.formUnion(target)
        refresh()
        s.visual = .hangman(misses: Self.maxLives, maxMisses: Self.maxLives)
        try await s.sfx(.boom)
        try await s.say(s.t("¡Oh no! La palabra era \(word).", "Oh no! The word was \(word)."))
        return false
    }
}

enum HangmanBank {
    struct Category { let name: String; let words: [String] }

    /// Banco del código + `hangman.json` + palabras generadas (países y animales).
    static func categories(_ language: GameLanguage) -> [Category] {
        var all = (language == .es ? spanish : english) + KnowledgeBase.hangman(language)
        let locale = Locale(identifier: language.localeIdentifier)
        let countries = FactTables.countries.compactMap { locale.localizedString(forRegionCode: $0.code) }
            .filter { !$0.contains(" ") && $0.count >= 4 }
        all.append(Category(name: language.t("Países", "Countries"), words: countries))
        let animals = AnimalBank.all.map { (language == .es ? $0.namesES : $0.namesEN)[0] }.filter { !$0.contains(" ") }
        all.append(Category(name: language.t("Animales", "Animals"), words: animals))
        return all.filter { !$0.words.isEmpty }
    }

    static func randomWord(_ language: GameLanguage, excluding used: Set<String>) -> (String, String)? {
        let all = categories(language)
        for _ in 0..<10 {
            guard let category = all.randomElement(), let word = category.words.filter({ !used.contains($0) }).randomElement() else { continue }
            return (category.name, word)
        }
        return nil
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
