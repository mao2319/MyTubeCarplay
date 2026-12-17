import Foundation
import MapKit

/// Búsqueda de destino tipo Waze: mientras se escribe sugiere direcciones, lugares y negocios cercanos
/// (autocompletado de Apple Maps, centrado en la ubicación), además de Hogar, favoritos y destinos recientes.
@MainActor
final class DestinationSearch: NSObject, ObservableObject, MKLocalSearchCompleterDelegate {
    struct Suggestion: Identifiable, Hashable {
        let id: String
        let title: String
        let subtitle: String
        fileprivate let completion: MKLocalSearchCompletion
    }

    @Published var query = "" { didSet { update() } }
    @Published private(set) var suggestions: [Suggestion] = []
    @Published private(set) var recentSearches: [String]
    @Published private(set) var resolving = false

    private let completer = MKLocalSearchCompleter()
    private static let recentsKey = "map.recentSearches"

    override init() {
        recentSearches = UserDefaults.standard.stringArray(forKey: Self.recentsKey) ?? []
        super.init()
        completer.delegate = self
        completer.resultTypes = [.address, .pointOfInterest, .query]
    }

    private func update() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else {
            suggestions = []
            completer.cancel()
            return
        }
        // Primero lo cercano (unos 50 km alrededor); Apple Maps ordena por relevancia y distancia.
        if let here = NavigationEngine.shared.location?.coordinate {
            completer.region = MKCoordinateRegion(center: here, latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        }
        completer.queryFragment = text
    }

    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        let results = completer.results.prefix(8).map {
            Suggestion(id: "\($0.title)|\($0.subtitle)", title: $0.title, subtitle: $0.subtitle, completion: $0)
        }
        Task { @MainActor in self.suggestions = Array(results) }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        Task { @MainActor in self.suggestions = [] }
    }

    /// El lugar exacto de una sugerencia (para navegar).
    func resolve(_ suggestion: Suggestion) async -> MKMapItem? {
        resolving = true
        defer { resolving = false }
        let search = MKLocalSearch(request: MKLocalSearch.Request(completion: suggestion.completion))
        let item = try? await search.start().mapItems.first
        if item != nil { remember(suggestion.title) }
        return item
    }

    // MARK: - Locales: Hogar, favoritos y recientes que coinciden

    /// Hogar, favoritos y destinos recientes que coinciden con lo escrito (o todos, sin texto).
    func localMatches(store: MapStore) -> [SavedPlace] {
        let text = GameText.normalize(query)
        var places: [SavedPlace] = []
        if let home = store.home { places.append(home) }
        places += store.favorites
        places += Self.recentDestinations(store.trips)
        var seen = Set<String>()
        return places.filter { place in
            let key = GameText.normalize(place.name)
            guard seen.insert(key).inserted else { return false }
            return text.isEmpty || key.contains(text) || GameText.normalize(place.address).contains(text)
        }
        .prefix(text.isEmpty ? 6 : 4)
        .map { $0 }
    }

    static func recentDestinations(_ trips: [TripRecord]) -> [SavedPlace] {
        var seen = Set<String>()
        return trips.compactMap(\.plannedPlace).filter { seen.insert(GameText.normalize($0.name)).inserted }.prefix(5).map { $0 }
    }

    func remember(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        recentSearches.removeAll { GameText.normalize($0) == GameText.normalize(clean) }
        recentSearches.insert(clean, at: 0)
        recentSearches = Array(recentSearches.prefix(8))
        UserDefaults.standard.set(recentSearches, forKey: Self.recentsKey)
    }

    func clearRecentSearches() {
        recentSearches = []
        UserDefaults.standard.removeObject(forKey: Self.recentsKey)
    }
}
