import SwiftUI

extension View {
    /// Vidrio líquido de iOS 26; en versiones anteriores, material translúcido con borde de luz.
    @ViewBuilder
    func liquidGlass<S: InsettableShape>(in shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: shape)
        } else {
            materialGlass(in: shape)
        }
        #else
        materialGlass(in: shape)
        #endif
    }

    private func materialGlass<S: InsettableShape>(in shape: S) -> some View {
        background(.ultraThinMaterial, in: shape)
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.08), .white.opacity(0.25)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
    }
}

/// Botón de la palabra clave con efecto Siri: borde y brillo tornasol animados.
/// Tocarlo equivale a decir "Go".
struct SiriWakePill: View {
    var title: LocalizedStringKey = "Di «Go» o «Let's Go»"
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                SiriWakeOrb(size: 24)
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
            }
            .padding(.leading, 8)
            .padding(.trailing, 14)
            .frame(height: 40)
            .background(.regularMaterial, in: Capsule())
            .background { glow }
            .overlay { border }
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text("Manos libres: di Let's Go y tu orden"))
    }

    private var border: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            Capsule().strokeBorder(Self.gradient(timeline.date), lineWidth: 2.5)
        }
        .allowsHitTesting(false)
    }

    private var glow: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            Capsule().fill(Self.gradient(timeline.date)).blur(radius: 12).opacity(0.75)
        }
        .allowsHitTesting(false)
    }

    static func gradient(_ date: Date) -> AngularGradient {
        let t = date.timeIntervalSinceReferenceDate
        return AngularGradient(colors: IridescentBorder.palette, center: .center,
                               angle: .degrees((t * 80).truncatingRemainder(dividingBy: 360)))
    }
}

/// Esfera pequeña tipo Siri.
struct SiriWakeOrb: View {
    var size: CGFloat = 24
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let pulse = 1 + 0.06 * sin(timeline.date.timeIntervalSinceReferenceDate * 3)
            Circle()
                .fill(SiriWakePill.gradient(timeline.date))
                .overlay { Circle().fill(RadialGradient(colors: [.white.opacity(0.9), .clear], center: .center, startRadius: 0, endRadius: size * 0.5)) }
                .frame(width: size, height: size)
                .scaleEffect(pulse)
        }
        .accessibilityHidden(true)
    }
}
