import MapKit
import SwiftUI

/// Historial de recorridos grabados con la brújula: distancia, duración, velocidad y la ruta en el mapa.
struct CompassTracksView: View {
    @ObservedObject private var store = CompassTrackStore.shared
    @State private var confirmClear = false
    private var unit: DistanceUnit { MapStore.shared.unit }

    var body: some View {
        List {
            if store.tracks.isEmpty {
                ContentUnavailableView("Sin recorridos", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                                       description: Text("En la brújula toca «Grabar recorrido» o di «graba mi recorrido»."))
            } else {
                Section {
                    LabeledContent("Recorridos", value: "\(store.tracks.count)")
                    LabeledContent("Distancia total", value: unit.short(store.tracks.reduce(0) { $0 + $1.distance }))
                }
                Section("Recorridos") {
                    ForEach(store.tracks) { track in
                        NavigationLink { CompassTrackDetail(track: track) } label: { CompassTrackRow(track: track) }
                    }
                    .onDelete { offsets in offsets.map { store.tracks[$0].id }.forEach(store.delete) }
                }
            }
        }
        .navigationTitle("Mis recorridos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !store.tracks.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Borrar todo", role: .destructive) { confirmClear = true }
                }
            }
        }
        .confirmationDialog("¿Borrar todos los recorridos?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Borrar todos", role: .destructive) { withAnimation { store.clear() } }
        } message: {
            Text("Se borran de este iPhone. No se puede deshacer.")
        }
    }
}

struct CompassTrackRow: View {
    let track: CompassTrack
    private var unit: DistanceUnit { MapStore.shared.unit }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(route).font(.subheadline.weight(.semibold)).lineLimit(1)
            HStack(spacing: 12) {
                Label(track.startedAt.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
                Label(unit.short(track.distance), systemImage: "road.lanes")
                Label(Duration.seconds(track.duration).formatted(.time(pattern: .hourMinute)), systemImage: "clock")
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var route: String {
        let from = track.startPlace.split(separator: ",").first.map(String.init) ?? ""
        let to = track.endPlace.split(separator: ",").first.map(String.init) ?? ""
        if from.isEmpty && to.isEmpty { return String(localized: "Recorrido") }
        return from == to || to.isEmpty ? from : "\(from) → \(to)"
    }
}

struct CompassTrackDetail: View {
    let track: CompassTrack
    private var unit: DistanceUnit { MapStore.shared.unit }

    var body: some View {
        List {
            Section {
                Map(initialPosition: .rect(boundingRect)) {
                    MapPolyline(coordinates: track.coordinates).stroke(Color(hex: "#FF9F0A"), lineWidth: 5)
                    if let first = track.coordinates.first {
                        Annotation("", coordinate: first) { Circle().fill(.green).frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 2)) }
                    }
                    if let last = track.coordinates.last {
                        Annotation("", coordinate: last) { Circle().fill(.red).frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 2)) }
                    }
                }
                .frame(height: 280)
                .listRowInsets(EdgeInsets())
            }
            Section {
                LabeledContent("Distancia", value: unit.short(track.distance))
                LabeledContent("Duración", value: Duration.seconds(track.duration).formatted(.time(pattern: .hourMinuteSecond)))
                LabeledContent("Velocidad promedio", value: "\(unit.speed(track.averageSpeed)) \(unit.speedLabel)")
                LabeledContent("Inicio", value: track.startedAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Fin", value: track.endedAt.formatted(date: .omitted, time: .shortened))
                if !track.startPlace.isEmpty { LabeledContent("Desde", value: track.startPlace) }
                if !track.endPlace.isEmpty { LabeledContent("Hasta", value: track.endPlace) }
            }
        }
        .navigationTitle(track.startedAt.formatted(date: .abbreviated, time: .omitted))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Encuadre de toda la ruta con un margen.
    private var boundingRect: MKMapRect {
        let points = track.coordinates.map(MKMapPoint.init)
        guard var rect = points.first.map({ MKMapRect(origin: $0, size: MKMapSize(width: 0, height: 0)) }) else { return .world }
        for point in points.dropFirst() { rect = rect.union(MKMapRect(origin: point, size: MKMapSize(width: 0, height: 0))) }
        let padding = max(rect.size.width, rect.size.height) * 0.25 + 400
        return rect.insetBy(dx: -padding, dy: -padding)
    }
}
