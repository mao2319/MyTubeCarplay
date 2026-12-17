import SwiftUI

/// Relojes del mundo: guarda las zonas horarias que el conductor quiere ver.
@MainActor
final class WorldClockStore: ObservableObject {
    /// Uno solo: el asistente agrega relojes («agrega el reloj de Tokio») y la pantalla los ve.
    static let shared = WorldClockStore()

    @Published var zones: [String] {
        didSet { UserDefaults.standard.set(zones, forKey: key) }
    }
    private let key = "worldclock.zones"

    init() {
        let saved = UserDefaults.standard.stringArray(forKey: key)
        if let saved, !saved.isEmpty {
            zones = saved
        } else {
            // Empieza con la zona del país/ubicación actual.
            zones = [TimeZone.current.identifier]
        }
    }

    func add(_ id: String) { if !zones.contains(id) { zones.append(id) } }
    func remove(at offsets: IndexSet) {
        zones.remove(atOffsets: offsets)
        if zones.isEmpty { zones = [TimeZone.current.identifier] }
    }

    static func cityName(_ id: String) -> String {
        id.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? id
    }
}

struct WorldClockView: View {
    @ObservedObject private var store = WorldClockStore.shared
    @State private var adding = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            List {
                ForEach(store.zones, id: \.self) { id in
                    WorldClockRow(zoneID: id, date: context.date)
                }
                .onDelete { store.remove(at: $0) }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { adding = true } label: { Image(systemName: "plus") }
            }
        }
        .sheet(isPresented: $adding) {
            TimeZonePicker { store.add($0); adding = false }
        }
    }
}

struct WorldClockRow: View {
    let zoneID: String
    let date: Date

    private var tz: TimeZone { TimeZone(identifier: zoneID) ?? .current }

    var body: some View {
        HStack(spacing: 16) {
            AnalogClock(date: date, timeZone: tz).frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(WorldClockStore.cityName(zoneID)).font(.headline)
                Text(dateText).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(timeText).font(.title2.weight(.semibold)).monospacedDigit()
        }
        .padding(.vertical, 4)
    }

    private var timeText: String {
        let f = DateFormatter(); f.timeZone = tz; f.locale = GameLanguage.current.locale; f.dateFormat = "HH:mm"
        return f.string(from: date)
    }
    private var dateText: String {
        let f = DateFormatter(); f.timeZone = tz; f.locale = GameLanguage.current.locale
        f.setLocalizedDateFormatFromTemplate("EEE d MMM")
        return f.string(from: date).capitalized
    }
}

/// Carátula análoga con manecillas que se mueven.
struct AnalogClock: View {
    let date: Date
    var timeZone: TimeZone = .current

    private static func angles(date: Date, timeZone: TimeZone) -> (hour: Double, minute: Double, second: Double) {
        var cal = Calendar.current
        cal.timeZone = timeZone
        let h = Double(cal.component(.hour, from: date) % 12)
        let m = Double(cal.component(.minute, from: date))
        let s = Double(cal.component(.second, from: date))
        return ((h + m / 60) / 12 * 360, (m + s / 60) / 60 * 360, s / 60 * 360)
    }

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let a = Self.angles(date: date, timeZone: timeZone)
            let hourAngle = a.hour
            let minuteAngle = a.minute
            let secondAngle = a.second
            ZStack {
                Circle().fill(Color(.secondarySystemGroupedBackground))
                Circle().strokeBorder(Color.primary.opacity(0.25), lineWidth: size * 0.03)
                ForEach(0..<12) { i in
                    Capsule().fill(Color.primary.opacity(0.35))
                        .frame(width: size * 0.02, height: size * 0.07)
                        .offset(y: -size * 0.42)
                        .rotationEffect(.degrees(Double(i) / 12 * 360))
                }
                hand(length: size * 0.26, width: size * 0.045, color: .primary, angle: hourAngle)
                hand(length: size * 0.36, width: size * 0.03, color: .primary, angle: minuteAngle)
                hand(length: size * 0.40, width: size * 0.012, color: Color(hex: "#FF9F0A"), angle: secondAngle)
                Circle().fill(Color(hex: "#FF9F0A")).frame(width: size * 0.06, height: size * 0.06)
            }
            .frame(width: size, height: size)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func hand(length: CGFloat, width: CGFloat, color: Color, angle: Double) -> some View {
        Capsule().fill(color)
            .frame(width: width, height: length)
            .offset(y: -length / 2)
            .rotationEffect(.degrees(angle))
    }
}

/// Elige una zona horaria de una lista de ciudades conocidas.
struct TimeZonePicker: View {
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var ids: [String] {
        let all = TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") }
        guard !query.isEmpty else { return all }
        let q = GameText.normalize(query)
        return all.filter { GameText.normalize($0).contains(q) }
    }

    var body: some View {
        NavigationStack {
            List(ids, id: \.self) { id in
                Button { onPick(id) } label: {
                    HStack {
                        Text(WorldClockStore.cityName(id))
                        Spacer()
                        Text(id.split(separator: "/").first.map(String.init) ?? "").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .foregroundStyle(.primary)
            }
            .searchable(text: $query, prompt: Text("Buscar ciudad"))
            .navigationTitle("Agregar ciudad")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Cerrar") { dismiss() } } }
        }
    }
}
