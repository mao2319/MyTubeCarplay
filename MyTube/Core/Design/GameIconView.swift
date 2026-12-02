import SwiftUI
import UIKit

/// Icono ilustrado de cada juego (squircle de iOS). La misma vista se rasteriza para CarPlay.
struct GameIconView: View {
    let kind: GameKind
    var size: CGFloat = 60

    @State private var remote: UIImage?

    var body: some View {
        ZStack {
            if let custom = remote ?? RemoteConfigStore.shared.gameIconURL(kind).flatMap({ IconProvider.shared.cachedImage(for: $0) }) {
                Image(uiImage: custom).resizable().scaledToFill()
            } else {
                kind.gradient
                artwork
            }
        }
        .frame(width: size, height: size)
        .task(id: RemoteConfigStore.shared.gameIconURL(kind)) {
            if let url = RemoteConfigStore.shared.gameIconURL(kind) { remote = await IconProvider.shared.image(from: url) }
        }
        .clipShape(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
            .strokeBorder(.white.opacity(0.12), lineWidth: max(0.5, size * 0.008)))
    }

    private var s: CGFloat { size }

    @ViewBuilder
    private var artwork: some View {
        switch kind {
        case .hangman:
            HangmanDrawing(misses: 6, maxMisses: 6, lineWidth: s * 0.045, color: .white)
                .padding(s * 0.18)
        case .radio:
            ZStack {
                symbol("radio.fill", 0.48)
                badge("globe.americas.fill", at: .bottomLeading, color: Color(hex: "#3FD0FF"))
                badge("questionmark", at: .topTrailing, color: Color(hex: "#FFD60A"))
            }
        case .song:
            ZStack {
                symbol("music.note", 0.5)
                badge("questionmark", at: .topTrailing, color: Color(hex: "#FFD60A"))
            }
        case .trivia:
            TriviaWheelGlyph().padding(s * 0.12)
        case .millionaire:
            ZStack {
                // Rayos de escenario
                ForEach(0..<12, id: \.self) { i in
                    Capsule()
                        .fill(LinearGradient(colors: [Color(hex: "#FFD66B").opacity(0.55), .clear], startPoint: .bottom, endPoint: .top))
                        .frame(width: s * 0.05, height: s * 0.5)
                        .offset(y: -s * 0.25)
                        .rotationEffect(.degrees(Double(i) * 30))
                }
                Circle()
                    .fill(LinearGradient(colors: [Color(hex: "#FFE9A6"), Color(hex: "#E0A82E"), Color(hex: "#9A6A0C")], startPoint: .top, endPoint: .bottom))
                    .frame(width: s * 0.58, height: s * 0.58)
                    .overlay(Circle().strokeBorder(Color(hex: "#FFF4CC"), lineWidth: s * 0.025).padding(s * 0.04))
                    .shadow(color: Color(hex: "#FFD60A").opacity(0.7), radius: s * 0.1)
                Image(systemName: "diamond.fill")
                    .font(.system(size: s * 0.2, weight: .bold))
                    .foregroundStyle(LinearGradient(colors: [Color(hex: "#E8F7FF"), Color(hex: "#5AC8FA")], startPoint: .top, endPoint: .bottom))
                    .offset(y: -s * 0.05)
                Text("1B")
                    .font(.system(size: s * 0.12, weight: .black, design: .rounded))
                    .foregroundStyle(Color(hex: "#5A3E00"))
                    .offset(y: s * 0.13)
            }
        case .genie:
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [.white.opacity(0.9), Color(hex: "#B98CFF").opacity(0.5), .clear],
                                         center: .center, startRadius: 0, endRadius: s * 0.34))
                    .frame(width: s * 0.66, height: s * 0.66)
                symbol("person.fill.questionmark", 0.36, color: Color(hex: "#3B0A75"))
                badge("sparkles", at: .topTrailing, color: Color(hex: "#FFD60A"))
            }
        case .film:
            ZStack {
                symbol("film", 0.46)
                badge("music.note", at: .bottomTrailing, color: Color(hex: "#FF4FA3"))
                badge("questionmark", at: .topTrailing, color: Color(hex: "#FFD60A"))
            }
        case .animals:
            ZStack {
                symbol("pawprint.fill", 0.44)
                badge("magnifyingglass", at: .bottomTrailing, color: Color(hex: "#FFD60A"))
            }
        case .ispy:
            ZStack {
                symbol("binoculars.fill", 0.46)
                badge("questionmark", at: .topTrailing, color: Color(hex: "#FFD60A"))
            }
        case .boom:
            ZStack {
                symbol("burst.fill", 0.74, color: Color(hex: "#FFD60A"))
                Text("×÷")
                    .font(.system(size: s * 0.22, weight: .black, design: .rounded))
                    .foregroundStyle(Color(hex: "#B3261E"))
            }
        case .rps:
            ZStack {
                symbol("hand.raised.fill", 0.34).offset(x: -s * 0.14, y: s * 0.1).rotationEffect(.degrees(-12))
                symbol("scissors", 0.3).offset(x: s * 0.16, y: -s * 0.12).rotationEffect(.degrees(20))
                Circle().fill(.white).frame(width: s * 0.16, height: s * 0.16).offset(x: s * 0.16, y: s * 0.18)
            }
        case .words:
            HStack(spacing: s * 0.02) {
                letterTile("CA")
                Image(systemName: "link")
                    .font(.system(size: s * 0.16, weight: .bold))
                    .foregroundStyle(.white)
                letterTile("SA")
            }
        case .karaoke:
            ZStack {
                symbol("music.mic", 0.46)
                badge("sparkles", at: .topTrailing, color: Color(hex: "#FFD60A"))
            }
        case .assistant:
            symbol("waveform", 0.48)
        }
    }

    private func symbol(_ name: String, _ scale: CGFloat, color: Color = .white) -> some View {
        Image(systemName: name)
            .font(.system(size: s * scale, weight: .semibold))
            .foregroundStyle(color)
            .shadow(color: .black.opacity(0.2), radius: s * 0.02, y: s * 0.01)
    }

    private func badge(_ name: String, at alignment: Alignment, color: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: s * 0.17, weight: .heavy))
            .foregroundStyle(color)
            .shadow(color: .black.opacity(0.35), radius: s * 0.02)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
            .padding(s * 0.12)
    }

    private func letterTile(_ text: String) -> some View {
        Text(text)
            .font(.system(size: s * 0.16, weight: .heavy, design: .rounded))
            .foregroundStyle(Color(hex: "#0A7D8C"))
            .padding(.horizontal, s * 0.03)
            .padding(.vertical, s * 0.02)
            .background(.white, in: RoundedRectangle(cornerRadius: s * 0.05, style: .continuous))
    }

    /// Imagen para CarPlay.
    @MainActor
    static func image(for kind: GameKind, size: CGFloat = 60, scale: CGFloat) -> UIImage {
        let renderer = ImageRenderer(content: GameIconView(kind: kind, size: size))
        renderer.scale = scale
        return renderer.uiImage ?? UIImage(systemName: "gamecontroller.fill")!
    }
}

/// Horca con el muñeco: se dibuja por partes según los errores (cabeza, cuerpo, brazos, piernas).
struct HangmanDrawing: View {
    let misses: Int
    let maxMisses: Int
    var lineWidth: CGFloat = 4
    var color: Color = .primary

    var body: some View {
        Canvas { context, size in
            let w = size.width, h = size.height
            let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
            var gallows = Path()
            gallows.move(to: CGPoint(x: w * 0.1, y: h * 0.95))
            gallows.addLine(to: CGPoint(x: w * 0.6, y: h * 0.95))
            gallows.move(to: CGPoint(x: w * 0.25, y: h * 0.95))
            gallows.addLine(to: CGPoint(x: w * 0.25, y: h * 0.05))
            gallows.addLine(to: CGPoint(x: w * 0.7, y: h * 0.05))
            gallows.addLine(to: CGPoint(x: w * 0.7, y: h * 0.18))
            context.stroke(gallows, with: .color(color.opacity(0.85)), style: style)

            let steps = Int((Double(misses) / Double(max(maxMisses, 1)) * 6).rounded())
            let cx = w * 0.7
            let headR = h * 0.1
            var body = Path()
            if steps >= 1 { body.addEllipse(in: CGRect(x: cx - headR, y: h * 0.18, width: headR * 2, height: headR * 2)) }
            let neck = h * 0.18 + headR * 2
            if steps >= 2 { body.move(to: CGPoint(x: cx, y: neck)); body.addLine(to: CGPoint(x: cx, y: h * 0.62)) }
            if steps >= 3 { body.move(to: CGPoint(x: cx, y: h * 0.45)); body.addLine(to: CGPoint(x: cx - w * 0.14, y: h * 0.53)) }
            if steps >= 4 { body.move(to: CGPoint(x: cx, y: h * 0.45)); body.addLine(to: CGPoint(x: cx + w * 0.14, y: h * 0.53)) }
            if steps >= 5 { body.move(to: CGPoint(x: cx, y: h * 0.62)); body.addLine(to: CGPoint(x: cx - w * 0.12, y: h * 0.82)) }
            if steps >= 6 { body.move(to: CGPoint(x: cx, y: h * 0.62)); body.addLine(to: CGPoint(x: cx + w * 0.12, y: h * 0.82)) }
            context.stroke(body, with: .color(color), style: style)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// Ruleta de 6 categorías con signo de interrogación al centro.
struct TriviaWheelGlyph: View {
    static let colors = ["#FF453A", "#FF9F0A", "#FFD60A", "#34C759", "#0A84FF", "#BF5AF2"]

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            ZStack {
                ForEach(0..<6, id: \.self) { index in
                    WheelSliceShape(index: index, count: 6)
                        .fill(Color(hex: Self.colors[index]))
                }
                Circle().strokeBorder(.white, lineWidth: size * 0.05)
                Circle().fill(.white).frame(width: size * 0.38, height: size * 0.38)
                Text("?")
                    .font(.system(size: size * 0.28, weight: .black, design: .rounded))
                    .foregroundStyle(Color(hex: "#3A2FB8"))
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct WheelSliceShape: Shape {
    let index: Int
    let count: Int

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        let step = 360.0 / Double(count)
        var path = Path()
        path.move(to: center)
        path.addArc(center: center, radius: radius,
                    startAngle: .degrees(Double(index) * step - 90),
                    endAngle: .degrees(Double(index + 1) * step - 90), clockwise: false)
        path.closeSubpath()
        return path
    }
}
