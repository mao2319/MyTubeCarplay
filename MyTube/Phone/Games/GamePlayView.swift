import SwiftUI

/// Pantalla de una partida en el iPhone. Se juega con la voz; las opciones y el campo de texto
/// son alternativas para cuando no hay micrófono o hay ruido.
struct GamePlayView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer(minLength: 0)
                GameStageView(session: session, voice: session.voice)
                optionButtons
                Spacer(minLength: 0)
                if session.isFinished {
                    Button {
                        dismiss()
                    } label: {
                        Text("Listo").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                } else {
                    answerField
                }
            }
            .padding(20)
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle(session.kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Salir") {
                        session.stop()
                        dismiss()
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        session.repeatPrompt()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .accessibilityLabel(Text("Repetir"))
                    .disabled(session.isFinished)
                }
            }
        }
        .task { session.start() }
        .onDisappear { session.stop() }
    }

    @ViewBuilder
    private var optionButtons: some View {
        if !session.options.isEmpty {
            VStack(spacing: 10) {
                ForEach(Array(session.options.enumerated()), id: \.offset) { index, option in
                    Button {
                        session.voice.submit(index < GameText.optionLetters.count && option.hasPrefix("\(GameText.optionLetters[index]).")
                                             ? GameText.optionLetters[index] : option)
                    } label: {
                        Text(option)
                            .font(.body.weight(.medium))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 12)
                            .padding(.horizontal, 16)
                            .background(.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                    .foregroundStyle(.primary)
                }
            }
        }
    }

    private var answerField: some View {
        HStack(spacing: 10) {
            TextField("Escribe tu respuesta", text: $typed)
                .textFieldStyle(.plain)
                .padding(.vertical, 12)
                .padding(.horizontal, 16)
                .background(.background, in: Capsule())
                .focused($typing)
                .submitLabel(.send)
                .onSubmit(send)
            Button(action: send) {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 34))
            }
            .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityLabel(Text("Enviar"))
        }
    }

    private func send() {
        let text = typed.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        session.voice.submit(text)
        typed = ""
    }
}

/// Contenido central de la partida, compartido por el iPhone y CarPlay.
struct GameStageView: View {
    @ObservedObject var session: GameSession
    @ObservedObject var voice: VoiceEngine
    var isCar = false

    var body: some View {
        VStack(spacing: isCar ? 10 : 16) {
            ZStack {
                session.kind.gradient
                Image(systemName: session.kind.symbol)
                    .font(.system(size: isCar ? 22 : 30, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: isCar ? 48 : 68, height: isCar ? 48 : 68)
            .clipShape(RoundedRectangle(cornerRadius: isCar ? 12 : 17, style: .continuous))

            Text(session.headline)
                .font(.system(size: isCar ? 30 : 32, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.4)
                .lineLimit(3)
                .contentTransition(.numericText())
                .animation(.snappy, value: session.headline)

            if !session.detail.isEmpty {
                Text(session.detail)
                    .font(isCar ? .title3 : .headline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            if !session.score.isEmpty {
                Label(session.score, systemImage: "star.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
            }
            if isCar, !session.options.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(session.options, id: \.self) { Text($0).font(.headline) }
                }
            }
            VoiceStatusView(voice: voice, isFinished: session.isFinished, language: session.language)
        }
    }
}

/// Indicador al estilo Siri: borde tornasol mientras escucha, ondas mientras habla.
struct VoiceStatusView: View {
    @ObservedObject var voice: VoiceEngine
    let isFinished: Bool
    let language: GameLanguage

    var body: some View {
        Group {
            if isFinished {
                Label("Juego terminado", systemImage: "flag.checkered")
                    .foregroundStyle(.secondary)
            } else {
                switch voice.activity {
                case .listening:
                    HStack(spacing: 10) {
                        Image(systemName: "mic.fill")
                            .symbolEffect(.pulse, options: .repeating)
                        Text(voice.partialTranscript.isEmpty ? (voice.speechAvailable ? language.t("Te escucho…", "Listening…") : language.t("Toca o escribe tu respuesta", "Tap or type your answer")) : voice.partialTranscript)
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(IridescentBorder(cornerRadius: 30, lineWidth: 3).clipShape(Capsule()).allowsHitTesting(false))
                case .speaking:
                    Image(systemName: "speaker.wave.3.fill")
                        .symbolEffect(.variableColor.iterative, options: .repeating)
                        .font(.title2)
                        .foregroundStyle(.secondary)
                case .idle:
                    ProgressView()
                }
            }
        }
        .font(.body.weight(.medium))
        .frame(minHeight: 50)
        .animation(.easeInOut(duration: 0.2), value: voice.activity)
    }
}
