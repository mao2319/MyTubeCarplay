import SwiftUI
import UIKit

/// Icono de Let's Go Maps: mapa plegado con calles, una ruta, el pin de destino y un carro sobre la ruta.
struct MapAppIcon: View {
    var size: CGFloat = 60

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        ZStack {
            LinearGradient(colors: [Color(hex: "#3FD0FF"), Color(hex: "#1E6FD9")], startPoint: .topLeading, endPoint: .bottomTrailing)
            FoldedMap()
                .padding(size * 0.13)
            RouteLine()
                .stroke(Color(hex: "#F23D5C"), style: StrokeStyle(lineWidth: size * 0.06, lineCap: .round, lineJoin: .round))
                .padding(size * 0.13)
            // Pin de destino
            Image(systemName: "mappin.circle.fill")
                .font(.system(size: size * 0.22, weight: .bold))
                .foregroundStyle(.white, Color(hex: "#F23D5C"))
                .shadow(color: .black.opacity(0.25), radius: size * 0.02)
                .position(x: size * 0.74, y: size * 0.27)
            // Carro sobre la ruta
            Image(systemName: "car.fill")
                .font(.system(size: size * 0.17, weight: .bold))
                .foregroundStyle(Color(hex: "#1C1C1E"))
                .padding(size * 0.035)
                .background(Circle().fill(.white))
                .shadow(color: .black.opacity(0.3), radius: size * 0.025, y: size * 0.01)
                .position(x: size * 0.33, y: size * 0.67)
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.15), lineWidth: max(0.5, size * 0.008)))
    }

    /// Imagen para CarPlay.
    @MainActor
    static func image(size: CGFloat = 60, scale: CGFloat) -> UIImage {
        let renderer = ImageRenderer(content: MapAppIcon(size: size))
        renderer.scale = scale
        return renderer.uiImage ?? UIImage(systemName: "map.fill")!
    }
}

/// Mapa de tres paneles plegados con calles.
private struct FoldedMap: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack {
                ForEach(0..<3, id: \.self) { panel in
                    Panel(index: panel)
                        .fill(panel == 1 ? Color(hex: "#E3F4E8") : Color(hex: "#F5FBF7"))
                }
                // Calles
                Path { p in
                    p.move(to: CGPoint(x: 0, y: h * 0.42)); p.addLine(to: CGPoint(x: w, y: h * 0.32))
                    p.move(to: CGPoint(x: w * 0.55, y: 0)); p.addLine(to: CGPoint(x: w * 0.62, y: h))
                }
                .stroke(Color.white, lineWidth: max(1, w * 0.035))
                // Parque
                Circle().fill(Color(hex: "#9EDCAE")).frame(width: w * 0.22).position(x: w * 0.2, y: h * 0.22)
            }
            .mask(FoldedMask())
            .shadow(color: .black.opacity(0.2), radius: w * 0.03, y: w * 0.02)
        }
    }

    private struct Panel: Shape {
        let index: Int
        func path(in rect: CGRect) -> Path {
            let w = rect.width / 3
            let x0 = rect.minX + CGFloat(index) * w
            let topOffset = index.isMultiple(of: 2) ? 0 : rect.height * 0.06
            let bottomOffset = index.isMultiple(of: 2) ? rect.height * 0.06 : 0
            var p = Path()
            p.move(to: CGPoint(x: x0, y: rect.minY + topOffset))
            p.addLine(to: CGPoint(x: x0 + w, y: rect.minY + (index.isMultiple(of: 2) ? rect.height * 0.06 : 0)))
            p.addLine(to: CGPoint(x: x0 + w, y: rect.maxY - (index.isMultiple(of: 2) ? 0 : rect.height * 0.06)))
            p.addLine(to: CGPoint(x: x0, y: rect.maxY - bottomOffset))
            p.closeSubpath()
            return p
        }
    }

    private struct FoldedMask: View {
        var body: some View {
            ZStack {
                ForEach(0..<3, id: \.self) { Panel(index: $0).fill(.black) }
            }
        }
    }
}

/// Ruta curva del punto de partida al destino.
private struct RouteLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + rect.width * 0.08, y: rect.maxY - rect.height * 0.1))
        p.addCurve(to: CGPoint(x: rect.minX + rect.width * 0.82, y: rect.minY + rect.height * 0.28),
                   control1: CGPoint(x: rect.minX + rect.width * 0.55, y: rect.maxY - rect.height * 0.05),
                   control2: CGPoint(x: rect.minX + rect.width * 0.2, y: rect.minY + rect.height * 0.3))
        return p
    }
}
