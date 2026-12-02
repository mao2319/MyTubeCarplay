import SwiftUI

/// Borde tornasol animado al estilo del brillo de Siri: un degradado angular que gira
/// lentamente y cambia de tono, con varias capas de resplandor difuminado.
struct IridescentBorder: View {
    var cornerRadius: CGFloat = 26
    var lineWidth: CGFloat = 4
    /// Segundos por vuelta completa del degradado.
    var period: Double = 6

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let palette: [Color] = [
        Color(hex: "#3FD0FF"), // cian
        Color(hex: "#5B6CFF"), // azul
        Color(hex: "#B05CFF"), // violeta
        Color(hex: "#FF4FA3"), // rosa
        Color(hex: "#FF8A3D"), // naranja
        Color(hex: "#FFD36B"), // ámbar
        Color(hex: "#3FD0FF"),
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            let gradient = AngularGradient(colors: Self.palette, center: .center,
                                           angle: .degrees((t / period * 360).truncatingRemainder(dividingBy: 360)))
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            ZStack {
                shape.strokeBorder(gradient, lineWidth: lineWidth * 4)
                    .blur(radius: lineWidth * 5)
                    .opacity(0.55 + 0.15 * sin(t * 1.3))
                shape.strokeBorder(gradient, lineWidth: lineWidth * 2)
                    .blur(radius: lineWidth * 1.5)
                    .opacity(0.8)
                shape.strokeBorder(gradient, lineWidth: lineWidth)
            }
            .hueRotation(.degrees(sin(t * 0.5) * 30))
            .compositingGroup()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Contenedor que dibuja el video con esquinas redondeadas dentro del borde tornasol.
struct IridescentFrame<Content: View>: View {
    var enabled: Bool
    var cornerRadius: CGFloat = 22
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            content
                .clipShape(RoundedRectangle(cornerRadius: enabled ? cornerRadius : 0, style: .continuous))
                .padding(enabled ? 7 : 0)
            if enabled {
                IridescentBorder(cornerRadius: cornerRadius + 5, lineWidth: 3)
                    .padding(2)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: enabled)
    }
}

#Preview {
    IridescentFrame(enabled: true) {
        Color.black.overlay(Image(systemName: "play.fill").font(.largeTitle).foregroundStyle(.white))
    }
    .frame(width: 600, height: 340)
    .background(.black)
}
