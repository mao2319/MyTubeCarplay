import SwiftUI
import Translation

/// Traductor de conversación ES↔EN para taxis: el conductor y el pasajero hablan y la app
/// traduce con los recursos de Apple (reconocimiento de voz + traducción de Apple).
@MainActor
final class TranslatorModel: ObservableObject {
    @Published var recognized = ""
    @Published private(set) var active: GameLanguage?
    @Published var showTranslation = false
    @Published var message = ""

    let voice = VoiceEngine()
    private var task: Task<Void, Never>?

    func listen(_ language: GameLanguage) {
        task?.cancel()
        active = language
        message = ""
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
                self.showTranslation = true
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        active = nil
        voice.stop()
    }
}

struct TranslatorView: View {
    @StateObject private var model = TranslatorModel()

    var body: some View {
        VStack(spacing: 20) {
            Text("Habla y toca el idioma; la app traduce.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .padding(.top, 10)

            // Texto reconocido.
            VStack(spacing: 6) {
                Image(systemName: "waveform").font(.title).foregroundStyle(model.active != nil ? Color.accentColor : .secondary)
                Text(model.recognized.isEmpty ? "…" : model.recognized)
                    .font(.title3).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, minHeight: 90)
            }
            .padding()
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))

            if !model.message.isEmpty {
                Text(model.message).font(.footnote).foregroundStyle(.secondary)
            }

            HStack(spacing: 14) {
                langButton(.es, flag: "🇨🇴", label: "Hablar español")
                langButton(.en, flag: "🇺🇸", label: "Speak English")
            }

            Button {
                if !model.recognized.isEmpty { model.showTranslation = true }
            } label: {
                Label("Traducir", systemImage: "character.book.closed.fill")
                    .font(.subheadline.weight(.semibold))
            }
            .disabled(model.recognized.isEmpty)

            Spacer()
            Text("Usa la traducción de Apple. La primera vez puede descargar el idioma.")
                .font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center).padding(.horizontal)
        }
        .padding()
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

/// Aplica la presentación de traducción de Apple cuando el sistema la soporta (iOS 17.4+).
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
