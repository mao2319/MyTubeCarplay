import SwiftUI

/// Halo que pulsa sin fin alrededor de un marcador del mapa. El pulso se calcula con el reloj, sin
/// `withAnimation(.repeatForever)`: dentro de una anotación del mapa esa animación también se aplicaba a la
/// posición del marcador, y el vehículo, el aro y el avatar se movían de lado a lado sin parar.
struct PulseHalo: View {
    let color: Color
    let size: CGFloat
    var from: CGFloat = 0.8
    var to: CGFloat = 1.35
    var period: Double = 1.1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            let progress = reduceMotion ? 0.3 : Self.progress(at: context.date, period: period)
            Circle().fill(color)
                .scaleEffect(from + (to - from) * progress)
                .opacity(0.85 * (1 - progress))
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 0…1 en cada ciclo, rápido al comienzo y suave al final.
    static func progress(at date: Date, period: Double) -> CGFloat {
        let t = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
        return CGFloat(1 - (1 - t) * (1 - t))
    }
}
