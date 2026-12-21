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
    /// Leer la traducción en voz alta (si está apagado, solo subtítulos).
    @Published var voiceEnabled = true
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
        if voiceEnabled { speak(text, lang) }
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

enum TranslatorMode: String, CaseIterable, Identifiable {
    case turns, conversation
    var id: String { rawValue }
    var title: LocalizedStringKey { self == .turns ? "Por turnos" : "Conversación" }
}

struct TranslatorView: View {
    @StateObject private var model = TranslatorModel()
    @StateObject private var live = LiveSubtitleEngine()
    /// Con iOS 18 abre en conversación (detecta el idioma solo) y empieza a escuchar de una vez.
    @State private var mode: TranslatorMode = {
        if #available(iOS 18, *) { return .conversation }
        return .turns
    }()

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 12) {
                Picker("Modo", selection: $mode) {
                    ForEach(TranslatorMode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)

                // Sonido on/off: con sonido lee la traducción; sin sonido, solo subtítulos.
                Button {
                    let on = !model.voiceEnabled
                    model.voiceEnabled = on
                    live.voiceEnabled = on
                } label: {
                    Image(systemName: model.voiceEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(width: 40, height: 32)
                        .background(model.voiceEnabled ? AnyShapeStyle(Color.accentColor.opacity(0.18)) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)),
                                    in: RoundedRectangle(cornerRadius: 9))
                        .foregroundStyle(model.voiceEnabled ? Color.accentColor : .secondary)
                }
                .accessibilityLabel(Text(model.voiceEnabled ? "Sonido activado, toca para solo subtítulos" : "Solo subtítulos, toca para activar sonido"))
            }
            .padding(.top, 8)

            switch mode {
            case .turns: turnsMode
            case .conversation: conversationMode
            }
        }
        .padding()
        .modifier(AutoTranslateModifier(model: model))
        .modifier(TranslateModifier(isPresented: $model.showTranslation, text: model.recognized))
        .modifier(ConversationTranslateModifier(engine: live))
        .onChange(of: mode) { _, newMode in
            if newMode == .turns {
                live.stop()
            } else {
                model.stop()
                Task { await live.start() }
            }
        }
        // Al abrir: escucha y detecta el idioma de inmediato (sin tocar «Iniciar»).
        .task {
            guard mode == .conversation else { return }
            try? await Task.sleep(for: .milliseconds(400))
            if !live.running { await live.start() }
        }
        .onAppear { HomeAssistant.shared.suspend(); live.voiceEnabled = model.voiceEnabled }
        .onDisappear { model.stop(); live.stop(); HomeAssistant.shared.resume() }
    }

    // MARK: - Modo por turnos (toca el idioma que vas a hablar)

    private var turnsMode: some View {
        VStack(spacing: 18) {
            Text("Toca el idioma, habla, y la app traduce y lee la traducción.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)

            // Ondas mientras escucha el idioma elegido.
            VoiceWaves(level: { model.voice.level }, active: model.active != nil)
                .frame(height: 56)
                .accessibilityHidden(true)

            subtitleCard(icon: "waveform", active: model.active != nil,
                         text: model.recognized.isEmpty ? "…" : model.recognized, highlighted: false)

            if !model.translated.isEmpty, let lang = model.translatedLang {
                subtitleCard(icon: "character.bubble.fill", active: false, text: model.translated, highlighted: true)
                    .overlay(alignment: .bottomTrailing) {
                        Button { model.speak(model.translated, lang) } label: {
                            Image(systemName: "speaker.wave.2.fill").padding(10)
                        }.accessibilityLabel(Text("Repetir"))
                    }
            }

            if !model.message.isEmpty { Text(model.message).font(.footnote).foregroundStyle(.secondary) }

            HStack(spacing: 14) {
                langButton(.es, flag: "🇨🇴", label: "Hablar español")
                langButton(.en, flag: "🇺🇸", label: "Speak English")
            }
            Spacer()
            Text("Usa la traducción de Apple. La primera vez puede descargar el idioma.")
                .font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center).padding(.horizontal)
        }
    }

    // MARK: - Modo conversación (detecta el idioma automáticamente, por turnos)

    private var conversationMode: some View {
        VStack(spacing: 18) {
            Text("Hablen por turnos: detecta el idioma, subtitula y lee la traducción en el idioma del otro.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)

            // Ondas: está escuchando y reacciona a la voz.
            // Mientras lee la traducción no escucha (evita traducirse a sí misma).
            VoiceWaves(level: { live.inputLevel }, active: live.running && !live.speaking)
                .frame(height: 64)
                .accessibilityLabel(Text(live.speaking ? "Leyendo la traducción" : live.running ? "Escuchando y detectando el idioma" : "Micrófono apagado"))

            // Subtítulo del que habla.
            subtitleCard(icon: live.running ? "waveform" : "mic.slash",
                         active: live.running,
                         text: live.speaking ? String(localized: "Leyendo la traducción…")
                             : live.source.isEmpty ? (live.running ? String(localized: "Escuchando…") : String(localized: "Toca «Iniciar»")) : live.source,
                         highlighted: false,
                         flag: live.sourceLang.map(flag))

            // Subtítulo traducido.
            if !live.translated.isEmpty {
                subtitleCard(icon: "character.bubble.fill", active: false, text: live.translated, highlighted: true,
                             flag: live.translatedLang.map(flag))
            }

            if !live.message.isEmpty { Text(live.message).font(.footnote).foregroundStyle(.secondary) }

            Button {
                if live.running { live.stop() } else { Task { await live.start() } }
            } label: {
                Label(live.running ? "Detener" : "Iniciar conversación",
                      systemImage: live.running ? "stop.fill" : "waveform.badge.mic")
                    .font(.headline).foregroundStyle(live.running ? Color.white : Color(.systemBackground))
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(live.running ? Color(hex: "#FF3B30") : Color.accentColor, in: RoundedRectangle(cornerRadius: 16))
            }
            .buttonStyle(PressableStyle())

            Spacer()
            Text("Detección y traducción con los recursos de Apple (iOS 18+). La primera vez puede descargar el idioma.")
                .font(.caption).foregroundStyle(.tertiary).multilineTextAlignment(.center).padding(.horizontal)
        }
    }

    private func flag(_ lang: GameLanguage) -> String { lang == .es ? "🇨🇴" : "🇺🇸" }

    private func subtitleCard(icon: String, active: Bool, text: String, highlighted: Bool, flag: String? = nil) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.title2).foregroundStyle(highlighted ? Color.accentColor : (active ? Color.accentColor : .secondary))
                if let flag { Text(flag).font(.title2) }
            }
            Text(text)
                .font(highlighted ? .title3.weight(.semibold) : .title3)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 64)
        }
        .padding()
        .background(highlighted ? AnyShapeStyle(Color.accentColor.opacity(0.12)) : AnyShapeStyle(Color(.secondarySystemGroupedBackground)),
                    in: RoundedRectangle(cornerRadius: 18))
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

/// Traducción bidireccional del modo conversación (iOS 18+): dos sesiones (es→en y en→es)
/// que traducen cada turno completo y lo entregan al motor para mostrarlo y leerlo.
private struct ConversationTranslateModifier: ViewModifier {
    @ObservedObject var engine: LiveSubtitleEngine

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            ConversationInner(engine: engine) { content }
        } else {
            content
        }
    }
}

@available(iOS 18.0, *)
private struct ConversationInner<Content: View>: View {
    @ObservedObject var engine: LiveSubtitleEngine
    @ViewBuilder var content: () -> Content
    @State private var esConfig: TranslationSession.Configuration?
    @State private var enConfig: TranslationSession.Configuration?

    var body: some View {
        content()
            .onChange(of: engine.running) { _, run in
                if run {
                    esConfig = TranslationSession.Configuration(source: Locale.Language(identifier: "es"),
                                                                target: Locale.Language(identifier: "en"))
                    enConfig = TranslationSession.Configuration(source: Locale.Language(identifier: "en"),
                                                                target: Locale.Language(identifier: "es"))
                } else {
                    esConfig = nil; enConfig = nil
                }
            }
            .translationTask(esConfig) { session in
                guard let stream = await MainActor.run(body: { engine.esSegments }) else { return }
                for await text in stream {
                    if let response = try? await session.translate(text) {
                        await MainActor.run { engine.didTranslateSegment(response.targetText, to: .en) }
                    }
                }
            }
            .translationTask(enConfig) { session in
                guard let stream = await MainActor.run(body: { engine.enSegments }) else { return }
                for await text in stream {
                    if let response = try? await session.translate(text) {
                        await MainActor.run { engine.didTranslateSegment(response.targetText, to: .es) }
                    }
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

/// Ondas de «escuchando»: barras que respiran en reposo y crecen con el volumen de la voz.
struct VoiceWaves: View {
    let level: () -> Float
    let active: Bool
    private static let bars = 25
    private static let gradient = LinearGradient(colors: [Color(hex: "#0A84FF"), Color(hex: "#5E5CE6"), Color(hex: "#FF2D55")],
                                                 startPoint: .leading, endPoint: .trailing)

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active)) { context in
            let time: Double = context.date.timeIntervalSinceReferenceDate
            let voice: Double = Double(min(Float(1), level() * 14))
            HStack(spacing: 4) {
                ForEach(0..<Self.bars, id: \.self) { index in
                    Capsule()
                        .fill(Self.gradient)
                        .frame(width: 4, height: barHeight(index, time: time, voice: voice))
                        .opacity(barOpacity(index))
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// Más altas al centro (campana), con una ola que avanza y crecen con la voz.
    private func bell(_ index: Int) -> Double {
        let center: Double = Double(Self.bars - 1) / 2
        let distance: Double = (Double(index) - center) / (center * 0.55)
        return exp(-(distance * distance))
    }

    private func barHeight(_ index: Int, time: Double, voice: Double) -> CGFloat {
        guard active else { return 4 }
        let wave: Double = 0.5 + 0.5 * sin(time * 5.5 + Double(index) * 0.55)
        let loudness: Double = 0.18 + 0.82 * voice
        let motion: Double = 0.35 + 0.65 * wave
        return CGFloat(6 + 52 * bell(index) * loudness * motion)
    }

    private func barOpacity(_ index: Int) -> Double {
        active ? 0.55 + 0.45 * bell(index) : 0.25
    }
}
