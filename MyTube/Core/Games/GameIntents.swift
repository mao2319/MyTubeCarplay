import AppIntents

/// Siri y Atajos: "Oye Siri, jugar ahorcado en My Tube".
/// Si CarPlay está conectado el juego se abre en la pantalla del auto; si no, en el iPhone.
extension GameKind: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { TypeDisplayRepresentation(name: "Juego") }

    static var caseDisplayRepresentations: [GameKind: DisplayRepresentation] {
        [
            .hangman: DisplayRepresentation(title: "Ahorcado"),
            .radio: DisplayRepresentation(title: "Adivina la radio"),
            .song: DisplayRepresentation(title: "Adivina la canción"),
            .trivia: DisplayRepresentation(title: "Trivia en familia"),
            .words: DisplayRepresentation(title: "Palabras encadenadas"),
            .karaoke: DisplayRepresentation(title: "Karaoke"),
        ]
    }
}

struct PlayGameIntent: AppIntent {
    static var title: LocalizedStringResource { "Jugar en My Tube" }
    static var description: IntentDescription { IntentDescription("Abre un juego de voz de My Tube.") }
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "Juego", requestValueDialog: IntentDialog("¿Qué juego quieres?"))
    var game: GameKind

    init() {}

    init(game: GameKind) {
        self.game = game
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if CarPlayCoordinator.shared.isConnected {
            CarPlayCoordinator.shared.startGame(game)
        } else {
            GameCenter.shared.pendingLaunch = game
        }
        return .result()
    }
}

struct MyTubeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PlayGameIntent(),
            phrases: [
                "Jugar \(\.$game) en \(.applicationName)",
                "Abrir \(\.$game) en \(.applicationName)",
                "Jugar en \(.applicationName)",
                "Play \(\.$game) in \(.applicationName)",
                "Play a game in \(.applicationName)",
            ],
            shortTitle: "Jugar",
            systemImageName: "gamecontroller.fill"
        )
        AppShortcut(
            intent: PlayGameIntent(game: .karaoke),
            phrases: [
                "Karaoke en \(.applicationName)",
                "Cantar en \(.applicationName)",
                "Quiero cantar en \(.applicationName)",
                "Karaoke in \(.applicationName)",
                "Sing in \(.applicationName)",
            ],
            shortTitle: "Karaoke",
            systemImageName: "music.mic"
        )
    }
}
