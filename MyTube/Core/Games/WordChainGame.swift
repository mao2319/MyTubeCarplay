import Foundation
import UIKit
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Palabras encadenadas contra Let's Go MyCar.
/// Español: la palabra empieza con la última sílaba de la anterior. Inglés: con la última letra.
/// Las palabras del jugador se validan con el diccionario del sistema (UITextChecker).
/// Si el banco no tiene respuesta, intenta con Apple Intelligence (iOS 26+, si está disponible).
struct WordChainGame: VoiceGame {
    static let maxStrikes = 3

    func play(_ s: GameSession) async throws {
        let lang = s.language
        var used = Set<String>()
        var strikes = 0
        var chained = 0
        guard var current = WordChain.bank(lang).randomElement() else { return }
        used.insert(GameText.normalize(current))

        try await s.say(s.t(
            "Palabras encadenadas. Cada palabra empieza con la última sílaba de la anterior. No se repiten palabras. Empiezo yo: \(current).",
            "Word chain. Each word starts with the last letter of the previous one. No repeats. I'll start: \(current)."))

        while strikes < Self.maxStrikes {
            let link = WordChain.link(of: current, language: lang)
            s.headline = current.uppercased()
            s.detail = s.t("Empieza con «\(link.uppercased())»", "Starts with “\(link.uppercased())”")
            s.score = s.t("Encadenadas: \(chained) · Fallos: \(strikes)/\(Self.maxStrikes)",
                          "Chained: \(chained) · Misses: \(strikes)/\(Self.maxStrikes)")

            guard let answer = try await s.ask(s.t("Con \(link).", "Starting with \(link)."), timeout: 10) else {
                strikes += 1
                if strikes < Self.maxStrikes { try await s.say(s.t("Se acabó el tiempo.", "Time's up.")) }
                continue
            }
            // Toma la palabra dicha que cumpla la regla (por si dice "mesa" o "la palabra mesa").
            let spoken = answer.split(separator: " ").map(String.init)
            let candidate = spoken.first { GameText.normalize($0).hasPrefix(link) } ?? spoken.last ?? answer
            let normalized = GameText.normalize(candidate)

            if !normalized.hasPrefix(link) {
                strikes += 1
                try await s.say(s.t("\(candidate) no empieza con \(link).", "\(candidate) doesn't start with \(link)."))
                continue
            }
            if used.contains(normalized) {
                strikes += 1
                try await s.say(s.t("\(candidate) ya se dijo.", "\(candidate) was already used."))
                continue
            }
            if normalized.count < 3 || !WordChain.isRealWord(candidate, language: lang) {
                strikes += 1
                try await s.say(s.t("No conozco la palabra \(candidate).", "I don't know the word \(candidate)."))
                continue
            }

            used.insert(normalized)
            chained += 1
            let next = WordChain.link(of: candidate, language: lang)
            s.headline = candidate.uppercased()
            if let reply = await WordChain.reply(startingWith: next, excluding: used, language: lang) {
                used.insert(GameText.normalize(reply))
                current = reply
                try await s.say(s.t("¡Bien! Mi palabra: \(reply).", "Nice! My word: \(reply)."))
            } else {
                s.detail = s.t("¡Ganaste!", "You win!")
                try await s.say(s.t("¡No se me ocurre ninguna palabra con \(next)! Ganaste, encadenaste \(chained).",
                                    "I can't think of a word starting with \(next)! You win with \(chained) words."))
                return
            }
        }
        s.detail = s.t("Fin del juego", "Game over")
        try await s.say(s.t("Fin del juego. Encadenaste \(chained) palabras.", "Game over. You chained \(chained) words."))
    }
}

enum WordChain {
    // MARK: - Regla del eslabón

    static func link(of word: String, language: GameLanguage) -> String {
        language == .es ? lastSyllable(word) : String(GameText.normalize(word).filter(\.isLetter).suffix(1))
    }

    static let clusters: Set<String> = ["bl", "br", "cl", "cr", "dr", "fl", "fr", "gl", "gr", "kl", "kr",
                                        "pl", "pr", "tr", "tl", "ch", "ll", "rr"]

    /// Última sílaba en español (aproximación: diptongos, hiatos de vocales fuertes y grupos consonánticos).
    static func lastSyllable(_ word: String) -> String {
        let chars = Array(GameText.normalize(word).filter(\.isLetter))
        guard !chars.isEmpty else { return "" }
        let vowels: Set<Character> = ["a", "e", "i", "o", "u"]
        let strong: Set<Character> = ["a", "e", "o"]

        var nucleusEnd = chars.count - 1
        while nucleusEnd >= 0, !vowels.contains(chars[nucleusEnd]) { nucleusEnd -= 1 }
        guard nucleusEnd >= 0 else { return String(chars) }

        var start = nucleusEnd
        while start > 0, vowels.contains(chars[start - 1]) {
            if strong.contains(chars[start - 1]) && strong.contains(chars[start]) { break } // hiato
            start -= 1
        }
        var onset = 0
        if start - 1 >= 0, !vowels.contains(chars[start - 1]) {
            onset = 1
            if start - 2 >= 0, !vowels.contains(chars[start - 2]),
               clusters.contains(String([chars[start - 2], chars[start - 1]])) {
                onset = 2
            }
        }
        var syllable = String(chars[(start - onset)...])
        if syllable.hasPrefix("rr") { syllable.removeFirst() } // "perro" → "ro"
        return syllable
    }

    // MARK: - Validación y respuesta

    @MainActor
    static func isRealWord(_ word: String, language: GameLanguage) -> Bool {
        let checker = UITextChecker()
        let available = UITextChecker.availableLanguages
        guard let code = available.first(where: { $0.hasPrefix(language.rawValue) }) else { return true }
        let lower = word.lowercased()
        let range = checker.rangeOfMisspelledWord(in: lower, range: NSRange(location: 0, length: (lower as NSString).length),
                                                  startingAt: 0, wrap: false, language: code)
        return range.location == NSNotFound || bank(language).contains { GameText.normalize($0) == GameText.normalize(word) }
    }

    @MainActor
    static func reply(startingWith link: String, excluding used: Set<String>, language: GameLanguage) async -> String? {
        let options = bank(language).filter {
            let n = GameText.normalize($0)
            return n.hasPrefix(link) && !used.contains(n)
        }
        if let word = options.randomElement() { return word }
        return await aiReply(startingWith: link, excluding: used, language: language)
    }

    @MainActor
    private static func aiReply(startingWith link: String, excluding used: Set<String>, language: GameLanguage) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability else { return nil }
            let session = LanguageModelSession(instructions: language.t(
                "Eres un jugador de palabras encadenadas. Responde solo con un sustantivo común en español, en minúsculas, sin puntuación.",
                "You play a word chain game. Reply with a single common English noun, lowercase, no punctuation."))
            let prompt = language.t("Una palabra que empiece con \"\(link)\".", "One word that starts with \"\(link)\".")
            guard let response = try? await session.respond(to: prompt) else { return nil }
            let word = response.content.split(whereSeparator: { !$0.isLetter }).first.map(String.init) ?? ""
            let normalized = GameText.normalize(word)
            guard normalized.hasPrefix(link), !used.contains(normalized), isRealWord(word, language: language) else { return nil }
            return word.lowercased()
        }
        #endif
        return nil
    }

    static func bank(_ language: GameLanguage) -> [String] { language == .es ? spanish : english }

    static let spanish: [String] = [
        "casa", "mesa", "silla", "perro", "gato", "pato", "zapato", "tomate", "mano", "luna", "sol", "mar",
        "camino", "nube", "lápiz", "libro", "carro", "rosa", "sapo", "pozo", "barco", "coco", "loro", "toro",
        "ropa", "pala", "lago", "gota", "taza", "mapa", "pera", "uva", "vaca", "cama", "masa", "salsa",
        "sartén", "teléfono", "nogal", "galleta", "tapa", "papa", "pasa", "sala", "laca", "cajón", "jirafa",
        "faro", "rojo", "joya", "yate", "tela", "lana", "nariz", "río", "ola", "lata", "tamal", "malla",
        "llave", "vela", "lapa", "pino", "nota", "tarde", "dedo", "dado", "domingo", "gorra", "ratón",
        "tonel", "nido", "dama", "maleta", "tambor", "bote", "techo", "chocolate", "tenedor", "dorado",
        "dolor", "loma", "maní", "nieve", "vena", "nave", "verde", "deseo", "sopa", "paloma", "maceta",
        "tasa", "sapito", "torta", "tabla", "blanco", "conejo", "jota", "tarro", "rodilla", "llama", "manta",
        "tarea", "ventana", "naranja", "jamón", "monte", "tema", "mago", "gol", "goma", "malo", "lomo",
        "moto", "tobillo", "llanta", "tazón", "zorro", "rueda", "dama", "mamá", "papá", "pastel", "lechuga",
        "gafas", "sastre", "trigo", "gotera", "radio", "diente", "tetera", "ramo", "molino", "noche",
        "chaqueta", "tanque", "queso", "sobre", "bruja", "jarra", "rana", "nata", "tacón", "concha",
        "chile", "lente", "teja", "jardín", "dinero", "ropero", "rosal", "salón", "lobo", "bolsa", "salto",
        "toalla", "llavero", "romero", "rubí", "bigote", "tecla", "clavo", "voto", "tortuga", "gato",
        "cuna", "nabo", "botella", "lluvia", "via", "ajo", "jugo", "golpe", "peine", "nene", "neblina",
        "nadador", "dormir", "mirada", "dado", "dátil", "tilo", "lodo", "domador", "dorso", "sopera",
        "ramas", "mástil", "tiza", "zapallo", "yogur", "gusano", "nopal", "palo", "lorito", "tomillo",
        "llamada", "cuchara", "racimo", "mora", "rata", "tapete", "tela", "lazo", "zona", "nalga", "gallo",
        "caja", "jabón", "bonito", "toro", "rodaja", "jaula", "lamina", "nadie", "cielo", "lobo", "boca",
        "cara", "rama", "maíz", "mina", "nudo", "duna", "nata", "tabaco", "corona", "naipe", "pera",
        "piso", "sopa", "pañal", "caldo", "dona", "nuez", "puerta", "tamaño", "ñame", "medalla", "llano",
        "nopal", "palma", "mago", "gorila", "lata", "taco", "copa", "pato", "torre", "regalo", "loba",
        "bala", "lana", "nariz",
    ]

    static let english: [String] = [
        "apple", "elephant", "tiger", "rabbit", "train", "nest", "table", "egg", "goat", "tree", "eagle",
        "lemon", "night", "turtle", "engine", "earth", "house", "eel", "lamp", "pencil", "lion", "nail",
        "orange", "ear", "rain", "ninja", "anchor", "rose", "echo", "owl", "lake", "envelope", "island",
        "door", "radio", "onion", "needle", "elbow", "window", "water", "river", "rocket", "tent", "tomato",
        "ocean", "net", "tooth", "hat", "tea", "arrow", "wolf", "fox", "xylophone", "yacht", "trumpet",
        "kite", "key", "yogurt", "umbrella", "art", "dog", "garden", "drum", "milk", "kangaroo", "orchid",
        "duck", "king", "guitar", "road", "desk", "kettle", "oven", "nut", "toast", "truck", "kiwi",
        "iguana", "actor", "robot", "taxi", "igloo", "ostrich", "hammer", "ring", "glove", "eye", "yarn",
        "notebook", "kitten", "nose", "egg", "goose", "elk", "kennel", "llama", "mouse", "earring", "giraffe",
        "flower", "rice", "east", "telephone", "mirror", "rope", "envelope", "pizza", "acorn", "nickel",
        "ladder", "rug", "gate", "ear", "rabbit", "tulip", "planet", "teacher", "rainbow", "wheel", "leaf",
        "frog", "garlic", "candle", "eraser", "ruler", "rattle", "elf", "fork", "kayak", "kiwi", "ivy",
        "yard", "dragon", "noodle", "emerald", "dolphin", "nugget", "tunnel", "lighthouse", "egg", "game",
        "moon", "night", "tractor", "radish", "helmet", "trophy", "yo-yo", "oyster", "rainbow", "wagon",
        "nectar", "raven", "nachos", "salad", "dinosaur", "rhino", "olive", "eggplant", "torch", "honey",
        "yellow", "whale", "elevator", "robin", "nebula", "avocado", "octopus", "squirrel", "lantern",
        "number", "ribbon", "notepad", "dentist", "toad", "diamond", "dice", "eclipse", "ending", "glass",
        "snake", "eskimo", "orbit", "tablet", "tiara", "apron", "napkin", "zebra", "zipper", "quilt", "queen",
        "violin", "vase", "jacket", "jelly", "juice", "bridge", "bubble", "banana", "cactus", "camera",
        "sock", "keyboard", "donut", "tire", "map", "pillow", "wallet", "tower", "scarf", "fence",
    ]
}
