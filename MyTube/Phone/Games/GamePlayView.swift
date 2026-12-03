import SwiftUI

/// Pantalla de una partida en el iPhone: escena inmersiva por juego, esfera tipo Siri y brillo en los
/// bordes de la pantalla mientras el asistente escucha. Las opciones y el teclado son alternativas
/// para cuando no hay micrófono o hay ruido.
struct GamePlayView: View {
    @ObservedObject var session: GameSession
    @Environment(\.dismiss) private var dismiss
    @State private var typed = ""
    @State private var showKeyboard = false
    @FocusState private var typing: Bool

    var body: some View {
        ZStack {
            GameBackdrop(kind: session.kind)

            VStack(spacing: 18) {
                header
                Spacer(minLength: 0)
                GameStageView(session: session, voice: session.voice)
                Spacer(minLength: 0)
                if isPlayingBook {
                    BookControls(options: session.options) { session.voice.submit($0) }
                } else if session.kind == .audiobooks {
                    bookChoices
                } else {
                    optionButtons
                }
                if case .bomb(let bomb) = session.visual, !bomb.exploded, !bomb.problem.isEmpty, session.options.isEmpty, !session.isFinished {
                    NumberPad { session.voice.submit($0) }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                bottomBar
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)

            SiriEdgeGlow(voice: session.voice)
        }
        .preferredColorScheme(.dark)
        .task { session.start() }
        .onDisappear { session.stop() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            GameIconView(kind: session.kind, size: 36)
            Text(session.kind.title)
                .font(.headline)
                .lineLimit(1)
            Spacer()
            if !session.isFinished {
                CircleButton(systemImage: "arrow.counterclockwise", label: "Repetir") { session.repeatPrompt() }
            }
            CircleButton(systemImage: "xmark", label: "Salir") {
                session.stop()
                dismiss()
            }
        }
        .padding(.top, 8)
    }

    /// Audiolibro sonando: pausar, siguiente, anterior, otro libro y salir.
    private var isPlayingBook: Bool { session.kind == .audiobooks && session.options.count == 5 }

    /// Títulos para elegir, en dos columnas para que quepan en cualquier iPhone.
    private var bookChoices: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(Array(session.options.enumerated()), id: \.offset) { index, option in
                Button {
                    session.voice.submit(index < GameText.optionLetters.count ? GameText.optionLetters[index] : option)
                } label: {
                    Text(option)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .minimumScaleFactor(0.75)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        .padding(.horizontal, 12)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(PressableStyle())
                .foregroundStyle(.white)
            }
        }
    }

    @ViewBuilder
    private var optionButtons: some View {
        if !session.options.isEmpty {
            VStack(spacing: 10) {
                ForEach(Array(session.options.enumerated()), id: \.offset) { index, option in
                    Button {
                        let letter = index < GameText.optionLetters.count ? GameText.optionLetters[index] : nil
                        session.voice.submit(letter.map { option.hasPrefix("\($0).") } == true ? letter! : option)
                    } label: {
                        Text(option)
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 13)
                            .padding(.horizontal, 16)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.12)))
                    }
                    .buttonStyle(PressableStyle())
                    .foregroundStyle(.white)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.35), value: session.options)
        }
    }

    @ViewBuilder
    private var bottomBar: some View {
        if session.isFinished {
            Button { dismiss() } label: {
                Text("Listo").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(.white.opacity(0.2))
        } else if isPlayingBook {
            EmptyView()
        } else if case .bomb = session.visual {
            EmptyView()
        } else if showKeyboard {
            HStack(spacing: 10) {
                TextField("Escribe tu respuesta", text: $typed)
                    .textFieldStyle(.plain)
                    .padding(.vertical, 12)
                    .padding(.horizontal, 16)
                    .background(.ultraThinMaterial, in: Capsule())
                    .focused($typing)
                    .submitLabel(.send)
                    .onSubmit(send)
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 34))
                }
                .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityLabel(Text("Enviar"))
            }
            .onAppear { typing = true }
        } else {
            HStack {
                Spacer()
                Button {
                    withAnimation(.snappy) { showKeyboard = true }
                } label: {
                    Label("Escribir", systemImage: "keyboard")
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                .foregroundStyle(.white.opacity(0.85))
                Spacer()
            }
        }
    }

    private func send() {
        let text = typed.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        session.voice.submit(text)
        typed = ""
    }
}

/// Controles compactos del audiolibro (orden: pausar o continuar, siguiente, anterior, otro libro, salir).
private struct BookControls: View {
    let options: [String]
    let onTap: (String) -> Void

    private var isPaused: Bool { options[0] == GameLanguage.current.t("Continuar", "Resume") }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 26) {
                control("backward.end.fill", options[2], size: 22, frame: 56)
                control(isPaused ? "play.fill" : "pause.fill", options[0], size: 32, frame: 76)
                control("forward.end.fill", options[1], size: 22, frame: 56)
            }
            HStack(spacing: 12) {
                pill(options[3], symbol: "books.vertical.fill")
                pill(options[4], symbol: "xmark")
            }
        }
    }

    private func control(_ symbol: String, _ option: String, size: CGFloat, frame: CGFloat) -> some View {
        Button { onTap(option) } label: {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: frame, height: frame)
                .liquidGlass(in: Circle())
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(.white)
        .accessibilityLabel(Text(option))
    }

    private func pill(_ option: String, symbol: String) -> some View {
        Button { onTap(option) } label: {
            Label(option, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 46)
                .liquidGlass(in: Capsule())
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(.white)
    }
}

struct CircleButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .bold))
                .frame(width: 36, height: 36)
                .background(.ultraThinMaterial, in: Circle())
        }
        .foregroundStyle(.white)
        .accessibilityLabel(Text(label))
    }
}

// MARK: - Fondo

/// Fondo oscuro con manchas de color del juego que se mueven despacio.
struct GameBackdrop: View {
    let kind: GameKind
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                ZStack {
                    Color(hex: "#07070C")
                    ForEach(Array(kind.colorHexes.enumerated()), id: \.offset) { index, hex in
                        Circle()
                            .fill(Color(hex: hex).opacity(0.55))
                            .frame(width: geo.size.width * 0.9)
                            .blur(radius: 90)
                            .offset(x: cos(t / 7 + Double(index) * 2.4) * geo.size.width * 0.3,
                                    y: sin(t / 9 + Double(index) * 1.7) * geo.size.height * 0.25)
                    }
                }
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Escena del juego (iPhone y CarPlay)

struct GameStageView: View {
    @ObservedObject var session: GameSession
    @ObservedObject var voice: VoiceEngine
    var isCar = false

    var body: some View {
        if isCar {
            HStack(spacing: 24) {
                GameVisualView(visual: session.visual, kind: session.kind, compact: true) { session.voice.submit($0) }
                    .frame(maxWidth: isWideScene ? 420 : 220, maxHeight: 260)
                VStack(alignment: .leading, spacing: 8) {
                    texts(alignment: .leading)
                    // En el auto, los controles del audiolibro no se tocan: no se listan.
                    if !session.options.isEmpty, !(isBook && session.options.count == 5) {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(session.options, id: \.self) { Text($0).font(.headline).lineLimit(1).minimumScaleFactor(0.6) }
                        }
                    }
                    SiriOrb(voice: voice, isFinished: session.isFinished, size: 44)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(spacing: isBook ? 10 : 16) {
                GameVisualView(visual: session.visual, kind: session.kind, compact: isBook) { session.voice.submit($0) }
                    .frame(maxHeight: isBook ? 140 : (isWideScene ? 460 : 300))
                texts(alignment: .center)
                SiriOrb(voice: voice, isFinished: session.isFinished, size: isBomb || isBook ? 40 : 70)
                    .padding(.top, isBomb || isBook ? 0 : 6)
                TranscriptLine(voice: voice, language: session.language)
            }
        }
    }

    private var isBook: Bool { session.kind == .audiobooks }

    private var isBomb: Bool {
        if case .bomb = session.visual { return true }
        return false
    }

    /// Escenas que ocupan más espacio (concurso, cinta de animales, ojos de Veo veo).
    private var isWideScene: Bool {
        switch session.visual {
        case .quizShow, .animalCase, .spyEyes: true
        default: false
        }
    }

    @ViewBuilder
    private func texts(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 6) {
            Text(session.headline)
                .font(.system(size: isCar ? 28 : (isBook ? 24 : 30), weight: .bold, design: .rounded))
                .multilineTextAlignment(alignment == .center ? .center : .leading)
                .minimumScaleFactor(0.4)
                .lineLimit(3)
                .contentTransition(.numericText())
                .animation(.snappy, value: session.headline)
            if !session.detail.isEmpty {
                Text(session.detail)
                    .font(isCar ? .title3 : .headline)
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(alignment == .center ? .center : .leading)
            }
            if !session.score.isEmpty {
                Label(session.score, systemImage: "star.fill")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.white.opacity(0.12), in: Capsule())
                    .foregroundStyle(Color(hex: "#FFD60A"))
            }
        }
        .foregroundStyle(.white)
    }
}

/// Lo que el asistente está entendiendo, o una indicación.
struct TranscriptLine: View {
    @ObservedObject var voice: VoiceEngine
    let language: GameLanguage

    var body: some View {
        Group {
            if voice.activity == .listening {
                Text(voice.partialTranscript.isEmpty
                     ? (voice.speechAvailable ? language.t("Te escucho…", "Listening…") : language.t("Toca o escribe tu respuesta", "Tap or type your answer"))
                     : "“\(voice.partialTranscript)”")
            } else {
                Text(" ")
            }
        }
        .font(.callout.weight(.medium))
        .foregroundStyle(.white.opacity(0.75))
        .lineLimit(2)
        .multilineTextAlignment(.center)
        .animation(.easeOut(duration: 0.15), value: voice.partialTranscript)
    }
}

// MARK: - Efecto Siri

/// Esfera tipo Siri: colores que giran y laten con la voz al escuchar; ondas al hablar.
struct SiriOrb: View {
    @ObservedObject var voice: VoiceEngine
    let isFinished: Bool
    var size: CGFloat = 70
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion || isFinished)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let listening = voice.activity == .listening
            let speaking = voice.activity == .speaking
            let pulse = listening ? CGFloat(voice.level) : (speaking ? CGFloat(0.25 + 0.2 * sin(t * 6)) : 0.05)
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(AngularGradient(colors: IridescentBorder.palette + [IridescentBorder.palette[0]],
                                              center: .center, angle: .degrees(t * (40 + Double(i) * 25) + Double(i) * 120)))
                        .frame(width: size * (0.75 + 0.1 * CGFloat(i)), height: size * (0.75 + 0.1 * CGFloat(i)))
                        .blur(radius: size * 0.12)
                        .opacity(isFinished ? 0.25 : 0.85)
                        .offset(x: cos(t * 1.3 + Double(i) * 2) * size * 0.06, y: sin(t * 1.1 + Double(i)) * size * 0.06)
                }
                Circle()
                    .fill(.white.opacity(listening ? 0.35 : 0.18))
                    .frame(width: size * 0.42, height: size * 0.42)
                    .blur(radius: size * 0.08)
            }
            .frame(width: size * 1.4, height: size * 1.4)
            .scaleEffect(1 + pulse * 0.45)
            .animation(.spring(duration: 0.15), value: pulse)
        }
        .frame(width: size * 1.6, height: size * 1.6)
        .accessibilityHidden(true)
    }
}

/// Brillo tornasol en los bordes de toda la pantalla mientras el asistente escucha (como Siri en iOS 18).
struct SiriEdgeGlow: View {
    @ObservedObject var voice: VoiceEngine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let active = voice.activity == .listening
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active || reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let width = 6 + CGFloat(voice.level) * 14
            ZStack {
                ForEach(0..<2, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 54, style: .continuous)
                        .strokeBorder(AngularGradient(colors: IridescentBorder.palette + [IridescentBorder.palette[0]],
                                                      center: .center, angle: .degrees(t * 70 + Double(i) * 180)),
                                      lineWidth: width * (i == 0 ? 1 : 2.4))
                        .blur(radius: i == 0 ? 2 : 22)
                        .opacity(i == 0 ? 0.95 : 0.7)
                }
            }
        }
        .ignoresSafeArea()
        .opacity(active ? 1 : 0)
        .animation(.easeInOut(duration: 0.35), value: active)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Ilustraciones por juego

struct GameVisualView: View {
    let visual: GameVisual
    let kind: GameKind
    var compact = false
    /// Respuesta tocada en la escena (barras del concurso).
    var onPick: ((String) -> Void)?

    var body: some View {
        Group {
            switch visual {
            case .none:
                GameIconView(kind: kind, size: compact ? 110 : 140)
                    .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
            case .hangman(let misses, let maxMisses):
                HangmanDrawing(misses: misses, maxMisses: maxMisses, lineWidth: compact ? 5 : 7, color: .white)
                    .padding(8)
                    .animation(.spring(duration: 0.4), value: misses)
            case .wheel(let slices, let selected, let spin):
                SpinningWheel(slices: slices, selected: selected, spin: spin)
            case .countdown(let deadline, let total):
                BombCountdown(deadline: deadline, total: total)
            case .ladder(let level):
                PrizeLadder(level: level, compact: compact)
            case .duel(let player, let cpu):
                DuelView(player: player, cpu: cpu)
            case .emoji(let emoji):
                Text(emoji)
                    .font(.system(size: compact ? 110 : 150))
                    .shadow(color: .black.opacity(0.35), radius: 16, y: 8)
                    .id(emoji)
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
            case .crystal(let confidence):
                CrystalBall(confidence: confidence)
            case .clues(let clues):
                ClueStack(clues: clues)
            case .quizShow(let state):
                QuizShowScene(state: state, compact: compact, onPick: onPick)
            case .globe:
                SpinningGlobe()
                    .scaleEffect(compact ? 0.75 : 1)
            case .radioOn:
                RadioOnView()
                    .scaleEffect(compact ? 0.75 : 1)
            case .animalCase(let clues, let reveal):
                AnimalReel(clues: clues, reveal: reveal, compact: compact)
            case .bomb(let state):
                BombScene(state: state, compact: true)
            case .spyEyes(let hints):
                SpyEyes(hints: hints, compact: compact)
            }
        }
        .animation(.spring(duration: 0.5, bounce: 0.35), value: visual)
        .frame(maxWidth: .infinity)
    }
}

/// Ruleta que gira varias vueltas y se detiene en la categoría elegida.
struct SpinningWheel: View {
    let slices: [WheelSlice]
    let selected: Int
    let spin: Int

    var body: some View {
        let count = max(slices.count, 1)
        let step = 360.0 / Double(count)
        // Ángulo para que el centro del sector elegido quede bajo el puntero (arriba).
        let target = Double(spin) * 1440 - (Double(selected) * step + step / 2)
        ZStack(alignment: .top) {
            ZStack {
                ForEach(Array(slices.enumerated()), id: \.offset) { index, slice in
                    WheelSliceShape(index: index, count: count).fill(Color(hex: slice.colorHex))
                    Image(systemName: slice.symbol)
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)
                        .offset(y: -80)
                        .rotationEffect(.degrees(Double(index) * step + step / 2))
                }
                Circle().strokeBorder(.white, lineWidth: 6)
                Circle().fill(.white).frame(width: 54, height: 54)
                Text("?").font(.system(size: 30, weight: .black, design: .rounded)).foregroundStyle(Color(hex: "#3A2FB8"))
            }
            .frame(width: 230, height: 230)
            .rotationEffect(.degrees(target))
            .animation(spin == 0 ? nil : .timingCurve(0.15, 0.85, 0.25, 1, duration: 2.6), value: spin)
            .shadow(color: .black.opacity(0.4), radius: 20, y: 10)

            Image(systemName: "arrowtriangle.down.fill")
                .font(.system(size: 30))
                .foregroundStyle(.white)
                .shadow(radius: 4)
                .offset(y: -14)
        }
        .frame(width: 240, height: 250)
    }
}

/// Bomba con cuenta regresiva circular que cambia de verde a rojo y tiembla al final.
struct BombCountdown: View {
    let deadline: Date
    let total: Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
            let remaining = max(0, deadline.timeIntervalSince(timeline.date))
            let fraction = total > 0 ? remaining / total : 0
            let urgent = remaining < 3
            ZStack {
                Circle().stroke(.white.opacity(0.12), lineWidth: 14)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(Color(hue: 0.33 * fraction, saturation: 0.85, brightness: 1),
                            style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text("💣").font(.system(size: 64))
                        .rotationEffect(.degrees(urgent ? sin(timeline.date.timeIntervalSinceReferenceDate * 40) * 8 : 0))
                    Text("\(Int(remaining.rounded(.up)))")
                        .font(.system(size: 30, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(urgent ? Color(hex: "#FF453A") : .white)
                }
            }
            .frame(width: 190, height: 190)
        }
    }
}

/// Escalera de premios: muestra el nivel actual y los vecinos; niveles seguros en dorado.
struct PrizeLadder: View {
    let level: Int
    var compact = false

    var body: some View {
        let range = max(0, level - 2)...min(MillionaireGame.prizes.count - 1, level + 2)
        VStack(spacing: 6) {
            ForEach(range.reversed(), id: \.self) { index in
                let current = index == level
                let safe = MillionaireGame.safeLevels.contains(index)
                HStack {
                    Text("\(index + 1)").font(.subheadline.weight(.bold)).monospacedDigit().frame(width: 28, alignment: .leading)
                    Spacer()
                    Text(MillionaireGame.prizes[index].formatted()).font(.headline.weight(current ? .heavy : .semibold)).monospacedDigit()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, current ? 11 : 7)
                .foregroundStyle(current ? Color.black : (safe ? Color(hex: "#FFD60A") : .white.opacity(index < level ? 0.45 : 0.85)))
                .background(
                    Capsule().fill(current ? AnyShapeStyle(LinearGradient(colors: [Color(hex: "#FFE08A"), Color(hex: "#D4A017")], startPoint: .top, endPoint: .bottom))
                                           : AnyShapeStyle(Color.white.opacity(0.08)))
                )
                .scaleEffect(current ? 1.05 : 1)
            }
        }
        .frame(maxWidth: compact ? 220 : 300)
        .animation(.spring(duration: 0.5), value: level)
    }
}

/// Dos cartas enfrentadas: tu jugada contra la del asistente.
struct DuelView: View {
    let player: String?
    let cpu: String?

    var body: some View {
        HStack(spacing: 18) {
            card(player, label: "Tú")
            Text("VS").font(.system(size: 24, weight: .black, design: .rounded)).foregroundStyle(.white.opacity(0.7))
            card(cpu, label: "Asistente")
        }
    }

    private func card(_ emoji: String?, label: LocalizedStringKey) -> some View {
        VStack(spacing: 8) {
            Text(emoji ?? "❔")
                .font(.system(size: 64))
                .frame(width: 112, height: 112)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                .rotation3DEffect(.degrees(emoji == nil ? 0 : 360), axis: (x: 0, y: 1, z: 0))
                .animation(.spring(duration: 0.6), value: emoji)
            Text(label).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
        }
    }
}

/// Bola de cristal que brilla más mientras más seguro está el genio.
struct CrystalBall: View {
    let confidence: Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [.white.opacity(0.9), Color(hex: "#B98CFF"), Color(hex: "#3B0A75")],
                                         center: .init(x: 0.4, y: 0.35), startRadius: 4, endRadius: 120))
                    .frame(width: 190, height: 190)
                    .shadow(color: Color(hex: "#B98CFF").opacity(0.4 + confidence * 0.6), radius: 20 + confidence * 40)
                ForEach(0..<5, id: \.self) { i in
                    Image(systemName: "sparkle")
                        .font(.system(size: 14 + CGFloat(i) * 3))
                        .foregroundStyle(.white.opacity(0.8))
                        .offset(x: cos(t * 0.8 + Double(i) * 1.3) * 60, y: sin(t * 1.1 + Double(i)) * 50)
                }
                Text("\(Int(confidence * 100))%")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                    .foregroundStyle(Color(hex: "#3B0A75"))
                    .offset(y: 60)
            }
            .frame(width: 220, height: 220)
        }
    }
}

/// Pistas apiladas: la más reciente resaltada.
struct ClueStack: View {
    let clues: [String]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Array(clues.enumerated()), id: \.offset) { index, clue in
                let latest = index == clues.count - 1
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: latest ? "lightbulb.max.fill" : "lightbulb.fill")
                        .foregroundStyle(latest ? Color(hex: "#FFD60A") : .white.opacity(0.5))
                    Text(clue)
                        .font(latest ? .body.weight(.semibold) : .subheadline)
                        .foregroundStyle(.white.opacity(latest ? 1 : 0.7))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(12)
                .background(.white.opacity(latest ? 0.14 : 0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.4), value: clues)
    }
}
