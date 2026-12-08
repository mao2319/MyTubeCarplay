import Foundation

/// Catálogo de apps configurado por el administrador. Compartido entre iPhone y CarPlay.
@MainActor
final class AppCatalogStore: ObservableObject {
    static let shared = AppCatalogStore()

    @Published private(set) var apps: [LinkedApp] = []

    var enabledApps: [LinkedApp] { apps.filter(\.isEnabled) }

    /// Activas en este iPhone y permitidas en el portal de administración.
    var visibleApps: [LinkedApp] { enabledApps.filter { RemoteConfigStore.shared.isAllowed($0) } }

    private let fileURL: URL

    init(fileURL: URL? = nil) {
        if let fileURL {
            self.fileURL = fileURL
        } else {
            let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("catalog.json")
        }
        load()
    }

    func upsert(_ app: LinkedApp) {
        if let index = apps.firstIndex(where: { $0.id == app.id }) {
            apps[index] = app
        } else {
            var new = app
            new.sortOrder = (apps.map(\.sortOrder).max() ?? -1) + 1
            apps.append(new)
        }
        persist()
    }

    func setEnabled(_ enabled: Bool, for id: UUID) {
        guard let index = apps.firstIndex(where: { $0.id == id }) else { return }
        apps[index].isEnabled = enabled
        persist()
    }

    func delete(at offsets: IndexSet) {
        apps.remove(atOffsets: offsets)
        persist()
    }

    func move(from source: IndexSet, to destination: Int) {
        apps.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    func delete(id: UUID) {
        apps.removeAll { $0.id == id }
        persist()
    }

    enum Direction { case earlier, later }

    /// Mueve una app un lugar entre las apps visibles en el Home (las ocultas no cuentan).
    func move(id: UUID, _ direction: Direction) {
        let visible = apps.filter(\.isEnabled)
        guard let position = visible.firstIndex(where: { $0.id == id }) else { return }
        let target = direction == .earlier ? position - 1 : position + 1
        guard visible.indices.contains(target),
              let from = apps.firstIndex(where: { $0.id == id }),
              let to = apps.firstIndex(where: { $0.id == visible[target].id }) else { return }
        apps.swapAt(from, to)
        persist()
    }

    func canMove(id: UUID, _ direction: Direction) -> Bool {
        let visible = apps.filter(\.isEnabled)
        guard let position = visible.firstIndex(where: { $0.id == id }) else { return false }
        return direction == .earlier ? position > 0 : position < visible.count - 1
    }

    /// Aplica un nuevo orden a las apps visibles; las ocultas conservan su posición.
    func reorderVisible(_ ids: [UUID]) {
        // Solo se reordenan las apps arrastradas; las demás (ocultas) conservan su lugar.
        let wanted = Set(ids)
        let slots = apps.indices.filter { wanted.contains(apps[$0].id) && apps[$0].isEnabled }
        let byID = Dictionary(uniqueKeysWithValues: apps.map { ($0.id, $0) })
        let ordered = ids.compactMap { byID[$0] }.filter(\.isEnabled)
        guard ordered.count == slots.count else { return }
        for (slot, app) in zip(slots, ordered) { apps[slot] = app }
        persist()
    }

    var hiddenApps: [LinkedApp] { apps.filter { !$0.isEnabled } }

    func resetToDefaults() {
        apps = LinkedApp.defaults
        persist()
    }

    /// Agrega una sola vez las apps por defecto nuevas (por dominio) sin tocar las que el usuario ya tiene,
    /// ocultó o eliminó antes de esa versión.
    private func addNewDefaults() {
        let key = "catalog.defaultsVersion.\(fileURL.lastPathComponent)"
        let applied = UserDefaults.standard.integer(forKey: key)
        guard applied < LinkedApp.defaultsVersion else { return }
        // Versión 2: música y video (orden 4–9). Versión 3: Netflix (orden 10).
        let firstNew = applied < 2 ? 4 : (applied < 3 ? 10 : Int.max)
        if firstNew != Int.max {
            let hosts = Set(apps.map { $0.host.lowercased() })
            let newOnes = LinkedApp.defaults.filter { $0.sortOrder >= firstNew && !hosts.contains($0.host.lowercased()) }
            for app in newOnes {
                var copy = app
                copy.sortOrder = apps.count
                apps.append(copy)
            }
            if !newOnes.isEmpty { persist() }
        }
        UserDefaults.standard.set(LinkedApp.defaultsVersion, forKey: key)
    }

    private func load() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([LinkedApp].self, from: data) {
            apps = decoded.sorted { $0.sortOrder < $1.sortOrder }
            addNewDefaults()
        } else {
            apps = LinkedApp.defaults
            persist()
        }
    }

    private func persist() {
        for index in apps.indices { apps[index].sortOrder = index }
        if let data = try? JSONEncoder().encode(apps) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
