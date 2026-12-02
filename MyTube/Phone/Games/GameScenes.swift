import SwiftUI

// MARK: - Concurso (Rumbo al billón)

/// Escenario de concurso: reflectores que barren, pregunta en panel, barras de respuesta que se iluminan
/// en ámbar al fijarse y pasan a verde (correcta) o rojo (errada), comodines y premio actual.
struct QuizShowScene: View {
    let state: QuizShowState
    var compact = false
    var onPick: ((String) -> Void)?

    var body: some View {
        VStack(spacing: compact ? 8 : 14) {
            header
            questionPanel
            if !state.options.isEmpty {
                let columns = compact ? [GridItem(.flexible()), GridItem(.flexible())] : [GridItem(.flexible())]
                LazyVGrid(columns: columns, spacing: compact ? 6 : 10) {
                    ForEach(state.options.indices, id: \.self) { index in
                        AnswerBar(letter: GameText.optionLetters[index], text: state.options[index],
                                  status: status(for: index), votes: state.audience[index], compact: compact)
                            .opacity(state.visible.contains(index) ? 1 : 0.12)
                            .onTapGesture {
                                guard state.visible.contains(index), state.correct == nil else { return }
                                onPick?(GameText.optionLetters[index])
                            }
                    }
                }
            }
        }
        .background(Spotlights().opacity(0.9).allowsHitTesting(false))
        .animation(.spring(duration: 0.45), value: state)
    }

    private var header: some View {
        HStack(spacing: 10) {
            ForEach(["50", "friend", "audience"], id: \.self) { lifeline in
                let available = state.lifelines.contains(lifeline)
                Group {
                    if lifeline == "50" {
                        Text("50:50").font(.system(size: 12, weight: .heavy, design: .rounded))
                    } else {
                        Image(systemName: lifeline == "friend" ? "phone.fill" : "person.3.fill").font(.system(size: 13, weight: .bold))
                    }
                }
                .frame(width: 46, height: 30)
                .background(Capsule().fill(available ? Color(hex: "#2A2370") : Color.white.opacity(0.06)))
                .overlay(Capsule().strokeBorder(available ? Color(hex: "#9C8CFF") : .white.opacity(0.15), lineWidth: 1.5))
                .overlay { if !available { Image(systemName: "xmark").font(.system(size: 18, weight: .bold)).foregroundStyle(Color(hex: "#FF453A")) } }
                .foregroundStyle(.white.opacity(available ? 1 : 0.35))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text("Pregunta \(state.level + 1)/15").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.7))
                Text(state.prize)
                    .font(.system(size: compact ? 15 : 18, weight: .heavy, design: .rounded))
                    .foregroundStyle(LinearGradient(colors: [Color(hex: "#FFE08A"), Color(hex: "#D4A017")], startPoint: .top, endPoint: .bottom))
                    .contentTransition(.numericText())
            }
        }
    }

    private var questionPanel: some View {
        Text(state.question)
            .font(.system(size: compact ? 17 : 20, weight: .bold, design: .rounded))
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .minimumScaleFactor(0.6)
            .lineLimit(4)
            .padding(.vertical, compact ? 10 : 16)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: "#1C1460"), Color(hex: "#0B0828")], startPoint: .top, endPoint: .bottom))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [Color(hex: "#C9BCFF"), Color(hex: "#5B47D6")], startPoint: .top, endPoint: .bottom), lineWidth: 2)
            )
            .shadow(color: Color(hex: "#5B47D6").opacity(0.6), radius: 18)
            .id(state.question)
            .transition(.scale(scale: 0.9).combined(with: .opacity))
    }

    private func status(for index: Int) -> AnswerBar.Status {
        if let correct = state.correct {
            if index == correct { return .correct }
            if index == state.selected { return .wrong }
            return .dimmed
        }
        return index == state.selected ? .locked : .idle
    }
}

struct AnswerBar: View {
    enum Status { case idle, locked, correct, wrong, dimmed }

    let letter: String
    let text: String
    let status: Status
    var votes: Int?
    var compact = false

    @State private var pulse = false

    var body: some View {
        HStack(spacing: 10) {
            Text(letter)
                .font(.system(size: compact ? 14 : 16, weight: .heavy, design: .rounded))
                .foregroundStyle(status == .idle ? Color(hex: "#FFD60A") : .black.opacity(0.75))
            Text(text)
                .font(.system(size: compact ? 14 : 16, weight: .semibold, design: .rounded))
                .foregroundStyle(status == .idle || status == .dimmed ? .white : .black)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            if let votes {
                Text("\(votes)%").font(.caption.weight(.heavy)).monospacedDigit()
                    .foregroundStyle(status == .idle ? .white.opacity(0.8) : .black.opacity(0.7))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, compact ? 9 : 13)
        .frame(maxWidth: .infinity)
        .background(Capsule().fill(fill))
        .overlay(Capsule().strokeBorder(border, lineWidth: 2))
        .shadow(color: glow, radius: status == .idle ? 0 : 16)
        .scaleEffect(status == .locked && pulse ? 1.03 : 1)
        .opacity(status == .dimmed ? 0.45 : 1)
        .onChange(of: status) { _, value in
            if value == .locked {
                withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) { pulse = true }
            } else {
                pulse = false
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var fill: AnyShapeStyle {
        switch status {
        case .idle, .dimmed:
            AnyShapeStyle(LinearGradient(colors: [Color(hex: "#18124F"), Color(hex: "#0A0726")], startPoint: .top, endPoint: .bottom))
        case .locked:
            AnyShapeStyle(LinearGradient(colors: [Color(hex: "#FFD66B"), Color(hex: "#F29A12")], startPoint: .top, endPoint: .bottom))
        case .correct:
            AnyShapeStyle(LinearGradient(colors: [Color(hex: "#7CF29A"), Color(hex: "#1FAF4B")], startPoint: .top, endPoint: .bottom))
        case .wrong:
            AnyShapeStyle(LinearGradient(colors: [Color(hex: "#FF8A80"), Color(hex: "#D7261E")], startPoint: .top, endPoint: .bottom))
        }
    }

    private var border: Color {
        switch status {
        case .idle, .dimmed: Color(hex: "#7E6CF2")
        case .locked: Color(hex: "#FFF1B8")
        case .correct: Color(hex: "#D8FFE2")
        case .wrong: Color(hex: "#FFD1CD")
        }
    }

    private var glow: Color {
        switch status {
        case .locked: Color(hex: "#FFB020").opacity(0.7)
        case .correct: Color(hex: "#34C759").opacity(0.8)
        case .wrong: Color(hex: "#FF453A").opacity(0.8)
        default: .clear
        }
    }
}

/// Reflectores de estudio que barren el escenario.
struct Spotlights: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                ZStack {
                    ForEach(0..<3, id: \.self) { i in
                        let angle = sin(t * 0.6 + Double(i) * 2.1) * 28
                        LinearGradient(colors: [Color(hex: ["#9C8CFF", "#FFD66B", "#5AC8FA"][i]).opacity(0.28), .clear], startPoint: .top, endPoint: .bottom)
                            .frame(width: geo.size.width * 0.35, height: geo.size.height * 1.4)
                            .mask(Triangle())
                            .rotationEffect(.degrees(angle), anchor: .top)
                            .position(x: geo.size.width * (0.2 + 0.3 * Double(i)), y: geo.size.height * 0.65)
                            .blur(radius: 12)
                    }
                }
            }
        }
    }
}

private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

// MARK: - Adivina la radio

/// Planeta girando mientras se busca una emisora en algún lugar del mundo.
struct SpinningGlobe: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let globes = ["globe.americas.fill", "globe.europe.africa.fill", "globe.asia.australia.fill"]
            let index = Int(t / 0.9) % globes.count
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Color(hex: "#5AC8FA").opacity(0.45), .clear], center: .center, startRadius: 30, endRadius: 140))
                    .frame(width: 260, height: 260)
                ForEach(0..<3, id: \.self) { ring in
                    Ellipse()
                        .strokeBorder(Color.white.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [4, 6]))
                        .frame(width: 210 + CGFloat(ring) * 22, height: 70 + CGFloat(ring) * 10)
                        .rotationEffect(.degrees(t * (20 + Double(ring) * 12)))
                }
                Image(systemName: globes[index])
                    .font(.system(size: 120))
                    .symbolRenderingMode(.multicolor)
                    .foregroundStyle(Color(hex: "#5AC8FA"), Color(hex: "#34C759"))
                    .rotation3DEffect(.degrees(sin(t * 1.2) * 18), axis: (x: 0, y: 1, z: 0))
                    .contentTransition(.symbolEffect(.replace))
                    .animation(.easeInOut(duration: 0.4), value: index)
                Image(systemName: "dot.radiowaves.left.and.right")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(Color(hex: "#FFD60A"))
                    .offset(x: cos(t * 1.6) * 110, y: sin(t * 1.6) * 34)
                    .symbolEffect(.variableColor.iterative, options: .repeating)
            }
            .frame(width: 280, height: 260)
        }
    }
}

/// Radio antigua sonando: altavoz que late, dial que se mueve, ecualizador y notas que salen.
struct RadioOnView: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
            RadioOnFrame(t: timeline.date.timeIntervalSinceReferenceDate)
        }
    }
}

/// Un cuadro de la animación (separado en piezas pequeñas para que el compilador lo resuelva rápido).
private struct RadioOnFrame: View {
    let t: Double

    var body: some View {
        ZStack {
            ForEach(0..<4, id: \.self) { i in note(i) }
            cabinet
            HStack(spacing: 22) {
                speaker
                VStack(alignment: .leading, spacing: 10) {
                    dial
                    equalizer
                }
            }
            antenna
        }
        .frame(width: 280, height: 260)
    }

    private func note(_ i: Int) -> some View {
        let phase: Double = (t * 0.7 + Double(i) * 0.25).truncatingRemainder(dividingBy: 1)
        let x: CGFloat = CGFloat(i - 2) * 40 + CGFloat(sin(t * 2 + Double(i)) * 10)
        let y: CGFloat = CGFloat(-80 - phase * 70)
        let name: String = i.isMultiple(of: 2) ? "music.note" : "music.quarternote.3"
        return Image(systemName: name)
            .font(.system(size: 22, weight: .bold))
            .foregroundStyle(Color(hex: "#FFD60A").opacity(1 - phase))
            .offset(x: x, y: y)
    }

    private var cabinet: some View {
        let gradient = LinearGradient(colors: [Color(hex: "#FF7A45"), Color(hex: "#C2187A")], startPoint: .topLeading, endPoint: .bottomTrailing)
        return RoundedRectangle(cornerRadius: 30, style: .continuous)
            .fill(gradient)
            .frame(width: 230, height: 150)
            .shadow(color: Color(hex: "#FF7A45").opacity(0.5), radius: 24)
    }

    private var speaker: some View {
        let scale: CGFloat = 1 + 0.07 * CGFloat(abs(sin(t * 7)))
        return ZStack {
            Circle().fill(Color.black.opacity(0.35)).frame(width: 96, height: 96)
            ForEach(0..<3, id: \.self) { ring in speakerRing(ring) }
        }
        .scaleEffect(scale)
    }

    private func speakerRing(_ ring: Int) -> some View {
        let size: CGFloat = 30 + CGFloat(ring) * 22
        return Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 2).frame(width: size, height: size)
    }

    private var dial: some View {
        let x: CGFloat = 38 + CGFloat(sin(t * 0.8) * 36)
        return ZStack(alignment: .leading) {
            Capsule().fill(Color.black.opacity(0.35)).frame(width: 80, height: 10)
            Capsule().fill(Color(hex: "#FFD60A")).frame(width: 4, height: 18).offset(x: x)
        }
    }

    private var equalizer: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(0..<7, id: \.self) { bar in equalizerBar(bar) }
        }
        .frame(height: 44, alignment: .bottom)
    }

    private func equalizerBar(_ bar: Int) -> some View {
        let wave: Double = abs(sin(t * (5 + Double(bar)) + Double(bar)))
        let height: CGFloat = 8 + CGFloat(wave * 34)
        return Capsule().fill(Color.white.opacity(0.9)).frame(width: 7, height: height)
    }

    private var antenna: some View {
        Image(systemName: "antenna.radiowaves.left.and.right")
            .font(.system(size: 26, weight: .bold))
            .foregroundStyle(.white)
            .offset(x: 86, y: -96)
            .symbolEffect(.variableColor.iterative, options: .repeating)
    }
}

// MARK: - Detective de animales

/// Cinta de animales que corre mientras el jugador piensa; al revelar se detiene en el animal correcto.
struct AnimalReel: View {
    let clues: [String]
    let reveal: String?
    var compact = false

    private static let parade = ["🐄", "🐶", "🦁", "🐘", "🐒", "🐸", "🦆", "🐧", "🦒", "🐻", "🐰", "🦜", "🐊", "🦈", "🐢", "🦓", "🐨", "🦘", "🐼", "🦉", "🐯", "🦩", "🐙", "🐋", "🦀", "🦋"]

    var body: some View {
        VStack(spacing: 12) {
            reel
            if !compact, !clues.isEmpty {
                ClueStack(clues: Array(clues.suffix(3)))
            }
        }
    }

    private var reel: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.black.opacity(0.35))
            // Perforaciones de película arriba y abajo
            VStack {
                sprockets
                Spacer()
                sprockets
            }
            .padding(.vertical, 6)
            if let reveal {
                Text(reveal)
                    .font(.system(size: 88))
                    .shadow(color: .white.opacity(0.5), radius: 18)
                    .transition(.scale(scale: 0.2).combined(with: .opacity))
                    .id(reveal)
            } else {
                TimelineView(.animation(minimumInterval: 1 / 60)) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    let spacing: CGFloat = 86
                    let total = spacing * CGFloat(Self.parade.count)
                    let offset = CGFloat((t * 140).truncatingRemainder(dividingBy: Double(total)))
                    GeometryReader { geo in
                        ZStack {
                            ForEach(0..<(Self.parade.count * 2), id: \.self) { i in
                                let x = CGFloat(i) * spacing - offset
                                let distance = abs(x + spacing / 2 - geo.size.width / 2) / (geo.size.width / 2)
                                Text(Self.parade[i % Self.parade.count])
                                    .font(.system(size: 52))
                                    .scaleEffect(1.15 - min(1, distance) * 0.4)
                                    .opacity(1 - min(1, distance) * 0.6)
                                    .blur(radius: min(1, distance) * 2)
                                    .position(x: x + spacing / 2, y: geo.size.height / 2)
                            }
                            Text("?")
                                .font(.system(size: 34, weight: .black, design: .rounded))
                                .foregroundStyle(Color(hex: "#FFD60A"))
                                .padding(.horizontal, 12)
                                .background(Capsule().fill(Color.black.opacity(0.55)))
                                .position(x: geo.size.width / 2, y: geo.size.height - 18)
                        }
                    }
                    .clipped()
                }
            }
        }
        .frame(height: compact ? 140 : 160)
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.15), lineWidth: 1.5))
        .animation(.spring(duration: 0.6, bounce: 0.4), value: reveal)
    }

    private var sprockets: some View {
        HStack(spacing: 10) {
            ForEach(0..<16, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 2).fill(.white.opacity(0.18)).frame(width: 12, height: 7)
            }
        }
    }
}

// MARK: - Boom

/// Bomba de juego: mecha que se consume con chispas, cuenta regresiva digital, racha en llamas,
/// vidas y explosión con destello y sacudida.
struct BombScene: View {
    let state: BombState
    var compact = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60)) { timeline in
            let now = timeline.date
            let t = now.timeIntervalSinceReferenceDate
            let remaining = max(0, state.deadline.timeIntervalSince(now))
            let fraction = state.total > 0 ? remaining / state.total : 0
            let urgent = remaining > 0 && remaining < 3
            VStack(spacing: compact ? 6 : 12) {
                hud
                ZStack {
                    if state.exploded {
                        explosion(t: t)
                    } else {
                        bomb(t: t, fraction: fraction, urgent: urgent)
                    }
                }
                .frame(height: compact ? 150 : 210)
                .offset(x: urgent ? sin(t * 60) * 3 : 0, y: urgent ? cos(t * 50) * 2 : 0)

                if !state.problem.isEmpty {
                    Text(state.problem)
                        .font(.system(size: compact ? 40 : 54, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .shadow(color: Color(hex: "#FF9F0A").opacity(0.6), radius: 12)
                        .contentTransition(.numericText())
                    Text(remaining > 0 && !state.exploded ? String(format: "%04.1f", remaining) : "00.0")
                        .font(.system(size: compact ? 20 : 26, weight: .bold, design: .monospaced))
                        .foregroundStyle(urgent ? Color(hex: "#FF453A") : Color(hex: "#34C759"))
                        .padding(.horizontal, 14).padding(.vertical, 4)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.black.opacity(0.6)))
                }
            }
        }
        .animation(.spring(duration: 0.35, bounce: 0.5), value: state)
    }

    private var hud: some View {
        HStack {
            HStack(spacing: 3) {
                ForEach(0..<BoomGame.lives, id: \.self) { i in
                    Image(systemName: i < state.lives ? "heart.fill" : "heart")
                        .foregroundStyle(i < state.lives ? Color(hex: "#FF375F") : .white.opacity(0.3))
                }
            }
            Spacer()
            if state.streak >= 2 {
                Label("×\(state.streak)", systemImage: "flame.fill")
                    .font(.headline.weight(.heavy))
                    .foregroundStyle(LinearGradient(colors: [Color(hex: "#FFD60A"), Color(hex: "#FF453A")], startPoint: .top, endPoint: .bottom))
                    .symbolEffect(.bounce, value: state.streak)
            }
            Spacer()
            Text("\(state.score)")
                .font(.system(size: 20, weight: .heavy, design: .rounded)).monospacedDigit()
                .foregroundStyle(Color(hex: "#FFD60A"))
                .contentTransition(.numericText())
        }
        .font(.title3)
    }

    private func bomb(t: Double, fraction: Double, urgent: Bool) -> some View {
        ZStack {
            // Mecha que se acorta
            Path { path in
                path.move(to: CGPoint(x: 120, y: 62))
                path.addQuadCurve(to: CGPoint(x: 120 + 70 * fraction, y: 62 - 60 * fraction),
                                  control: CGPoint(x: 140 + 20 * fraction, y: 20))
            }
            .stroke(Color(hex: "#C8A46B"), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            .frame(width: 240, height: 210)
            // Chispa en la punta de la mecha
            ZStack {
                ForEach(0..<8, id: \.self) { i in
                    let angle = Double(i) / 8 * .pi * 2 + t * 9
                    Capsule().fill(Color(hex: i.isMultiple(of: 2) ? "#FFD60A" : "#FF9F0A"))
                        .frame(width: 3, height: 10 + abs(sin(t * 30 + Double(i))) * 8)
                        .offset(y: -10)
                        .rotationEffect(.radians(angle))
                }
                Circle().fill(.white).frame(width: 8, height: 8).blur(radius: 1)
            }
            .offset(x: 70 * fraction, y: -60 * fraction - 43)
            // Cuerpo de la bomba
            Circle()
                .fill(RadialGradient(colors: [Color(hex: "#5A5A66"), Color(hex: "#141418")], center: .init(x: 0.35, y: 0.3), startRadius: 4, endRadius: 90))
                .frame(width: 150, height: 150)
                .overlay(Circle().fill(.white.opacity(0.18)).frame(width: 34, height: 22).offset(x: -34, y: -40).blur(radius: 3))
                .overlay(Circle().strokeBorder(urgent ? Color(hex: "#FF453A").opacity(0.5 + 0.5 * sin(t * 18)) : .clear, lineWidth: 5))
                .offset(y: 24)
                .scaleEffect(urgent ? 1 + 0.04 * sin(t * 18) : 1)
            RoundedRectangle(cornerRadius: 6).fill(Color(hex: "#2A2A30"))
                .frame(width: 40, height: 24).offset(y: -50)
        }
    }

    private func explosion(t: Double) -> some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [.white, Color(hex: "#FFD60A"), Color(hex: "#FF453A"), .clear], center: .center, startRadius: 0, endRadius: 130))
                .frame(width: 260, height: 260)
                .scaleEffect(1 + 0.06 * sin(t * 20))
            Image(systemName: "burst.fill")
                .font(.system(size: 150))
                .foregroundStyle(Color(hex: "#FF9F0A"))
                .rotationEffect(.degrees(t * 40))
            Text("BOOM!")
                .font(.system(size: 46, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: Color(hex: "#B3261E"), radius: 0, x: 3, y: 3)
                .rotationEffect(.degrees(-8))
        }
        .transition(.scale(scale: 0.2).combined(with: .opacity))
    }
}

/// Teclado numérico compacto (2 filas) para responder en Boom tocando, además de la voz.
struct NumberPad: View {
    let onSubmit: (String) -> Void
    @State private var value = ""

    var body: some View {
        VStack(spacing: 6) {
            Text(value.isEmpty ? " " : value)
                .font(.system(size: 26, weight: .heavy, design: .rounded)).monospacedDigit()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.08)))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 6) {
                ForEach(["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "⌫", "✓"], id: \.self) { key in
                    Button {
                        switch key {
                        case "⌫": if !value.isEmpty { value.removeLast() }
                        case "✓":
                            guard !value.isEmpty else { return }
                            onSubmit(value)
                            value = ""
                        default: if value.count < 5 { value.append(key) }
                        }
                    } label: {
                        Text(key)
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(key == "✓" ? Color(hex: "#34C759") : Color.white.opacity(0.12)))
                    }
                    .buttonStyle(PressableStyle())
                    .foregroundStyle(.white)
                }
            }
        }
    }
}

// MARK: - Veo veo

/// Dos ojos que miran a un lado y al otro y parpadean, con las pistas debajo.
struct SpyEyes: View {
    let hints: [String]
    var compact = false

    var body: some View {
        VStack(spacing: 14) {
            TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
                SpyEyesFrame(t: timeline.date.timeIntervalSinceReferenceDate, size: compact ? 70 : 96)
            }
            .frame(height: compact ? 100 : 130)
            if !hints.isEmpty {
                ClueStack(clues: Array(hints.suffix(compact ? 2 : 3)))
            }
        }
    }
}

private struct SpyEyesFrame: View {
    let t: Double
    let size: CGFloat

    /// Mirada: se queda a un lado, cruza y se queda al otro (no un vaivén continuo).
    private var look: CGFloat {
        let phase = t.truncatingRemainder(dividingBy: 4) / 4
        let raw = sin(phase * 2 * .pi)
        let eased = raw >= 0 ? min(1, raw * 1.6) : max(-1, raw * 1.6)
        return CGFloat(eased)
    }

    /// Párpado: parpadeo rápido cada ~3 s (y uno doble de vez en cuando).
    private var lid: CGFloat {
        let cycle = t.truncatingRemainder(dividingBy: 3.2)
        let blink = { (start: Double) -> CGFloat in
            let d = cycle - start
            guard d >= 0, d < 0.18 else { return 0 }
            return CGFloat(sin(d / 0.18 * .pi))
        }
        return max(blink(2.9), Int(t / 3.2) % 3 == 0 ? blink(2.55) : 0)
    }

    var body: some View {
        HStack(spacing: size * 0.25) {
            eye
            eye
        }
    }

    private var eye: some View {
        let width = size
        let height = size * 0.78
        let pupilX = look * width * 0.22
        let pupilY = CGFloat(sin(t * 0.7)) * height * 0.05
        return ZStack {
            Ellipse().fill(.white)
            Circle()
                .fill(RadialGradient(colors: [Color(hex: "#5AC8FA"), Color(hex: "#1E6FD9")], center: .center, startRadius: 2, endRadius: width * 0.24))
                .frame(width: width * 0.46, height: width * 0.46)
                .overlay(Circle().fill(.black).frame(width: width * 0.22, height: width * 0.22))
                .overlay(Circle().fill(.white).frame(width: width * 0.09, height: width * 0.09).offset(x: -width * 0.07, y: -width * 0.07))
                .offset(x: pupilX, y: pupilY)
            // Párpado que baja al parpadear
            Rectangle()
                .fill(Color(hex: "#3FD0FF"))
                .frame(height: height * lid)
                .frame(maxHeight: .infinity, alignment: .top)
        }
        .frame(width: width, height: height)
        .clipShape(Ellipse())
        .overlay(Ellipse().strokeBorder(Color.black.opacity(0.75), lineWidth: 4))
        .shadow(color: .black.opacity(0.35), radius: 10, y: 6)
    }
}
