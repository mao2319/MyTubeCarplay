import Foundation

/// Interpretación de lo que dice el jugador: letras, números y opciones A/B/C.
enum GameText {
    /// Minúsculas, sin tildes (conserva la ñ), sin signos y con espacios simples.
    static func normalize(_ text: String) -> String {
        let protected = text.lowercased().replacingOccurrences(of: "ñ", with: "\u{1}")
        let folded = protected.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .replacingOccurrences(of: "\u{1}", with: "ñ")
        let cleaned = String(folded.map { $0.isLetter || $0.isNumber ? $0 : " " })
        return cleaned.split(separator: " ").joined(separator: " ")
    }

    // MARK: - Letras (ahorcado)

    static let spanishLetters: [String: Character] = [
        "a": "a", "be": "b", "be larga": "b", "be grande": "b", "ce": "c", "se": "c", "de": "d", "e": "e",
        "efe": "f", "ge": "g", "je": "g", "hache": "h", "ache": "h", "i": "i", "i latina": "i", "jota": "j",
        "ka": "k", "ca": "k", "ele": "l", "eme": "m", "ene": "n", "eñe": "ñ", "enie": "ñ", "o": "o", "pe": "p",
        "cu": "q", "erre": "r", "ere": "r", "ese": "s", "te": "t", "u": "u", "uve": "v", "ve": "v",
        "ve corta": "v", "ve chica": "v", "uve doble": "w", "doble ve": "w", "doble u": "w", "doble uve": "w",
        "equis": "x", "i griega": "y", "ye": "y", "zeta": "z", "seta": "z", "ceta": "z",
    ]

    static let englishLetters: [String: Character] = [
        "a": "a", "ay": "a", "be": "b", "bee": "b", "see": "c", "sea": "c", "cee": "c", "dee": "d", "e": "e",
        "ef": "f", "eff": "f", "gee": "g", "jee": "g", "aitch": "h", "haitch": "h", "i": "i", "eye": "i",
        "jay": "j", "kay": "k", "el": "l", "elle": "l", "em": "m", "en": "n", "oh": "o", "o": "o", "pee": "p",
        "pea": "p", "queue": "q", "cue": "q", "are": "r", "ar": "r", "es": "s", "ess": "s", "tea": "t",
        "tee": "t", "you": "u", "u": "u", "vee": "v", "double you": "w", "double u": "w", "ex": "x",
        "why": "y", "zee": "z", "zed": "z",
    ]

    /// "la letra a", "a de avión", "be larga", "the letter c", "c as in cat" → letra.
    static func letter(from raw: String, language: GameLanguage) -> Character? {
        var text = normalize(raw)
        let prefixes = language == .es
            ? ["la letra ", "letra ", "la ", "una ", "con la ", "con "]
            : ["the letter ", "letter ", "the ", "a letter "]
        for prefix in prefixes where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
            break
        }
        let separators = language == .es ? [" de ", " como ", " por favor"] : [" as in ", " like ", " for ", " please"]
        for separator in separators {
            if let range = text.range(of: separator) { text = String(text[..<range.lowerBound]) }
        }
        text = text.trimmingCharacters(in: .whitespaces)
        if text.count == 1, let char = text.first, char.isLetter { return char }
        return (language == .es ? spanishLetters : englishLetters)[text]
    }

    // MARK: - Números

    static func number(from raw: String, language: GameLanguage) -> Int? {
        let words: [String: Int] = language == .es
            ? ["uno": 1, "una": 1, "un": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5, "solo": 1, "yo solo": 1]
            : ["one": 1, "won": 1, "two": 2, "to": 2, "too": 2, "three": 3, "four": 4, "for": 4, "five": 5, "just me": 1]
        let text = normalize(raw)
        if let value = words[text] { return value }
        for token in text.split(separator: " ") {
            if let value = Int(token) { return value }
            if let value = words[String(token)] { return value }
        }
        return nil
    }

    // MARK: - Opciones A/B/C

    /// Índice de la opción elegida: por letra ("la b", "opción c", "bee"), ordinal ("la primera")
    /// o diciendo el contenido ("Brasil", "Bohemian Rhapsody").
    static func option(from raw: String, options: [String], language: GameLanguage) -> Int? {
        var text = normalize(raw)
        let prefixes = language == .es
            ? ["la opcion ", "opcion ", "la respuesta ", "respuesta ", "la letra ", "letra ", "la ", "es la ", "es "]
            : ["option ", "answer ", "the answer is ", "letter ", "the ", "its ", "it s "]
        for prefix in prefixes where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
            break
        }
        let letterNames: [[String]] = language == .es
            ? [["a"], ["b", "be"], ["c", "ce", "se"], ["d", "de"]]
            : [["a", "ay"], ["b", "be", "bee"], ["c", "see", "sea", "cee"], ["d", "dee"]]
        let ordinals: [[String]] = language == .es
            ? [["primera", "primero", "uno"], ["segunda", "segundo", "dos"], ["tercera", "tercero", "tres"], ["cuarta", "cuarto", "cuatro"]]
            : [["first", "one"], ["second", "two"], ["third", "three"], ["fourth", "four"]]
        for index in options.indices where index < letterNames.count {
            if letterNames[index].contains(text) || ordinals[index].contains(text) { return index }
        }
        // Por contenido: la opción más larga que aparezca en la respuesta (o viceversa).
        let normalizedOptions = options.map { normalize(clean($0)) }
        var best: (index: Int, length: Int)?
        for (index, option) in normalizedOptions.enumerated() where !option.isEmpty {
            let matches = text.contains(option) || (text.count >= 3 && option.contains(text))
            if matches, option.count > (best?.length ?? 0) { best = (index, option.count) }
        }
        return best?.index
    }

    /// Quita lo que va entre paréntesis o después de " - " (versiones, "feat.").
    static func clean(_ title: String) -> String {
        var result = title
        for marker in [" (", " [", " - "] {
            if let range = result.range(of: marker) { result = String(result[..<range.lowerBound]) }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    static let optionLetters = ["A", "B", "C", "D"]
}

// MARK: - Sí / no y respuestas graduadas

extension GameText {
    /// Respuesta del jugador al Genio: 1 = sí, 0,75 = probablemente, 0,5 = no sé, 0,25 = probablemente no, 0 = no.
    enum Graded: Double, Equatable {
        case yes = 1, probably = 0.75, unknown = 0.5, probablyNot = 0.25, no = 0
    }

    static func yesNo(from raw: String, language: GameLanguage) -> Bool? {
        switch graded(from: raw, language: language) {
        case .yes, .probably: return true
        case .no, .probablyNot: return false
        default: return nil
        }
    }

    static func graded(from raw: String, language: GameLanguage) -> Graded? {
        let text = normalize(raw)
        let table: [(Graded, [String])] = language == .es
            ? [(.probablyNot, ["probablemente no", "creo que no", "tal vez no", "quizas no", "no creo", "casi no"]),
               (.probably, ["probablemente", "creo que si", "tal vez", "quizas", "puede ser", "casi", "mas o menos"]),
               (.unknown, ["no se", "ni idea", "no estoy seguro", "no lo se", "no sabria"]),
               (.yes, ["si", "claro", "por supuesto", "correcto", "exacto", "afirmativo", "obvio", "sip", "aja", "dale", "listo", "vale", "ok"]),
               (.no, ["no", "nop", "para nada", "negativo", "nunca", "nel"])]
            : [(.probablyNot, ["probably not", "i don t think so", "maybe not", "not really"]),
               (.probably, ["probably", "i think so", "maybe", "kind of", "sort of", "perhaps"]),
               (.unknown, ["i don t know", "don t know", "no idea", "not sure", "dunno"]),
               (.yes, ["yes", "yeah", "yep", "sure", "of course", "correct", "right", "absolutely", "ok", "okay"]),
               (.no, ["no", "nope", "nah", "not at all", "never"])]
        // Primero frases exactas, luego frases contenidas (las compuestas van antes que "si"/"no").
        for (value, phrases) in table where phrases.contains(text) { return value }
        for (value, phrases) in table {
            for phrase in phrases where phrase.count > 2 && (text.hasPrefix(phrase + " ") || text.hasSuffix(" " + phrase) || text.contains(" \(phrase) ")) {
                return value
            }
        }
        if text.hasPrefix(language == .es ? "si " : "yes ") { return .yes }
        if text.hasPrefix("no ") { return .no }
        return nil
    }
}
