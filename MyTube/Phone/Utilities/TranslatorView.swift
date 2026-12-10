import AVFoundation
import SwiftUI
import Translation

/// Traductor de conversación ES↔EN para taxis: el conductor y el pasajero hablan y la app
/// traduce con los recursos de Apple (reconocimiento de voz + traducción de Apple) y,
/// al terminar, reproduce la traducción en voz alta en el idioma destino.
@MainActor
final class TranslatorModel: ObservableObject {
    /// Texto por traducir (lo pone el reconocimiento) junto con su idioma de origen.
    struct Pending: Equatable { let text: String; let from: GameLanguage }

    @Published var recognized = ""
    @Published private(set) var active: GameLanguage?
    @Published var showTranslation = false
    @Published var message = ""
    /// Traducción lista para mostrar.
    @Published var translated = ""
    @Published private(set) var translatedLang: GameLanguage?
    /// Dispara la traducción programática (iOS 18+).
    @Published var pending: Pending?

    let voice = VoiceEngine()
    private var task: Task<Void, Never>?
    private let synth = AVSpeechSynthesizer()

    func listen(_ language: GameLanguage) {
        task?.cancel()
        active = language
        message = ""
        translated = ""
        translatedLang = nil
        task = Task { [weak self] in
            guard let self else { return }
            await self.voice.prepare(language: language)
            guard self.voice.speechAvailable else {
                self.message = language.t("Activa el micrófono para hablar.", "Enable the microphone to speak.")
                self.active = nil
                return
            }
            let heard = await self.voice.listen(timeout: 15)
            guard !Task.isCancelled else { return }
            self.active = nil
            if let heard, !heard.isEmpty {
                self.recognized = heard
                if #available(iOS 18.0, *) {
                    self.pending = Pending(text: heard, from: language)   // traduce y habla solo
                } else {
                    self.showTranslation = true                           // respaldo: hoja de Apple
                }
            }
        }
    }

    /// Resultado de la traducción (iOS 18+): se muestra y se reproduce en voz alta.
    func didTranslate(_ text: String, to lang: GameLanguage) {
        pending = nil
        translated = text
        translatedLang = lang
        speak(text, lang)
    }

    /// La traducción falló: limpia el pendiente y avisa.
    func failTranslation(_ lang: GameLanguage) {
        pending = nil
        message = lang.t("No se pudo traducir. Intenta de nuevo.", "Couldn't translate. Try again.")
    }

    /// Reproduce un texto en el idioma indicado con la voz de Apple.
    func speak(_ text: String, _ lang: GameLanguage) {
        guard !text.isEmpty else { return }
        synth.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = VoiceCatalog.voice(for: lang) ?? AVSpeechSynthesisVoice(language: lang.fallbackLocaleIdentifier)
        synth.speak(utterance)
    }

    func stop() {
        task?.cancel()
        task = nil
        active = nil
        pending = nil
        synth.stopSpeaking(at: .immediate)
        voice.stop()
    }
}

struct TranslatorView: View {
    @StateObject private var model = TranslatorModel()

    var body: some View {
        VStack(spacing: 20) {
            Text("Habla y toca el idioma; la app traduce y lee la traducción.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .padding(.top, 10)

            // Texto reconocido.
            VStack(spacing: 6) {
                Image(systemName: "waveform").font(.title).foregroundStyle(model.active != nil ? Color.accentColor : .secondary)
                Text(model.recognized.isEmpty ? "…" : model.recognized)
                    .font(.title3).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 70)
            }
            .padding()
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))

            // Traducción (iOS 18+): se muestra y se reproduce al terminar.
            if !model.translated.isEmpty, let lang = model.translatedLang {
                VStack(spacing: 6) {
                    Image(systemName: "character.bubble.fill").font(.title2).foregroundStyle(Color.accentColor)
                    Text(model.translated)
                        .font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 70)
                    Button { model.speak(model.translated, lang) } label: {
                        Label("Repetir", systemImage: "speaker.wave.2.fill").font(.subheadline.weight(.semibold))
                    }
                }
                .padding()
                .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 18))
            }

            if !model.message.isEmpty {
                Text(model.message).font(.footnote).foregroundStyle(.secondary)
            }

            HStack(spacing: 14) {
                langButton(.es, flag: "🇨🇴", label: "Hablar español")
                langButton(.en, flag: "🇺🇸", label: "Speak English")
            }

            Spacer()
            Text("Usa la traducción de Apple. La primera vez puede descargar el idioma.")
                .font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center).padding(.horizontal)
        }
        .padding()
        .modifier(AutoTranslateModifier(model: model))
        .modifier(TranslateModifier(isPresented: $model.showTranslation, text: model.recognized))
        .onAppear { HomeAssistant.shared.suspend() }
        .onDisappear { model.stop(); HomeAssistant.shared.resume() }
    }

    private func langButton(_ lang: GameLanguage, flag: String, label: LocalizedStringKey) -> some View {
        Button { model.listen(lang) } label: {
            VStack(spacing: 6) {
                Text(flag).font(.system(size: 36))
                Text(label).font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 16)
            .background((model.active == lang ? Color.accentColor.opacity(0.25) : Color(.secondarySystemGroupedBackground)),
                        in: RoundedRectangle(cornerRadius: 18))
            .foregroundStyle(.primary)
        }
        .buttonStyle(PressableStyle())
    }
}

/// Traducción programática con la sesión de Apple (iOS 18+): traduce el texto reconocido
/// y entrega el resultado al modelo, que lo muestra y lo lee en voz alta. No-op en iOS < 18.
private struct AutoTranslateModifier: ViewModifier {
    @ObservedObject var model: TranslatorModel

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            AutoTranslateInner(model: model) { content }
        } else {
            content
        }
    }
}

@available(iOS 18.0, *)
private struct AutoTranslateInner<Content: View>: View {
    @ObservedObject var model: TranslatorModel
    @ViewBuilder var content: () -> Content
    @State private var config: TranslationSession.Configuration?

    var body: some View {
        content()
            .onChange(of: model.pending) { _, pending in
                guard let pending else { return }
                let source = Locale.Language(identifier: pending.from == .es ? "es" : "en")
                let target = Locale.Language(identifier: pending.from == .es ? "en" : "es")
                if config == nil {
                    config = TranslationSession.Configuration(source: source, target: target)
                } else {
                    config?.invalidate()
                    config = TranslationSession.Configuration(source: source, target: target)
                }
            }
            .translationTask(config) { session in
                // La sesión puede correr fuera del main actor: todo acceso al modelo pasa por MainActor.run.
                let pending = await MainActor.run { model.pending }
                guard let pending else { return }
                let target: GameLanguage = pending.from == .es ? .en : .es
                if let response = try? await session.translate(pending.text) {
                    await MainActor.run { model.didTranslate(response.targetText, to: target) }
                } else {
                    await MainActor.run { model.failTranslation(target) }
                }
            }
    }
}

/// Aplica la presentación de traducción de Apple cuando el sistema la soporta (iOS 17.4–17.x).
private struct TranslateModifier: ViewModifier {
    @Binding var isPresented: Bool
    let text: String

    func body(content: Content) -> some View {
        if #available(iOS 17.4, *) {
            content.translationPresentation(isPresented: $isPresented, text: text)
        } else {
            content
        }
    }
}
