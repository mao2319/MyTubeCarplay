import MapKit
import SwiftUI

/// Mapa del Radioteléfono (compacto o expandido). Usa MapKit, el mismo proveedor de Let's Go Maps.
/// Tres marcadores que no se confunden: mi ubicación (punto azul), conductores que comparten
/// ubicación (avatar + apodo) y reportes de voz (icono de la categoría, fijo donde se habló).
struct RadioMap: View {
    @ObservedObject var radio: WalkieTalkieStore
    let expanded: Bool
    @Binding var selected: VoiceReport?
    @Binding var position: MapCameraPosition
    @State private var span: Double = 0.08
    @ObservedObject private var rooms = RadioRoomsStore.shared

    /// Sala privada: los miembros con su última ubicación, estén donde estén en el país.
    private var members: [RoomMember] { rooms.others(in: radio.room) }

    var body: some View {
        Map(position: $position, interactionModes: expanded ? .all : []) {
            UserAnnotation()
            ForEach(members) { member in
                Annotation("", coordinate: member.coordinate!, anchor: .bottom) {
                    RoomMemberMarker(member: member, compact: !expanded)
                        .onTapGesture { rooms.selectedMember = member }
                }
            }
            // En la sala privada, quien ya sale como miembro no se dibuja dos veces.
            ForEach(radio.visibleDrivers.filter { driver in
                !driver.isMe && driver.sharesLocation && driver.coordinate != nil && !members.contains { $0.driverId == driver.id }
            }) { driver in
                Annotation("", coordinate: driver.coordinate!, anchor: .bottom) {
                    DriverLocationMarker(driver: driver, talking: radio.speakerId == driver.id, compact: !expanded)
                }
            }
            ForEach(clusters) { cluster in
                Annotation("", coordinate: cluster.coordinate, anchor: .bottom) {
                    if cluster.reports.count == 1, let report = cluster.reports.first {
                        VoiceReportMarker(report: report, size: expanded ? 40 : 30)
                            .onTapGesture { selected = report }
                    } else {
                        ReportClusterMarker(count: cluster.reports.count)
                            .onTapGesture { zoom(to: cluster) }
                    }
                }
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: true))
        .environment(\.colorScheme, .dark)
        .mapControls { MapCompass() }
        .onMapCameraChange(frequency: .onEnd) { context in span = context.region.span.latitudeDelta }
    }

    // MARK: - Agrupación

    struct Cluster: Identifiable {
        let id: String
        let coordinate: CLLocationCoordinate2D
        let reports: [VoiceReport]
    }

    /// Reportes cercanos en pantalla se agrupan en una burbuja con el número.
    private var clusters: [Cluster] {
        let cell = max(span / 7, 0.0004)
        var groups: [String: [VoiceReport]] = [:]
        for report in radio.visibleReports {
            guard let c = report.coordinate else { continue }
            let key = "\(Int((c.latitude / cell).rounded(.down))):\(Int((c.longitude / cell).rounded(.down)))"
            groups[key, default: []].append(report)
        }
        return groups.map { key, reports in
            let lat = reports.compactMap(\.coordinate?.latitude).reduce(0, +) / Double(reports.count)
            let lng = reports.compactMap(\.coordinate?.longitude).reduce(0, +) / Double(reports.count)
            return Cluster(id: key + "-\(reports.count)", coordinate: .init(latitude: lat, longitude: lng), reports: reports)
        }
    }

    private func zoom(to cluster: Cluster) {
        let coords = cluster.reports.compactMap(\.coordinate)
        guard let first = coords.first else { return }
        var rect = MKMapRect(origin: MKMapPoint(first), size: .init(width: 1, height: 1))
        for c in coords.dropFirst() { rect = rect.union(MKMapRect(origin: MKMapPoint(c), size: .init(width: 1, height: 1))) }
        withAnimation(.easeInOut(duration: 0.5)) { position = .rect(rect.insetBy(dx: -max(rect.width, 800) * 0.8, dy: -max(rect.height, 800) * 0.8)) }
    }
}

// MARK: - Marcadores

struct DriverLocationMarker: View {
    let driver: RadioDriver
    let talking: Bool
    var compact = false

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                Circle().fill(RadioPalette.slate).frame(width: compact ? 30 : 40, height: compact ? 30 : 40)
                    .overlay(Circle().strokeBorder(talking ? RadioPalette.green : .white.opacity(0.85), lineWidth: talking ? 3 : 2))
                    .shadow(color: talking ? RadioPalette.green.opacity(0.8) : .black.opacity(0.35), radius: talking ? 8 : 3, y: 2)
                DriverAvatarView(avatar: driver.avatar, size: compact ? 22 : 30)
            }
            if !compact {
                Text(driver.alias)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(RadioPalette.graphite.opacity(0.85), in: Capsule())
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(talking ? "\(driver.alias), hablando" : driver.alias))
    }
}

struct VoiceReportMarker: View {
    let report: VoiceReport
    var size: CGFloat = 40

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
                    .fill(.white)
                    .frame(width: size, height: size)
                    .overlay(RoundedRectangle(cornerRadius: size * 0.32, style: .continuous).strokeBorder(report.category.color, lineWidth: 3))
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                Image(report.category.imageName).resizable().scaledToFit().frame(width: size * 0.72, height: size * 0.72)
            }
            Triangle().fill(report.category.color).frame(width: 12, height: 7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(report.category.title), \(report.alias), \(report.date.radioAgo)"))
        .accessibilityAddTraits(.isButton)
    }
}

struct ReportClusterMarker: View {
    let count: Int

    var body: some View {
        Text("\(count)")
            .font(.system(size: 15, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: 40, height: 40)
            .background(RadioPalette.orange.gradient, in: Circle())
            .overlay(Circle().strokeBorder(.white, lineWidth: 3))
            .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
            .accessibilityLabel(Text("\(count) reportes"))
            .accessibilityAddTraits(.isButton)
    }
}

private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: .init(x: rect.minX, y: rect.minY))
            p.addLine(to: .init(x: rect.maxX, y: rect.minY))
            p.addLine(to: .init(x: rect.midX, y: rect.maxY))
            p.closeSubpath()
        }
    }
}

// MARK: - Filtros

struct MapFilters: View {
    @ObservedObject var radio: WalkieTalkieStore

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(VoiceReportCategory.allCases) { category in
                    let on = !radio.hiddenCategories.contains(category)
                    Button { radio.toggle(category) } label: {
                        HStack(spacing: 6) {
                            Image(category.imageName).resizable().scaledToFit().frame(width: 20, height: 20)
                                .opacity(on ? 1 : 0.4)
                            Text(category.title).font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(on ? .white : RadioPalette.muted)
                        .padding(.horizontal, 12)
                        .frame(height: 38)
                        .background(on ? category.color.opacity(0.32) : RadioPalette.slate.opacity(0.9), in: Capsule())
                        .overlay(Capsule().strokeBorder(on ? category.color : .white.opacity(0.15), lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}
