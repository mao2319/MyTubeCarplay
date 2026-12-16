import MapKit
import UIKit
import SwiftUI

// MARK: - Opciones de ruta

/// Tarjeta para comparar rutas: tiempo, llegada, distancia y peajes.
struct RouteOptionsCard: View {
    @ObservedObject var engine: NavigationEngine
    @ObservedObject private var store = MapStore.shared
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            TravelModePicker(engine: engine)
            HStack {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Color.secondary)
                        .frame(width: 32, height: 32)
                        .background(Color.secondary.opacity(0.15), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Cerrar"))
                Text("Elige tu ruta").font(.headline)
                Spacer()
                Button { Task { await engine.cancelRoute() } } label: { Text("Cancelar").font(.subheadline.weight(.semibold)) }
                    .buttonStyle(.bordered)
                Button(action: onClose) {
                    Text("Ir")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 22)
                        .frame(height: 40)
                        .background(Color(hex: "#1A5CFF"), in: Capsule())
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(engine.routeOptions.enumerated()), id: \.element.id) { index, option in
                        Button { engine.selectOption(option.id) } label: { tile(index, option) }
                            .buttonStyle(PressableStyle())
                    }
                }
                .padding(2)
            }
        }
        .foregroundStyle(Color.primary)
        .padding(14)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func tile(_ index: Int, _ option: RouteOption) -> some View {
        let selected = option.id == engine.selectedOption
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("\(index + 1)")
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(selected ? Color(hex: "#1A5CFF") : Color.secondary, in: Circle())
                Text(label(index, option)).font(.caption.weight(.semibold)).foregroundStyle(Color.secondary).lineLimit(1)
            }
            Text(RouteOptions.duration(option.time)).font(.title3.weight(.heavy)).monospacedDigit()
            Text("\(store.unit.short(option.distance)) · \(Date().addingTimeInterval(option.time).formatted(date: .omitted, time: .shortened))")
                .font(.caption).monospacedDigit().lineLimit(1)
            Text(tolls(option)).font(.caption.weight(.semibold)).lineLimit(1)
                .foregroundStyle(option.isTollFree ? Color(hex: "#1E9E4A") : Color.primary)
            // Siempre ocupa su línea, para que todas las tarjetas midan lo mismo.
            Label("Zona poco segura", systemImage: "exclamationmark.shield.fill")
                .font(.caption.weight(.semibold)).lineLimit(1)
                .foregroundStyle(Color(hex: "#FF3B30"))
                .opacity(option.crossesUnsafeZone ? 1 : 0)
                .accessibilityHidden(!option.crossesUnsafeZone)
        }
        .padding(12)
        .frame(width: 168, alignment: .leading)
        .background(Color.secondary.opacity(selected ? 0.22 : 0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(selected ? Color(hex: "#1A5CFF") : .clear, lineWidth: 2.5))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private func label(_ index: Int, _ option: RouteOption) -> String {
        if option.id == engine.routeOptions.min(by: { $0.time < $1.time })?.id { return String(localized: "Más rápida") }
        // Primera, sin ser la más rápida: es la que evita las zonas poco seguras.
        if index == 0, !option.crossesUnsafeZone { return String(localized: "Más segura") }
        if option.isTollFree { return String(localized: "Sin peajes") }
        return option.route.name.isEmpty ? String(localized: "Alternativa") : option.route.name
    }

    private func tolls(_ option: RouteOption) -> String {
        if option.hasUnknownTolls { return String(localized: "Con peajes") }
        if option.tolls.isEmpty { return String(localized: "Sin peajes") }
        let count = option.tolls.count == 1 ? String(localized: "1 peaje") : String(localized: "\(option.tolls.count) peajes")
        return option.tollTotal > 0 ? "\(count) · \(TollBook.format(option.tollTotal))" : count
    }
}

// MARK: - Lluvia

/// Gotas sutiles mientras llueve donde está el conductor. No tapa el mapa ni recibe toques.
struct RainOverlay: View {
    let intensity: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation(minimumInterval: 1 / 24)) { timeline in
                Canvas { context, size in
                    draw(context, size, timeline.date.timeIntervalSinceReferenceDate)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .ignoresSafeArea()
        }
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, _ time: Double) {
        let count = Int(18 + 34 * intensity)
        for i in 0..<count {
            // Valores fijos por gota para que no parpadeen.
            let seed = Double(i)
            let x0 = fract(seed * 0.618_034) * size.width
            let speed = 0.45 + fract(seed * 0.731) * 0.4
            let progress = fract(time * speed + seed * 0.371)
            let y = progress * (size.height + 60) - 30
            let x = x0 - progress * 18
            let length = 10 + fract(seed * 0.913) * 10
            var path = Path()
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x - length * 0.12, y: y + length))
            let opacity = 0.16 + fract(seed * 0.457) * 0.2
            context.stroke(path, with: .color(Color(hex: "#7FB8FF").opacity(opacity)), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
        }
    }

    private func fract(_ value: Double) -> Double { value - value.rounded(.down) }
}

/// Clima actual junto a la palabra clave.
struct WeatherChip: View {
    let report: WeatherReport

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: WeatherReport.symbol(report.code)).symbolRenderingMode(.multicolor)
            Text("\(Int(report.temperature.rounded()))°").monospacedDigit()
        }
        .font(.subheadline.weight(.bold))
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 10)
        .frame(height: 36)
        .liquidGlass(in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(report.place), \(Int(report.temperature.rounded()))°, \(WeatherReport.description(report.code, GameLanguage.current))"))
    }
}

// MARK: - Deslizar a la izquierda para quitar un aviso

private struct SwipeToDismiss: ViewModifier {
    let action: () -> Void
    @State private var offset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .opacity(1 + Double(offset) / 300)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 12)
                    .onChanged { value in offset = min(0, value.translation.width) }
                    .onEnded { value in
                        if value.translation.width < -80 || value.predictedEndTranslation.width < -200 {
                            withAnimation(.easeOut(duration: 0.2)) { offset = -500 }
                            Task {
                                try? await Task.sleep(for: .milliseconds(200))
                                action()
                                offset = 0
                            }
                        } else {
                            withAnimation(.spring(duration: 0.3)) { offset = 0 }
                        }
                    }
            )
            .accessibilityAction(named: Text("Quitar aviso"), action)
    }
}

extension View {
    func swipeToDismiss(_ action: @escaping () -> Void) -> some View { modifier(SwipeToDismiss(action: action)) }
}

// MARK: - Botones con texto

/// Opción del contenedor derecho: icono y texto corto.
struct MapLabeledButton<Icon: View>: View {
    let title: LocalizedStringKey
    let action: () -> Void
    @ViewBuilder let icon: Icon

    var body: some View {
        Button(action: action) { MapButtonLabel(title: title) { icon } }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(Text(title))
    }
}

struct MapButtonLabel<Icon: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let icon: Icon

    var body: some View {
        VStack(spacing: 1) {
            icon.frame(height: 30)
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(width: 64, height: 58)
        .contentShape(Rectangle())
    }
}

/// Icono 3D de cada tipo de reporte (Fluent Emoji 3D o propio).
struct ReportIcon: View {
    let kind: IncidentKind
    /// Opción del reporte (hueco, obras…): cada una tiene su icono; si no, el del tipo.
    var subtype: String? = nil
    var size: CGFloat = 34

    static func imageName(_ kind: IncidentKind, _ subtype: String?) -> String {
        if let subtype {
            // Ayuda en la vía y SOS comparten los iconos de ayuda (llanta, gasolina, batería…).
            if kind == .roadside || kind == .help, UIImage(named: "help-\(subtype)") != nil { return "help-\(subtype)" }
            if UIImage(named: "sub-\(kind.rawValue)-\(subtype)") != nil { return "sub-\(kind.rawValue)-\(subtype)" }
        }
        return "report-\(kind.rawValue)"
    }

    var body: some View {
        Image(Self.imageName(kind, subtype))
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Icono 3D de cada tipo de ayuda (Microsoft Fluent Emoji, MIT).
struct HelpIcon: View {
    /// nil = SOS.
    var subtype: String?
    var size: CGFloat = 30

    var body: some View {
        Image("help-\(subtype ?? "sos")")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
