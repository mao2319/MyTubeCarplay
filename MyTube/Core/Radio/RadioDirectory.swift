import Foundation
import CoreLocation

/// Directorio de estaciones para el lugar actual (por defecto la ubicación del usuario).
@MainActor
final class RadioDirectory: ObservableObject {
    static let shared = RadioDirectory()

    enum Phase: Equatable {
        case idle, locating, loading, loaded
        case failed(String)
    }

    @Published private(set) var place: RadioPlace?
    @Published private(set) var stations: [RadioRanking.Ranked] = []
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var countries: [RadioCountry] = []

    private let client = RadioBrowserClient.shared
    private let settings = AppSettings.shared
    private var loadTask: Task<Void, Never>?

    var isUsingCurrentLocation: Bool { settings.manualRadioPlace == nil }

    /// Carga inicial: lugar manual si el usuario lo eligió; si no, su ubicación.
    func loadIfNeeded() async {
        guard stations.isEmpty, phase != .locating, phase != .loading else { return }
        await reload()
    }

    func reload() async {
        if let manual = settings.manualRadioPlace {
            await load(place: manual)
        } else {
            await useCurrentLocation()
        }
    }

    func useCurrentLocation() async {
        settings.manualRadioPlace = nil
        phase = .locating
        let place = await LocationProvider.shared.currentPlace()
        await load(place: place)
    }

    func choose(_ place: RadioPlace) async {
        settings.manualRadioPlace = place
        await load(place: place)
    }

    func choose(_ country: RadioCountry) async {
        await choose(RadioPlace(city: nil, state: nil, countryCode: country.code, countryName: country.localizedName))
    }

    func loadCountries() async {
        guard countries.isEmpty else { return }
        countries = ((try? await client.countries()) ?? [])
            .sorted { $0.localizedName.localizedCompare($1.localizedName) == .orderedAscending }
    }

    private func load(place: RadioPlace) async {
        self.place = place
        phase = .loading
        let client = self.client
        let code = place.countryCode
        let hasLocation = place.location != nil
        let state = place.state ?? ""

        async let geo: [RadioStation] = hasLocation ? ((try? await client.geoStations(countryCode: code)) ?? []) : []
        async let regional: [RadioStation] = state.isEmpty ? [] : ((try? await client.stations(countryCode: code, state: state)) ?? [])
        async let national: [RadioStation] = (try? await client.topStations(countryCode: code)) ?? []

        let (geoList, regionalList, nationalList) = await (geo, regional, national)
        let merged = RadioRanking.merge(origin: place.location, geo: geoList, regional: regionalList, national: nationalList)
        guard self.place == place else { return } // el usuario cambió de lugar mientras cargaba
        stations = merged
        phase = merged.isEmpty ? .failed(String(localized: "No encontramos estaciones para este lugar")) : .loaded
    }
}
