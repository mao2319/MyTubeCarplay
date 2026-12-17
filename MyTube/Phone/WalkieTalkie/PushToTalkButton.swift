import SwiftUI

/// Botón central del Radioteléfono: mantener presionado para hablar.
/// Para no activarse al mover el mapa o rozarlo: exige 0,25 s con el dedo quieto y se cancela
/// si el dedo se desliza más de 60 pt.
struct PushToTalkButton: View {
    @ObservedObject var radio: WalkieTalkieStore
    var size: CGFloat = 168
    /// Sin texto debajo (barra de radio en Let's Go Maps).
    var compact = false

    @State private var holdTask: Task<Void, Never>?
    @State private var startPoint: CGPoint?
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                rings
                Circle()
                    .fill(fill)
                    .overlay(Circle().fill(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center)))
                    .overlay(Circle().strokeBorder(.white.opacity(0.25), lineWidth: 2))
                    .shadow(color: tint.opacity(0.55), radius: radio.ptt == .transmitting ? 28 : 14, y: 8)
                    .frame(width: size, height: size)
                    .scaleEffect(radio.ptt == .pressing ? 0.94 : (radio.ptt == .transmitting ? 1.04 : 1))
                icon
            }
            .frame(width: size + (compact ? 16 : 70), height: size + (compact ? 16 : 70))
            .contentShape(Circle())
            .gesture(press)
            .animation(.spring(duration: 0.3, bounce: 0.35), value: radio.ptt)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Hablar"))
            .accessibilityValue(Text(caption))
            .accessibilityHint(Text("Mantén presionado para hablar"))
            .accessibilityAddTraits(.isButton)

            if !compact {
                Text(caption)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .contentTransition(.opacity)
            }
            if radio.ptt == .queued && !compact {
                Button("Cancelar turno") { radio.cancelTurn() }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(RadioPalette.muted)
            }
        }
        .onAppear { pulse = true }
    }

    // MARK: - Apariencia por estado

    private var tint: Color {
        switch radio.ptt {
        case .idle, .pressing: RadioPalette.green
        case .transmitting: RadioPalette.red
        case .busy, .queued: RadioPalette.orange
        case .connecting: Color(hex: "#5B6B7C")
        case .error: RadioPalette.red
        }
    }

    private var fill: LinearGradient {
        LinearGradient(colors: [tint.opacity(0.95), tint.opacity(0.7)], startPoint: .top, endPoint: .bottom)
    }

    private var caption: String {
        radio.started ? stateCaption : String(localized: "Radio desconectada · actívala arriba")
    }

    private var stateCaption: String {
        switch radio.ptt {
        case .idle: String(localized: "Mantén presionado para hablar")
        case .pressing: String(localized: "Sigue presionando…")
        case .transmitting: String(localized: "Transmitiendo · suelta para terminar")
        case .busy: String(localized: "\(radio.speaker?.alias ?? String(localized: "Alguien")) está hablando · presiona para pedir turno")
        case .queued: String(localized: "Turno pedido · te avisamos cuando puedas hablar")
        case .connecting: String(localized: "Conectando a la sala…")
        case .error: String(localized: "No se pudo conectar · toca para reintentar")
        }
    }

    @ViewBuilder
    private var icon: some View {
        switch radio.ptt {
        case .connecting:
            ProgressView().controlSize(.large).tint(.white)
        case .busy, .queued:
            if let speaker = radio.speaker {
                DriverAvatarView(avatar: speaker.avatar, size: size * 0.46)
            } else {
                Image(systemName: "hourglass").font(.system(size: size * 0.3, weight: .bold)).foregroundStyle(.white)
            }
        case .error:
            Image(systemName: "wifi.exclamationmark").font(.system(size: size * 0.3, weight: .bold)).foregroundStyle(.white)
        default:
            Image("radio-mic")
                .resizable()
                .scaledToFit()
                .frame(width: size * 0.5, height: size * 0.5)
                .shadow(color: .black.opacity(0.25), radius: 6, y: 4)
        }
    }

    /// Ondas mientras se transmite o alguien habla.
    private var rings: some View {
        let active = !compact && (radio.ptt == .transmitting || radio.ptt == .busy)
        return ZStack {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .stroke(tint.opacity(active ? 0.45 : 0.12), lineWidth: 3)
                    .frame(width: size, height: size)
                    .scaleEffect(active && pulse ? 1.0 + CGFloat(i + 1) * 0.14 : 1.0 + CGFloat(i) * 0.04)
                    .opacity(active && pulse ? 0.15 : 0.6)
                    .animation(active ? .easeOut(duration: 1.4).repeatForever(autoreverses: false).delay(Double(i) * 0.35) : .default,
                               value: pulse && active)
            }
        }
    }

    // MARK: - Gesto

    private var press: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard radio.started else { return }
                if startPoint == nil {
                    startPoint = value.startLocation
                    radio.pressBegan()
                    guard radio.ptt == .pressing else { return }
                    holdTask = Task {
                        try? await Task.sleep(for: .milliseconds(250))
                        guard !Task.isCancelled else { return }
                        radio.pressConfirmed()
                    }
                } else if let start = startPoint, hypot(value.location.x - start.x, value.location.y - start.y) > 60 {
                    // Deslizó fuera: se cancela sin crear reporte.
                    holdTask?.cancel()
                    radio.pressEnded(cancelled: radio.ptt == .pressing)
                }
            }
            .onEnded { _ in
                holdTask?.cancel()
                holdTask = nil
                startPoint = nil
                radio.pressEnded()
            }
    }
}
