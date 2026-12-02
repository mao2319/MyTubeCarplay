import Foundation

/// Idioma de los juegos de voz (reconocimiento, voz y contenido).
/// Por defecto es el de la app (el del dispositivo); se puede cambiar en Configuración › Juegos.
enum GameLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case es, en

    var id: String { rawValue }

    /// Idioma con el que se muestra la app; si no hay contenido para él, inglés.
    static var device: GameLanguage {
        let code = Bundle.main.preferredLocalizations.first
            ?? Locale.preferredLanguages.first.flatMap { Locale(identifier: $0).language.languageCode?.identifier }
            ?? "en"
        return GameLanguage(rawValue: String(code.prefix(2))) ?? .en
    }

    @MainActor
    static var current: GameLanguage { AppSettings.shared.gameLanguage ?? device }

    /// Locale para voz y reconocimiento: usa la región del dispositivo si el idioma coincide (es-CO, en-GB…).
    var localeIdentifier: String {
        if Locale.current.language.languageCode?.identifier == rawValue,
           let region = Locale.current.region?.identifier {
            return "\(rawValue)-\(region)"
        }
        return fallbackLocaleIdentifier
    }

    var fallbackLocaleIdentifier: String { self == .es ? "es-ES" : "en-US" }

    var locale: Locale { Locale(identifier: localeIdentifier) }

    /// Nombre del idioma en su propio idioma.
    var displayName: String { self == .es ? "Español" : "English" }

    func t(_ es: String, _ en: String) -> String { self == .es ? es : en }
}
