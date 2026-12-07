import MapKit
import SwiftUI

// MARK: - Día de hoy

/// Hoja de calendario con el día de hoy (como el icono de Calendario de iOS).
struct TodayTile: View {
    var size: CGFloat = 38

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let locale = GameLanguage.current.locale
            VStack(spacing: -1) {
                Text(timeline.date.formatted(.dateTime.weekday(.abbreviated).locale(locale)).replacingOccurrences(of: ".", with: "").uppercased())
                    .font(.system(size: size * 0.24, weight: .bold))
                    .foregroundStyle(Color(hex: "#FF3B30"))
                Text(timeline.date.formatted(.dateTime.day().locale(locale)))
                    .font(.system(size: size * 0.5, weight: .medium))
                    .foregroundStyle(.black)
            }
            .frame(width: size, height: size)
            .background(.white, in: RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(timeline.date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale))))
        }
    }
}

// MARK: - Detalle de un viaje del historial

/// Ruta de un viaje pasado y botón para volver a ese destino.
struct TripDetailView: View {
    let trip: TripRecord
    let onGo: (SavedPlace) -> Void
    @ObservedObject private var store = MapStore.shared
    @State private var route: MKRoute?
    @State private var loading = true

    private var start: CLLocationCoordinate2D { .init(latitude: trip.startLatitude, longitude: trip.startLongitude) }

    /// El destino que se buscaba; si el viaje no tenía destino, donde terminó.
    private var end: SavedPlace? {
        if let planned = trip.plannedPlace { return planned }
        guard let latitude = trip.endLatitude, let longitude = trip.endLongitude else { return nil }
        return SavedPlace(name: trip.endName ?? String(localized: "Destino"), address: "", coordinate: .init(latitude: latitude, longitude: longitude))
    }

    var body: some View {
        VStack(spacing: 0) {
            Map(initialPosition: .automatic) {
                if let route {
                    MapPolyline(route.polyline).stroke(.white, style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                    MapPolyline(route.polyline).stroke(Color(hex: "#1A3DFF"), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                }
                Marker(trip.startName, systemImage: "circle.fill", coordinate: start).tint(.green)
                if let end {
                    Marker(end.name, systemImage: "flag.checkered", coordinate: end.coordinate).tint(Color(hex: "#F23D5C"))
                }
            }
            .overlay { if loading { ProgressView().controlSize(.large) } }

            VStack(alignment: .leading, spacing: 12) {
                TripRow(trip: trip)
                if trip.arrived == false, trip.plannedPlace != nil, let stoppedAt = trip.endName {
                    Label("Terminaste antes de llegar, en \(stoppedAt).", systemImage: "info.circle")
                        .font(.footnote).foregroundStyle(Color.secondary)
                }
                if let route {
                    Text("Hoy serían \(RouteOptions.duration(route.expectedTravelTime)) y \(store.unit.short(route.distance)) entre esos puntos.")
                        .font(.footnote).foregroundStyle(Color.secondary)
                }
                if let end {
                    Button { onGo(end) } label: {
                        Label("Ir a \(end.name)", systemImage: "car.fill")
                            .font(.headline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Text("Este viaje no guardó su destino.").font(.footnote).foregroundStyle(Color.secondary)
                }
            }
            .padding(16)
        }
        .navigationTitle("Viaje")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        defer { loading = false }
        guard let end else { return }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: start))
        request.destination = end.mapItem
        request.transportType = .automobile
        route = try? await MKDirections(request: request).calculate().routes.first
    }
}

// MARK: - Historial de reportes

/// Mis reportes (también los vencidos) y los activos cerca.
struct ReportHistorySheet: View {
    let open: (MapPin) -> Void
    @ObservedObject private var cloud = LetsGoCloud.shared
    @ObservedObject private var store = MapStore.shared
    @State private var mine = true
    @State private var history: [MapPin] = []
    @State private var loading = true
    @State private var failed = false

    private var pins: [MapPin] {
        mine ? history : cloud.pins.filter { $0.expiresAt > Date() && $0.authorId != cloud.userId }.sorted { $0.createdAt > $1.createdAt }
    }

    var body: some View {
        List {
            Picker("Reportes", selection: $mine) {
                Text("Míos").tag(true)
                Text("Cerca ahora").tag(false)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            if mine, loading {
                ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
            } else if pins.isEmpty {
                ContentUnavailableView(mine && failed ? "No se pudo cargar" : "Sin reportes", systemImage: "clock.arrow.circlepath",
                                       description: Text(mine && failed ? "Revisa tu conexión e inténtalo de nuevo." : "Aquí verás reportes, mensajes y notas de voz."))
                    .listRowBackground(Color.clear)
            }
            ForEach(pins) { pin in
                if pin.expiresAt > Date() {
                    Button { open(pin) } label: { ReportHistoryRow(pin: pin) }
                        .buttonStyle(.plain)
                } else {
                    ReportHistoryRow(pin: pin)
                }
            }
        }
        .navigationTitle("Historial de reportes")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            history = try await cloud.myPins()
            failed = false
        } catch {
            failed = true
        }
        loading = false
    }
}

struct ReportHistoryRow: View {
    let pin: MapPin

    var body: some View {
        HStack(spacing: 12) {
            icon
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(Color.primary).lineLimit(2)
                Text("\(DriverAvatar.emoji(pin.authorAvatar)) \(pin.authorName) · \(pin.createdAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(Color.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if pin.expiresAt > Date() {
                Text("\(pin.minutesLeft) min").font(.caption.weight(.bold)).foregroundStyle(Color(hex: "#1E9E4A"))
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.secondary)
            } else {
                Text("Vencido").font(.caption).foregroundStyle(Color.secondary)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var icon: some View {
        if pin.incident == .help {
            HelpIcon(subtype: pin.subtype, size: 40)
        } else if pin.kind == .incident, let incident = pin.incident {
            ReportIcon(kind: incident, subtype: pin.subtype, size: 40)
        } else {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(color.gradient, in: Circle())
        }
    }

    private var symbol: String {
        switch pin.kind {
        case .incident: pin.incident?.symbol ?? "exclamationmark.triangle.fill"
        case .chat: "text.bubble.fill"
        case .audio: "waveform"
        }
    }

    private var color: Color {
        switch pin.kind {
        case .incident: Color(hex: pin.incident?.colorHex ?? "#FF9F0A")
        case .chat: Color(hex: "#5E5CE6")
        case .audio: Color(hex: "#BF5AF2")
        }
    }

    private var title: String {
        switch pin.kind {
        case .incident: [pin.incident?.title, pin.incident?.subtypeTitle(pin.subtype)].compactMap { $0 }.joined(separator: " · ")
        case .chat: pin.body ?? String(localized: "Mensaje")
        case .audio: String(localized: "Nota de voz")
        }
    }
}
