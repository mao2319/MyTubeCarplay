import CryptoKit
import Foundation

/// Actualiza la base de conocimiento de los juegos desde el portal de administración
/// (capitalgames.vercel.app/admin) sin publicar una nueva versión de la app.
///
/// Contrato (ver docs/KNOWLEDGE_API.md):
///   GET {base}/manifest.json →
///   { "schema": 1, "files": { "trivia": { "version": 4, "url": "https://…/trivia.json", "sha256": "…" }, … } }
///
/// - Solo descarga archivos con versión mayor a la guardada.
/// - Verifica el SHA-256 (si viene) y que el JSON decodifique con el formato esperado antes de usarlo.
/// - Guarda en Application Support/Knowledge; si algo falla, se siguen usando los archivos incluidos en la app.
/// - Son solo datos (preguntas, palabras, personajes): no se descarga código.
@MainActor
final class KnowledgeSync: ObservableObject {
    static let shared = KnowledgeSync()

    /// URL base del portal. Se puede cambiar con la clave `KnowledgeBaseURL` del Info.plist.
    nonisolated static var baseURL: URL {
        if let custom = Bundle.main.object(forInfoDictionaryKey: "KnowledgeBaseURL") as? String,
           let url = URL(string: custom), !custom.isEmpty {
            return url
        }
        return URL(string: "https://capitalgames.vercel.app/api/letsgo/knowledge")!
    }

    nonisolated static let files = ["trivia", "millionaire", "hangman", "genie", "animals", "films", "ispy", "jokes", "audiobooks", "tolls", "picoyplaca"]
    nonisolated static let interval: TimeInterval = 12 * 3600

    @Published private(set) var lastSync: Date?
    @Published private(set) var isSyncing = false
    @Published private(set) var lastError: String?

    private let defaults = UserDefaults.standard
    private let lastSyncKey = "knowledge.lastSync"

    private init() {
        lastSync = defaults.object(forKey: lastSyncKey) as? Date
    }

    nonisolated static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Knowledge", isDirectory: true)
    }

    nonisolated static func localURL(_ name: String) -> URL { directory.appendingPathComponent("\(name).json") }

    /// Versión guardada de cada archivo descargado.
    nonisolated static func cachedVersion(_ name: String) -> Int {
        UserDefaults.standard.integer(forKey: "knowledge.version.\(name)")
    }

    /// Sincroniza si pasaron más de 12 horas (o siempre con `force`).
    func syncIfNeeded(force: Bool = false) async {
        if !force, let lastSync, Date().timeIntervalSince(lastSync) < Self.interval { return }
        await sync()
    }

    func sync() async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let manifestURL = Self.baseURL.appendingPathComponent("manifest.json")
            let (data, response) = try await URLSession.shared.data(from: manifestURL)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            let manifest = try JSONDecoder().decode(Manifest.self, from: data)
            try FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)

            for (name, entry) in manifest.files where Self.files.contains(name) && entry.version > Self.cachedVersion(name) {
                guard let url = URL(string: entry.url, relativeTo: Self.baseURL) else { continue }
                let (fileData, fileResponse) = try await URLSession.shared.data(from: url)
                guard (fileResponse as? HTTPURLResponse)?.statusCode == 200 else { continue }
                if let expected = entry.sha256?.lowercased(), Self.sha256(fileData) != expected { continue }
                guard KnowledgeBase.validates(name, data: fileData) else { continue }
                try fileData.write(to: Self.localURL(name), options: .atomic)
                defaults.set(entry.version, forKey: "knowledge.version.\(name)")
            }
            lastSync = Date()
            defaults.set(lastSync, forKey: lastSyncKey)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Borra lo descargado y vuelve a los archivos incluidos en la app.
    func reset() {
        try? FileManager.default.removeItem(at: Self.directory)
        for name in Self.files { defaults.removeObject(forKey: "knowledge.version.\(name)") }
        defaults.removeObject(forKey: lastSyncKey)
        lastSync = nil
    }

    nonisolated static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    struct Manifest: Decodable {
        struct Entry: Decodable {
            let version: Int
            let url: String
            let sha256: String?
        }
        let schema: Int
        let files: [String: Entry]
    }
}
