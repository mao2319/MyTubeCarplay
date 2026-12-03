import SwiftUI
import UIKit

/// Icono de cada juego (Assets/GameIcons, se generan con branding/game-icons/build.py) en squircle de iOS. La misma vista se rasteriza para CarPlay.
struct GameIconView: View {
    let kind: GameKind
    var size: CGFloat = 60

    @State private var remote: UIImage?

    var body: some View {
        ZStack {
            if let custom = remote ?? RemoteConfigStore.shared.gameIconURL(kind).flatMap({ IconProvider.shared.cachedImage(for: $0) }) {
                Image(uiImage: custom).resizable().scaledToFill()
            } else {
                Image("game-\(kind.rawValue)").resizable().scaledToFill()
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
