import SwiftUI

/// Cronómetro estilo Apple (iniciar, parar, vuelta, reiniciar) controlable con la voz:
/// «inicia», «para», «vuelta», «reinicia», «cuánto va».
@MainActor
final class StopwatchModel: ObservableObject {
    @Published private(set) var running = false
    /// Duración de cada vuelta, la más reciente primero.
    @Published private(set) var laps: [TimeInterval] = []
    @Published private(set) var listening = false
    @Published private(set) var message = ""

    let voice = VoiceEngine()
    private var startDate: Date?
    private var accumulated: TimeInterval = 0
    private var lastLapTotal: TimeInterval = 0
    private var voiceTask: Task<Void, Never>?
    private var lang: GameLanguage { .current }

    /// Tiempo total transcurrido ahora mismo.
    var total: TimeInterval {
        accumulated + (running ? (startDate.map { Date().timeIntervalSince($0) } ?? 0) : 0)
    }
    /// Tiempo de la vuelta en curso.
    var currentLap: TimeInterval { total - lastLapTotal }
    var canLap: Bool { running }
    var canReset: Bool { !running && total > 0 }

    // MARK: - Controles

    func startStop() {
        if running {
            accumulated = total
            startDate = nil
            running = false
        } else {
            startDate = Date()
            running = true
        }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    func lapOrReset() {
        if running { lap() } else { reset() }
    }

    func lap() {
        guard running else { return }
        let t = total
        laps.insert(t - lastLapTotal, at: 0)
        lastLapTotal = t
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func reset() {
        running = false
        startDate = nil
        accumulated = 0
        lastLapTotal = 0
        laps = []
    }

    // MARK: - Voz

    func toggleVoice() {
        listening ? stopVoice() : startVoice()
    }

    /// `initial`: la orden con la que se abrió por voz («inicia el cronómetro»).
    func startVoice(initial: String? = nil) {
        guard voiceTask == nil else { return }
        listening = true
        voiceTask = Task { [weak self] in
            guard let self else { return }
            await self.voice.prepare(language: self.lang)
            guard self.voice.speechAvailable else {
                self.message = self.lang.t("Sin permiso de micrófono.", "No microphone permission.")
                self.listening = false
                return
            }
            if let initial {
                await self.handle(initial)
            } else {
                await self.voice.speak(self.lang.t("Cronómetro listo. Di inicia, vuelta, para o reinicia. También: ¿cuánto llevo?",
                                                   "Stopwatch ready. Say start, lap, stop or reset. Also: how long?"))
            }
            while !Task.isCancelled {
                let heard = await self.voice.listen(timeout: 25)
                guard !Task.isCancelled else { return }
                if let heard, !heard.isEmpty { await self.handle(heard) }
            }
        }
    }

    func stopVoice() {
        voiceTask?.cancel()
        voiceTask = nil
        listening = false
        voice.stop()
    }

    private func handle(_ heard: String) async {
        let t = GameText.normalize(heard)
        func has(_ words: [String]) -> Bool { words.contains { t.contains($0) } }

        if has(["inicia", "arranca", "comienza", "empieza", "start", "go"]), !running {
            startStop(); await voice.speak(lang.t("En marcha.", "Running."))
        } else if has(["para", "pausa", "deten", "stop", "pause"]), running {
            startStop(); await voice.speak(lang.t("Tiempo: ", "Time: ") + spoken(total))
        } else if has(["vuelta", "lap", "parcial"]) {
            lap(); await voice.speak(lang.t("Vuelta ", "Lap ") + "\(laps.count): " + spoken(laps.first ?? 0))
        } else if has(["reinicia", "reiniciar", "reset", "borra", "cero"]) {
            reset(); await voice.speak(lang.t("Reiniciado.", "Reset."))
        } else if has(["cuanto va", "cuanto llevo", "tiempo", "how long", "time"]) {
            await voice.speak(spoken(total))
        } else {
            message = lang.t("Di: inicia, para, vuelta o reinicia.", "Say: start, stop, lap or reset.")
            await voice.speak(message)
        }
    }

    private func spoken(_ t: TimeInterval) -> String {
        let total = Int(t)
        let m = total / 60, s = total % 60
        if m > 0 { return lang.t("\(m) minutos \(s) segundos", "\(m) minutes \(s) seconds") }
        return lang.t("\(s) segundos", "\(s) seconds")
    }

    // MARK: - Formato mm:ss.cc

    static func format(_ t: TimeInterval) -> String {
        let cs = Int((t * 100).rounded(.down)) % 100
        let totalSec = Int(t)
        let s = totalSec % 60, m = (totalSec / 60) % 60, h = totalSec / 3600
        return h > 0 ? String(format: "%d:%02d:%02d.%02d", h, m, s, cs)
                     : String(format: "%02d:%02d.%02d", m, s, cs)
    }
}

struct StopwatchView: View {
    @StateObject private var model = StopwatchModel()

    var body: some View {
        VStack(spacing: 24) {
            // Reloj: se refresca cada cuadro mientras corre.
            TimelineView(.periodic(from: .now, by: 1.0 / 30.0)) { _ in
                Text(StopwatchModel.format(model.total))
                    .font(.system(size: 64, weight: .thin, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
            }
            .padding(.top, 16)

            HStack(spacing: 40) {
                // Izquierda: Vuelta (corriendo) o Reiniciar (detenido).
                Button {
                    model.lapOrReset()
                } label: {
                    Text(model.running ? "Vuelta" : "Reiniciar")
                        .frame(width: 84, height: 84)
                        .background(Color(.secondarySystemFill), in: Circle())
                }
                .disabled(model.running ? !model.canLap : !model.canReset)
                .foregroundStyle(.primary)

                // Derecha: Iniciar / Parar.
                Button {
                    model.startStop()
                } label: {
                    Text(model.running ? "Parar" : "Iniciar")
                        .frame(width: 84, height: 84)
                        .background((model.running ? Color.red : Color.green).opacity(0.22), in: Circle())
                        .foregroundStyle(model.running ? Color.red : Color.green)
                }
            }
            .font(.title3.weight(.semibold))
            .buttonStyle(PressableStyle())

            // Control por voz.
            Button { model.toggleVoice() } label: {
                Label(model.listening ? "Escuchando… toca para apagar" : "Controlar con la voz",
                      systemImage: model.listening ? "waveform.circle.fill" : "mic.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(model.listening ? Color.accentColor : .secondary)
            }
            if !model.message.isEmpty {
                Text(model.message).font(.footnote).foregroundStyle(.secondary)
            }

            // Vueltas.
            if !model.laps.isEmpty {
                List {
                    ForEach(Array(model.laps.enumerated()), id: \.offset) { pair in
                        HStack {
                            Text("Vuelta \(model.laps.count - pair.offset)").foregroundStyle(.secondary)
                            Spacer()
                            Text(StopwatchModel.format(pair.element)).monospacedDigit()
                        }
                        .font(.subheadline)
                    }
                }
                .listStyle(.plain)
            } else {
                Spacer()
            }
        }
        .padding()
        // Escucha al abrirse (también si se abrió por voz con una orden: «inicia el cronómetro»).
        .onAppear {
            HomeAssistant.shared.suspend()
            model.startVoice(initial: UtilityInbox.take(.stopwatch))
        }
        .onDisappear { model.stopVoice(); HomeAssistant.shared.resume() }
    }
}
