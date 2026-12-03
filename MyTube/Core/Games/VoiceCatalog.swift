import AVFoundation

/// Voz del asistente: mujer u hombre según el idioma.
enum VoiceGender: String, CaseIterable, Identifiable, Codable {
    case female, male
    var id: String { rawValue }
}

/// Elige la voz más natural disponible. Las voces "Mejorada" y "Premium" (las más parecidas a Siri)
/// se descargan gratis en Ajustes › Accesibilidad › Contenido leído › Voces. Las voces de Siri
/// no están disponibles para otras apps.
enum VoiceCatalog {
    static let defaultSpanishVoice = "Paulina"

    static func voices(for language: GameLanguage) -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(language.rawValue) && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .sorted { a, b in
                if a.quality != b.quality { return a.quality.rawValue > b.quality.rawValue }
                return a.name < b.name
            }
    }

    @MainActor
    static func voice(for language: GameLanguage) -> AVSpeechSynthesisVoice? {
        let settings = AppSettings.shared
        if let id = settings.voiceIdentifiers[language.rawValue], let chosen = AVSpeechSynthesisVoice(identifier: id) {
            return chosen
        }
        return best(for: language, gender: settings.voiceGender)
            ?? AVSpeechSynthesisVoice(language: language.localeIdentifier)
            ?? AVSpeechSynthesisVoice(language: language.fallbackLocaleIdentifier)
    }

    /// Mejor voz del género pedido: primero calidad, luego la región del dispositivo.
    static func best(for language: GameLanguage, gender: VoiceGender) -> AVSpeechSynthesisVoice? {
        let wanted: AVSpeechSynthesisVoiceGender = gender == .female ? .female : .male
        let region = language.localeIdentifier
        return voices(for: language).max { a, b in score(a, wanted, region) < score(b, wanted, region) }
    }

    private static func score(_ voice: AVSpeechSynthesisVoice, _ gender: AVSpeechSynthesisVoiceGender, _ region: String) -> Int {
        var score = voice.quality.rawValue * 10
        if voice.gender == gender { score += 100 }
        if voice.language == region { score += 5 }
        // Voz por defecto en español: Paulina (mujer).
        if gender == .female, voice.name.hasPrefix(defaultSpanishVoice) { score += 1_000 }
        return score
    }

    static func qualityLabel(_ voice: AVSpeechSynthesisVoice) -> String {
        switch voice.quality {
        case .premium: String(localized: "Premium")
        case .enhanced: String(localized: "Mejorada")
        default: String(localized: "Estándar")
        }
    }

    static func genderLabel(_ voice: AVSpeechSynthesisVoice) -> String {
        switch voice.gender {
        case .female: String(localized: "Mujer")
        case .male: String(localized: "Hombre")
        default: ""
        }
    }

    static func regionLabel(_ voice: AVSpeechSynthesisVoice) -> String {
        let code = voice.language.split(separator: "-").last.map(String.init) ?? ""
        return Locale.current.localizedString(forRegionCode: code) ?? voice.language
    }
}
