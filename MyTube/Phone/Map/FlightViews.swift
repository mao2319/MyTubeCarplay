import SwiftUI

/// Avión en el mapa: ícono rotado según el rumbo (relativo a cómo está girado el mapa).
struct FlightMarker: View {
    let flight: SimFlight
    let cameraHeading: Double

    private var tint: Color {
        switch flight.phase {
        case .enroute: Color(hex: "#1A5CFF")
        case .approaching: Color(hex: "#FF9F0A")
        case .landing: Color(hex: "#34C759")
        }
    }

    var body: some View {
        Image(systemName: "airplane")
            .font(.system(size: flight.phase == .enroute ? 20 : 22, weight: .bold))
            .foregroundStyle(.white)
            .padding(6)
            .background(tint.gradient, in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
            // El SF Symbol "airplane" apunta al noreste (~45°): se corrige para que la punta vaya al rumbo.
            .rotationEffect(.degrees(flight.heading - 45 - cameraHeading))
            .contentShape(Circle())
            .accessibilityLabel(Text("\(flight.airline) \(flight.callsign)"))
    }
}

/// Detalle de un vuelo al tocarlo (datos simulados por ahora).
struct FlightDetailSheet: View {
    let flight: SimFlight
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "airplane.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(.white, Color(hex: "#1A5CFF"))
                VStack(alignment: .leading, spacing: 2) {
                    Text(flight.callsign).font(.title2.weight(.bold))
                    Text(flight.airline).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                statusBadge
            }
            .padding(.bottom, 18)

            // Ruta origen → destino.
            HStack {
                routeEnd(flight.origin, caption: String(localized: "Origen"))
                Spacer()
                Image(systemName: "airplane")
                    .foregroundStyle(.secondary)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(.secondary.opacity(0.4)).frame(height: 1).offset(y: 6)
                    }
                    .frame(maxWidth: .infinity)
                Spacer()
                routeEnd(flight.destination, caption: String(localized: "Destino"), trailing: true)
            }
            .padding(.vertical, 6)

            Divider().padding(.vertical, 14)

            HStack(spacing: 0) {
                metric(String(localized: "Altitud"), "\(Int(flight.altitudeFt).formatted()) ft")
                metric(String(localized: "Velocidad"), "\(Int(flight.speedKt)) kt")
                metric(String(localized: "Avión"), flight.aircraft)
            }

            Spacer(minLength: 10)
            Text("Datos simulados · pronto con vuelos reales")
                .font(.caption).foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(22)
    }

    private var statusBadge: some View {
        Text(flight.statusText)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color(hex: "#34C759").opacity(0.18), in: Capsule())
            .foregroundStyle(Color(hex: "#1F8A4C"))
    }

    private func routeEnd(_ city: String, caption: String, trailing: Bool = false) -> some View {
        VStack(alignment: trailing ? .trailing : .leading, spacing: 2) {
            Text(city).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            Text(caption).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(spacing: 3) {
            Text(value).font(.headline).minimumScaleFactor(0.7).lineLimit(1)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
