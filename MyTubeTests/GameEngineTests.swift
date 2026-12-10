import XCTest
@testable import MyTube

@MainActor
final class LaunchCommandTests: XCTestCase {
    private let youtube = LinkedApp(url: URL(string: "https://m.youtube.com")!, names: ["es": "YouTube"], symbolName: "play.rectangle.fill", tintHex: "#FF0000")

    func testOpensAppsRadioAndGames() {
        let apps = [youtube]
        XCTAssertEqual(LaunchCommand.parse("Lets Go, abre YouTube", apps: apps), .app(youtube.id))
        XCTAssertEqual(LaunchCommand.parse("abre radio en vivo", apps: apps), .radio)
        XCTAssertEqual(LaunchCommand.parse("abre el juego ahorcado", apps: apps), .game(.hangman))
        XCTAssertEqual(LaunchCommand.parse("quiero jugar adivina la radio", apps: apps), .game(.radio))
        XCTAssertEqual(LaunchCommand.parse("play rock paper scissors", apps: apps), .game(.rps))
        XCTAssertEqual(LaunchCommand.parse("pon karaoke", apps: apps), .karaoke)
        XCTAssertNil(LaunchCommand.parse("abre la nevera", apps: apps))
    }

    func testTargetIdentifiersRoundTrip() {
        for target in [LaunchTarget.radio, .karaoke, .game(.boom), .app(youtube.id), .prayers(id: nil), .prayers(id: "padre-nuestro"), .celebrations(id: nil), .celebrations(id: "cumpleanos")] {
            XCTAssertEqual(LaunchTarget(identifier: target.identifier), target)
        }
    }

    func testOpensPrayers() {
        // La sección completa.
        XCTAssertEqual(LaunchCommand.parse("Lets Go, abre oraciones", apps: []), .prayers(id: nil))
        XCTAssertEqual(LaunchCommand.parse("quiero rezar", apps: []), .prayers(id: nil))
        XCTAssertEqual(LaunchCommand.parse("let's pray", apps: []), .prayers(id: nil))
        // Una oración concreta: abre y la reza.
        XCTAssertEqual(LaunchCommand.parse("reza el padre nuestro", apps: []), .prayers(id: "padre-nuestro"))
        XCTAssertEqual(LaunchCommand.parse("pon el ave maria", apps: []), .prayers(id: "ave-maria"))
        XCTAssertEqual(LaunchCommand.parse("reza la oración del conductor", apps: []), .prayers(id: "conductor"))
        XCTAssertEqual(LaunchCommand.parse("pray the rosary", apps: []), .prayers(id: "rosario"))
        // No debe secuestrar comandos parecidos: "conductores" contiene "conductor".
        XCTAssertEqual(LaunchCommand.parse("abre radio de conductores", apps: []), .radioPhone)
        XCTAssertEqual(LaunchCommand.parse("pon radio en vivo", apps: []), .radio)
    }

    func testOpensCelebrations() {
        XCTAssertEqual(LaunchCommand.parse("abre celebraciones", apps: []), .celebrations(id: nil))
        XCTAssertEqual(LaunchCommand.parse("Lets Go, pon villancicos", apps: []), .celebrations(id: "villancicos"))
        XCTAssertEqual(LaunchCommand.parse("feliz cumpleaños", apps: []), .celebrations(id: "cumpleanos"))
        // Un título concreto abre y lo pone.
        XCTAssertEqual(LaunchCommand.parse("pon las mañanitas", apps: []), .celebrations(id: "cum-mx"))
        XCTAssertEqual(LaunchCommand.parse("pon noche de paz", apps: []), .celebrations(id: "vil-noche-de-paz"))
        // No debe chocar con la radio de conductores.
        XCTAssertEqual(LaunchCommand.parse("abre radio de conductores", apps: []), .radioPhone)
    }

    func testOpensRace() {
        XCTAssertEqual(LaunchCommand.parse("abre carreras", apps: []), .race)
        XCTAssertEqual(LaunchCommand.parse("modo carrera", apps: []), .race)
        XCTAssertEqual(LaunchTarget(identifier: LaunchTarget.race.identifier), .race)
    }

    func testRaceDistances() {
        XCTAssertEqual(RaceDistance.quarterMile.meters, 402.336, accuracy: 0.01)
        XCTAssertEqual(RaceDistance.eighthMile.meters, 201.168, accuracy: 0.01)
    }

    func testOpensOnThisDay() {
        XCTAssertEqual(LaunchCommand.parse("abre un día como hoy", apps: []), .onThisDay)
        XCTAssertEqual(LaunchCommand.parse("qué pasó un día como hoy", apps: []), .onThisDay)
        XCTAssertEqual(LaunchCommand.parse("efemérides", apps: []), .onThisDay)
        XCTAssertEqual(LaunchTarget(identifier: LaunchTarget.onThisDay.identifier), .onThisDay)
    }

    func testEphemeridesForDate() {
        var config = LetsGoConfig()
        // 10 de diciembre: Derechos Humanos (en la semilla).
        let dec10 = DateComponents(calendar: .current, year: 2025, month: 12, day: 10).date!
        XCTAssertTrue(EphemeridesLibrary.items(on: dec10, config: config).contains { $0.title.contains("Derechos Humanos") })
        // Con datos del portal se usan esos.
        config.ephemerides = [.init(month: 12, day: 10, year: 2000, title: "Prueba portal", kind: "evento", country: nil)]
        XCTAssertEqual(EphemeridesLibrary.items(on: dec10, config: config).map(\.title), ["Prueba portal"])
    }

    func testCelebrationLibraryIsConsistent() {
        let config = LetsGoConfig()
        let items = CelebrationLibrary.items(from: config)
        XCTAssertFalse(items.isEmpty)
        let ids = items.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "Ids de celebración repetidos")
        XCTAssertTrue(CelebrationLibrary.birthdays(from: config).allSatisfy { $0.country != nil }, "Cumpleaños sin país")
        XCTAssertTrue(CelebrationLibrary.countries(from: config).contains("Venezuela"))
        for item in items { XCTAssertFalse(item.searchQuery.isEmpty) }
    }

    func testPrayerLibraryIsConsistent() {
        let keys = PrayerLibrary.all.map(\.key)
        XCTAssertEqual(Set(keys).count, keys.count, "Claves de oración repetidas")
        let letters = PrayerLibrary.all.map(\.letter)
        XCTAssertEqual(Set(letters).count, letters.count, "Letras repetidas")
        for prayer in PrayerLibrary.all {
            XCTAssertFalse(prayer.linesES.isEmpty, "\(prayer.key) sin texto en español")
            XCTAssertEqual(prayer.linesES.count, prayer.linesEN.count, "\(prayer.key): líneas es/en no coinciden")
            XCTAssertEqual(PrayerLibrary.prayer(key: prayer.key), prayer)
        }
    }
}

@MainActor
final class GradedAnswerTests: XCTestCase {
    func testSpanishGraded() {
        XCTAssertEqual(GameText.graded(from: "Sí", language: .es), .yes)
        XCTAssertEqual(GameText.graded(from: "no sé", language: .es), .unknown)
        XCTAssertEqual(GameText.graded(from: "probablemente no", language: .es), .probablyNot)
        XCTAssertEqual(GameText.graded(from: "creo que sí", language: .es), .probably)
        XCTAssertEqual(GameText.graded(from: "no", language: .es), .no)
    }

    func testEnglishGraded() {
        XCTAssertEqual(GameText.graded(from: "Yeah", language: .en), .yes)
        XCTAssertEqual(GameText.graded(from: "I don't know", language: .en), .unknown)
        XCTAssertEqual(GameText.yesNo(from: "nope", language: .en), false)
    }
}

@MainActor
final class GenieTests: XCTestCase {
    func testNarrowsToCharacterWithPerfectAnswers() {
        let candidates = GenieBank.characters
        var weights = Array(repeating: 1.0, count: candidates.count)
        let target = candidates.first { $0.name == "Lionel Messi" }!
        var asked: [GenieTrait: Double] = [:]
        for _ in 0..<12 {
            guard let trait = GenieGame.bestQuestion(candidates: candidates, weights: weights, asked: asked) else { break }
            let answer = target.value(trait)
            asked[trait] = answer
            for i in candidates.indices { weights[i] *= max(0.03, 1 - abs(answer - candidates[i].value(trait)) * 0.9) }
        }
        let (best, confidence) = GenieGame.leader(weights)
        XCTAssertEqual(best.map { candidates[$0].name }, "Lionel Messi")
        XCTAssertGreaterThan(confidence, 0.5)
    }
}

@MainActor
final class KnowledgeBaseTests: XCTestCase {
    func testBundledFilesLoadAndValidate() {
        XCTAssertGreaterThanOrEqual(KnowledgeBase.trivia.count, 80)
        XCTAssertGreaterThanOrEqual(KnowledgeBase.millionaire.count, 30)
        XCTAssertGreaterThanOrEqual(KnowledgeBase.genie.count, 40)
        XCTAssertGreaterThanOrEqual(KnowledgeBase.animals.count, 20)
        XCTAssertGreaterThanOrEqual(KnowledgeBase.films.count, 20)
        XCTAssertGreaterThanOrEqual(KnowledgeBase.ispy.count, 15)
        XCTAssertFalse(KnowledgeBase.hangman(.es).isEmpty)
        XCTAssertFalse(KnowledgeBase.validates("trivia", data: Data("{\"version\":1,\"questions\":[]}".utf8)))
        XCTAssertFalse(KnowledgeBase.validates("desconocido", data: Data()))
    }

    func testGeneratorsProduceValidQuestions() {
        for language in GameLanguage.allCases {
            for _ in 0..<50 {
                guard let q = QuestionGenerator.random(language: language, optionCount: 4) else { continue }
                XCTAssertEqual(q.options.count, 4, q.text)
                XCTAssertEqual(Set(q.options).count, 4, q.text)
                XCTAssertTrue(q.options.indices.contains(q.answer))
            }
        }
    }

    func testMillionaireLadderHasFifteenShuffledQuestions() {
        let ladder = MillionaireBank.ladder(language: .es)
        XCTAssertEqual(ladder.count, 15)
        XCTAssertEqual(ladder.prefix(5).map(\.tier), Array(repeating: 1, count: 5))
        XCTAssertEqual(ladder.suffix(5).map(\.tier), Array(repeating: 3, count: 5))
        // La correcta no debe quedar siempre en la A.
        let answers = (0..<10).flatMap { _ in MillionaireBank.ladder().map(\.answer) }
        XCTAssertGreaterThan(Set(answers).count, 1)
    }

    func testTriviaParserFromAppleIntelligence() {
        let item = TriviaSource.parse("¿Cuál es el planeta rojo?|Venus|Marte|Júpiter|2")
        XCTAssertEqual(item?.options[item!.answer], "Marte")
        XCTAssertNil(TriviaSource.parse("respuesta sin formato"))
    }
}

@MainActor
final class GameLogicTests: XCTestCase {
    func testRockPaperScissorsRules() {
        typealias M = RockPaperScissorsGame.Move
        XCTAssertTrue(M.rock.beats(.scissors))
        XCTAssertTrue(M.paper.beats(.rock))
        XCTAssertTrue(M.scissors.beats(.paper))
        XCTAssertFalse(M.rock.beats(.paper))
        XCTAssertEqual(M.rock.counter, .paper)
        XCTAssertEqual(RockPaperScissorsGame.move(in: "saco tijeras"), .scissors)
    }

    func testBoomProblemsAreCorrect() {
        for mode in BoomGame.Mode.allCases {
            for level in 0..<4 {
                let p = BoomGame.problem(mode: mode, level: level)
                switch p.op {
                case "×": XCTAssertEqual(p.a * p.b, p.result)
                case "+": XCTAssertEqual(p.a + p.b, p.result)
                case "−": XCTAssertEqual(p.a - p.b, p.result); XCTAssertGreaterThanOrEqual(p.result, 0)
                default: XCTAssertEqual(p.a / p.b, p.result); XCTAssertEqual(p.a % p.b, 0)
                }
            }
        }
    }

    func testAnimalMatching() {
        let cow = AnimalBank.animals[0]
        XCTAssertTrue(cow.matches("es una vaca", .es))
        XCTAssertTrue(cow.matches("cow", .en))
        XCTAssertFalse(cow.matches("caballo", .es))
    }

    func testMillionaireLifelineParsing() {
        XCTAssertEqual(MillionaireGame.lifeline(in: "quiero el cincuenta cincuenta", .es), .fifty)
        XCTAssertEqual(MillionaireGame.lifeline(in: "llamar a un amigo", .es), .friend)
        XCTAssertEqual(MillionaireGame.lifeline(in: "ask the audience", .en), .audience)
        XCTAssertTrue(MillionaireGame.isWalkAway("me planto", .es))
        // Tras el 50:50 solo quedan B y D: decir "B" elige la primera visible.
        XCTAssertEqual(MillionaireGame.letterIndex("la b", visible: [1, 3], .es), 0)
        XCTAssertEqual(MillionaireGame.letterIndex("d", visible: [1, 3], .es), 1)
        XCTAssertNil(MillionaireGame.letterIndex("a", visible: [1, 3], .es))
    }

    func testAudienceVotesSumTo100() {
        let votes = MillionaireGame.audienceVotes(correct: 2, visible: [0, 1, 2, 3], level: 7)
        XCTAssertEqual(votes.values.reduce(0, +), 100)
    }

    func testFlagEmoji() {
        XCTAssertEqual(RadioGuessGame.flag("co"), "🇨🇴")
    }
}

@MainActor
final class BillionGameTests: XCTestCase {
    func testPrizeLadderReachesOneBillion() {
        XCTAssertEqual(MillionaireGame.prizes.count, 15)
        XCTAssertEqual(MillionaireGame.prizes.last, 1_000_000_000)
        XCTAssertEqual(MillionaireGame.prizes, MillionaireGame.prizes.sorted())
        XCTAssertEqual(MillionaireGame.names([.fifty, .audience]), ["50", "audience"])
    }

    func testRenamedTitlesAndAliases() {
        XCTAssertEqual(LaunchCommand.parse("abre rumbo al billón", apps: []), .game(.millionaire))
        XCTAssertEqual(LaunchCommand.parse("juego adivina la película", apps: []), .game(.film))
    }
}
