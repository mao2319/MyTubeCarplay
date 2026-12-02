import Foundation

/// Cliente del API abierto de Radio Browser (datos de dominio público, sin API key).
/// Docs: https://api.radio-browser.info
actor RadioBrowserClient {
    static let shared = RadioBrowserClient()

    private let session: URLSession
    private var baseURL: URL?
    private static let fallbackHosts = ["de1.api.radio-browser.info", "fi1.api.radio-browser.info", "at1.api.radio-browser.info"]

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.httpAdditionalHeaders = ["User-Agent": "MyTube/0.1 (iOS)"]
        session = URLSession(configuration: config)
    }

    // MARK: - Consultas

    /// Estaciones de un país con coordenadas (para ordenar por distancia del lado del cliente).
    func geoStations(countryCode: String, limit: Int = 500) async throws -> [RadioStation] {
        try await search([
            URLQueryItem(name: "countrycode", value: countryCode),
            URLQueryItem(name: "has_geo_info", value: "true"),
        ], limit: limit)
    }

    /// Estaciones de un estado/departamento/provincia.
    func stations(countryCode: String, state: String, limit: Int = 150) async throws -> [RadioStation] {
        try await search([
            URLQueryItem(name: "countrycode", value: countryCode),
            URLQueryItem(name: "state", value: state),
        ], limit: limit)
    }

    /// Las más escuchadas de un país.
    func topStations(countryCode: String, limit: Int = 100) async throws -> [RadioStation] {
        try await search([URLQueryItem(name: "countrycode", value: countryCode)], limit: limit)
    }

    func search(name: String, countryCode: String? = nil, limit: Int = 60) async throws -> [RadioStation] {
        var items = [URLQueryItem(name: "name", value: name)]
        if let countryCode { items.append(URLQueryItem(name: "countrycode", value: countryCode)) }
        return try await search(items, limit: limit)
    }

    func countries() async throws -> [RadioCountry] {
        let url = try await endpoint("json/countries", query: [
            URLQueryItem(name: "order", value: "stationcount"),
            URLQueryItem(name: "reverse", value: "true"),
            URLQueryItem(name: "hidebroken", value: "true"),
        ])
        let countries: [RadioCountry] = try await get(url)
        return countries.filter { $0.code.count == 2 && $0.stationCount > 0 }
    }

    /// Reporta el clic al directorio (ayuda a su ranking de popularidad, como pide su documentación).
    func countClick(_ station: RadioStation) async {
        guard let url = try? await endpoint("json/url/\(station.stationUUID)", query: []) else { return }
        _ = try? await session.data(from: url)
    }

    // MARK: - Infraestructura

    private func search(_ items: [URLQueryItem], limit: Int) async throws -> [RadioStation] {
        let url = try await endpoint("json/stations/search", query: items + [
            URLQueryItem(name: "hidebroken", value: "true"),
            URLQueryItem(name: "order", value: "clickcount"),
            URLQueryItem(name: "reverse", value: "true"),
            URLQueryItem(name: "limit", value: String(limit)),
        ])
        let stations: [RadioStation] = try await get(url)
        return stations.filter { $0.streamURL != nil && !$0.name.isEmpty }
    }

    private func endpoint(_ path: String, query: [URLQueryItem]) async throws -> URL {
        let base = await resolveBaseURL()
        var components = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        components?.queryItems = query.isEmpty ? nil : query
        guard let url = components?.url else { throw URLError(.badURL) }
        return url
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw URLError(.badServerResponse)
            }
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            baseURL = nil // probar otro espejo la próxima vez
            throw error
        }
    }

    /// El API recomienda descubrir los espejos disponibles y elegir uno al azar.
    private func resolveBaseURL() async -> URL {
        if let baseURL { return baseURL }
        struct Server: Decodable { let name: String }
        var host = Self.fallbackHosts.randomElement()!
        if let url = URL(string: "https://all.api.radio-browser.info/json/servers"),
           let result = try? await session.data(from: url),
           let servers = try? JSONDecoder().decode([Server].self, from: result.0),
           let pick = servers.map(\.name).randomElement() {
            host = pick
        }
        let url = URL(string: "https://\(host)")!
        baseURL = url
        return url
    }
}
