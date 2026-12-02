import Foundation

/// Catálogo de apps configurado por el administrador. Compartido entre iPhone y CarPlay.
@MainActor
final class AppCatalogStore: ObservableObject {
    static let shared = AppCatalogStore()

    @Published private(set) var apps: [LinkedApp] = []

    var enabledApps: [LinkedApp] { apps.filter(\.isEnabled) }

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

    func resetToDefaults() {
        apps = LinkedApp.defaults
        persist()
    }

    private func load() {
        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([LinkedApp].self, from: data) {
            apps = decoded.sorted { $0.sortOrder < $1.sortOrder }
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
