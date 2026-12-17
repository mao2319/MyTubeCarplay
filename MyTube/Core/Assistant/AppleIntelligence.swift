import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple Intelligence en el iPhone (modelo de lenguaje del sistema, iOS 26+ en equipos compatibles).
/// Todo se procesa en el dispositivo; si no está disponible, el asistente usa sus respuestas propias.
enum AppleIntelligence {
    static var isAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    /// Respuesta breve, pensada para escucharse mientras se maneja.
    static func answer(_ question: String, context: String, language: GameLanguage) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard case .available = SystemLanguageModel.default.availability else { return nil }
            let instructions = language.t(
                """
                Eres «Let's Go», el asistente de voz de un conductor dentro de su carro. Responde en español, en máximo 3 frases cortas \
                y fáciles de escuchar, sin listas, sin emojis ni markdown. Prioriza la seguridad: nunca pidas mirar la pantalla \
                mientras maneja. Si no sabes algo con certeza, dilo. Contexto actual: \(context)
                """,
                """
                You are “Let's Go”, the voice assistant of a driver in their car. Answer in English in at most 3 short sentences \
                that are easy to listen to, with no lists, emojis or markdown. Put safety first: never ask the driver to look \
                at the screen while driving. If you're not sure about something, say so. Current context: \(context)
                """)
            let session = LanguageModelSession(instructions: instructions)
            do {
                let response = try await session.respond(to: question)
                let text = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? nil : text
            } catch {
                return nil
            }
        }
        #endif
        return nil
    }
}
