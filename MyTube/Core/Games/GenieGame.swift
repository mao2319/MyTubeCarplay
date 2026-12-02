import Foundation

/// Genio adivino: el jugador piensa en un personaje y el genio lo adivina con preguntas de sí/no.
/// Elige la pregunta que mejor divide a los candidatos (≈ máxima información), acepta respuestas
/// graduadas ("probablemente", "no sé") y aprende los personajes que no conocía.
struct GenieGame: VoiceGame {
    static let maxQuestions = 20
    static let maxGuesses = 3

    func play(_ s: GameSession) async throws {
        let lang = s.language
        var candidates = GenieBank.all + GenieMemory.learned()
        var weights = Array(repeating: 1.0, count: candidates.count)
        var asked: [GenieTrait: Double] = [:]
        var guesses = 0

        s.visual = .crystal(confidence: 0)
        s.headline = s.t("Piensa en un personaje", "Think of a character")
        s.detail = s.t("Real o de ficción", "Real or fictional")
        try await s.sfx(.reveal)
        try await s.say(s.pick(
            ["Soy el genio adivino. Piensa en un personaje, real o de ficción, y yo lo adivinaré. Responde sí, no, probablemente o no sé. ¿Listo?",
             "Mmm… siento tu mente. Piensa en alguien famoso, real o inventado. Contesta sí, no, probablemente o no sé."],
            ["I am the mind genie. Think of a character, real or fictional, and I'll guess it. Answer yes, no, probably or I don't know. Ready?",
             "Hmm… I can feel your thoughts. Think of someone famous, real or made-up. Answer yes, no, probably or I don't know."]))
        try await Task.sleep(for: .seconds(1))

        var questionNumber = 0
        while questionNumber < Self.maxQuestions {
            // ¿Ya está seguro?
            let (best, confidence) = Self.leader(weights)
            s.visual = .crystal(confidence: confidence)
            let readyToGuess = (confidence >= 0.72 && questionNumber >= 5) || asked.count == GenieTrait.allCases.count
            if readyToGuess, let best {
                guesses += 1
                if try await guess(candidates[best], s) { return }
                weights[best] = 0
                if guesses >= Self.maxGuesses { break }
                continue
            }

            guard let trait = Self.bestQuestion(candidates: candidates, weights: weights, asked: asked) else { break }
            questionNumber += 1
            s.headline = trait.question(lang)
            s.detail = s.t("Pregunta \(questionNumber)", "Question \(questionNumber)")
            s.options = lang == .es ? ["Sí", "No", "Probablemente", "Probablemente no", "No sé"]
                                    : ["Yes", "No", "Probably", "Probably not", "I don't know"]
            guard let answer = try await s.ask(trait.question(lang), timeout: 9),
                  let graded = GameText.graded(from: answer, language: lang) else {
                try await s.say(s.t("No te entendí. Di sí, no o no sé.", "I didn't get that. Say yes, no or I don't know."))
                continue
            }
            s.options = []
            asked[trait] = graded.rawValue
            if graded != .unknown {
                for index in candidates.indices {
                    let distance = abs(graded.rawValue - candidates[index].value(trait))
                    weights[index] *= max(0.03, 1 - distance * 0.9)
                }
            }
            if questionNumber % 4 == 0 {
                try await s.say(s.pick(["Mmm… interesante.", "Ya casi lo veo…", "La bola de cristal se aclara…"],
                                       ["Hmm… interesting.", "I can almost see it…", "The crystal ball is clearing…"]))
            }
        }

        // No adivinó: aprender el personaje.
        s.visual = .crystal(confidence: 0)
        s.headline = s.t("¡Me ganaste!", "You beat me!")
        s.options = []
        try await s.sfx(.wrong)
        if let name = try await s.ask(s.t("¡Me ganaste! ¿En quién pensabas?", "You beat me! Who were you thinking of?"), timeout: 10) {
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            GenieMemory.learn(name: clean, answers: asked)
            s.detail = clean
            try await s.say(s.t("¡\(clean)! Lo recordaré para la próxima vez.", "\(clean)! I'll remember that next time."))
        } else {
            try await s.say(s.t("Será la próxima. ¡Gracias por jugar!", "Next time, then. Thanks for playing!"))
        }
    }

    /// Dice el personaje y pregunta si acertó.
    private func guess(_ character: GenieCharacter, _ s: GameSession) async throws -> Bool {
        s.options = []
        s.headline = character.name
        s.detail = s.t("¿Es tu personaje?", "Is this your character?")
        try await s.sfx(.drumroll)
        let answer = try await s.confirm(s.pick(["Creo que es… ¡\(character.name)! ¿Acerté?", "¡Lo tengo! Estás pensando en \(character.name). ¿Correcto?"],
                                                ["I think it's… \(character.name)! Am I right?", "Got it! You're thinking of \(character.name). Correct?"]))
        if answer == true {
            s.visual = .crystal(confidence: 1)
            try await s.sfx(.fanfare)
            try await s.say(s.pick(["¡El genio nunca falla! ¿Jugamos otra vez pronto?", "¡Lo sabía! Tu mente es un libro abierto."],
                                   ["The genie never fails! Play again soon?", "I knew it! Your mind is an open book."]))
            return true
        }
        try await s.say(s.pick(["Mmm, sigamos.", "¡Vaya! Déjame pensar más.", "Interesante… otra pregunta."],
                               ["Hmm, let's continue.", "Whoa! Let me think more.", "Interesting… another question."]))
        return false
    }

    static func leader(_ weights: [Double]) -> (Int?, Double) {
        let total = weights.reduce(0, +)
        guard total > 0, let best = weights.indices.max(by: { weights[$0] < weights[$1] }) else { return (nil, 0) }
        return (best, weights[best] / total)
    }

    /// Pregunta cuya respuesta esperada está más cerca de 50/50 entre los candidatos con peso.
    static func bestQuestion(candidates: [GenieCharacter], weights: [Double], asked: [GenieTrait: Double]) -> GenieTrait? {
        let total = weights.reduce(0, +)
        guard total > 0 else { return nil }
        return GenieTrait.allCases
            .filter { asked[$0] == nil }
            .min { a, b in
                let ma = candidates.indices.reduce(0.0) { $0 + weights[$1] * candidates[$1].value(a) } / total
                let mb = candidates.indices.reduce(0.0) { $0 + weights[$1] * candidates[$1].value(b) } / total
                return abs(ma - 0.5) < abs(mb - 0.5)
            }
    }
}

enum GenieTrait: String, CaseIterable, Codable {
    case real, female, alive, singer, actor, athlete, soccer, animated, superpowers, disney, latam, usa, europe
    case villain, animal, historical, scientist, politician, videogame, magic, child, mask

    func question(_ language: GameLanguage) -> String {
        switch self {
        case .real: language.t("¿Tu personaje es una persona real?", "Is your character a real person?")
        case .female: language.t("¿Es mujer?", "Is it a woman or girl?")
        case .alive: language.t("¿Sigue vivo hoy?", "Are they alive today?")
        case .singer: language.t("¿Es cantante o músico?", "Are they a singer or musician?")
        case .actor: language.t("¿Es actor o actriz?", "Are they an actor or actress?")
        case .athlete: language.t("¿Es deportista?", "Are they an athlete?")
        case .soccer: language.t("¿Es famoso por el fútbol?", "Are they famous for soccer?")
        case .animated: language.t("¿Es un personaje animado o de caricatura?", "Is it an animated or cartoon character?")
        case .superpowers: language.t("¿Tiene superpoderes?", "Do they have superpowers?")
        case .disney: language.t("¿Es de Disney o Pixar?", "Is it from Disney or Pixar?")
        case .latam: language.t("¿Es de América Latina?", "Are they from Latin America?")
        case .usa: language.t("¿Es de Estados Unidos?", "Are they from the United States?")
        case .europe: language.t("¿Es de Europa?", "Are they from Europe?")
        case .villain: language.t("¿Es un villano?", "Is it a villain?")
        case .animal: language.t("¿Es un animal?", "Is it an animal?")
        case .historical: language.t("¿Vivió hace más de cien años?", "Did they live more than a hundred years ago?")
        case .scientist: language.t("¿Es científico o inventor?", "Are they a scientist or inventor?")
        case .politician: language.t("¿Es o fue un gobernante o político?", "Are they a ruler or politician?")
        case .videogame: language.t("¿Sale en un videojuego?", "Are they from a video game?")
        case .magic: language.t("¿Usa magia?", "Do they use magic?")
        case .child: language.t("¿Es un niño o niña?", "Are they a child?")
        case .mask: language.t("¿Usa máscara o un traje especial?", "Do they wear a mask or a special suit?")
        }
    }
}

struct GenieCharacter: Codable {
    let name: String
    /// Rasgos con valor 0…1; los que faltan valen 0.
    let traits: [GenieTrait: Double]

    init(_ name: String, _ yes: [GenieTrait], maybe: [GenieTrait] = []) {
        self.name = name
        var traits: [GenieTrait: Double] = [:]
        for trait in yes { traits[trait] = 1 }
        for trait in maybe { traits[trait] = 0.6 }
        self.traits = traits
    }

    init(name: String, traits: [GenieTrait: Double]) {
        self.name = name
        self.traits = traits
    }

    func value(_ trait: GenieTrait) -> Double { traits[trait] ?? 0 }
}

/// Personajes aprendidos en este iPhone (se borran con "Eliminar mis datos").
enum GenieMemory {
    static let key = "genie.learned"

    static func learned() -> [GenieCharacter] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let stored = try? JSONDecoder().decode([GenieCharacter].self, from: data) else { return [] }
        return stored
    }

    static func learn(name: String, answers: [GenieTrait: Double]) {
        guard !name.isEmpty, !answers.isEmpty else { return }
        var all = learned().filter { GameText.normalize($0.name) != GameText.normalize(name) }
        all.append(GenieCharacter(name: name, traits: answers))
        if let data = try? JSONEncoder().encode(Array(all.suffix(200))) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

enum GenieBank {
    /// Banco del código + archivo `genie.json` (sin duplicados).
    static var all: [GenieCharacter] {
        var seen = Set<String>()
        return (characters + KnowledgeBase.genie).filter { seen.insert(GameText.normalize($0.name)).inserted }
    }

    static let characters: [GenieCharacter] = [
        .init("Lionel Messi", [.real, .alive, .athlete, .soccer, .latam]),
        .init("Cristiano Ronaldo", [.real, .alive, .athlete, .soccer, .europe]),
        .init("Pelé", [.real, .athlete, .soccer, .latam]),
        .init("Diego Maradona", [.real, .athlete, .soccer, .latam]),
        .init("Shakira", [.real, .female, .alive, .singer, .latam]),
        .init("Bad Bunny", [.real, .alive, .singer, .latam]),
        .init("Taylor Swift", [.real, .female, .alive, .singer, .usa]),
        .init("Michael Jackson", [.real, .singer, .usa]),
        .init("Freddie Mercury", [.real, .singer, .europe]),
        .init("Jennifer López", [.real, .female, .alive, .singer, .actor, .usa]),
        .init("Dwayne Johnson", [.real, .alive, .actor, .usa], maybe: [.athlete]),
        .init("Serena Williams", [.real, .female, .alive, .athlete, .usa]),
        .init("Usain Bolt", [.real, .alive, .athlete]),
        .init("Albert Einstein", [.real, .historical, .scientist, .europe]),
        .init("Marie Curie", [.real, .female, .historical, .scientist, .europe]),
        .init("Leonardo da Vinci", [.real, .historical, .scientist, .europe]),
        .init("Frida Kahlo", [.real, .female, .latam], maybe: [.historical]),
        .init("Gabriel García Márquez", [.real, .latam]),
        .init("Simón Bolívar", [.real, .historical, .politician, .latam]),
        .init("Napoleón Bonaparte", [.real, .historical, .politician, .europe]),
        .init("Cleopatra", [.real, .female, .historical, .politician]),
        .init("Barack Obama", [.real, .alive, .politician, .usa]),
        .init("Elon Musk", [.real, .alive, .usa], maybe: [.scientist]),
        .init("Mickey Mouse", [.animated, .disney, .animal, .usa]),
        .init("Bob Esponja", [.animated, .animal]),
        .init("Pikachu", [.animated, .animal, .videogame, .superpowers]),
        .init("Super Mario", [.videogame], maybe: [.animated]),
        .init("Sonic", [.videogame, .animal, .superpowers], maybe: [.animated]),
        .init("Spider-Man", [.superpowers, .mask, .usa]),
        .init("Batman", [.mask, .usa]),
        .init("Superman", [.superpowers, .usa], maybe: [.mask]),
        .init("Mujer Maravilla", [.female, .superpowers], maybe: [.mask]),
        .init("Iron Man", [.mask, .usa], maybe: [.superpowers, .scientist]),
        .init("Harry Potter", [.magic, .europe], maybe: [.child]),
        .init("Hermione Granger", [.female, .magic, .europe], maybe: [.child]),
        .init("Lord Voldemort", [.villain, .magic, .europe]),
        .init("Elsa", [.female, .animated, .disney, .magic], maybe: [.superpowers]),
        .init("Moana", [.female, .animated, .disney]),
        .init("Simba", [.animated, .animal, .disney]),
        .init("Woody", [.animated, .disney, .usa]),
        .init("Shrek", [.animated]),
        .init("Homero Simpson", [.animated, .usa]),
        .init("Bart Simpson", [.animated, .child, .usa]),
        .init("Goku", [.animated, .superpowers], maybe: [.videogame]),
        .init("Darth Vader", [.villain, .mask], maybe: [.superpowers]),
        .init("El Guasón", [.villain, .usa]),
        .init("El Chavo del 8", [.child, .latam]),
    ]
}
