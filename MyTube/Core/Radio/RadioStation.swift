import Foundation
import CoreLocation

/// Estación del directorio abierto Radio Browser (https://www.radio-browser.info).
struct RadioStation: Identifiable, Codable, Hashable, Sendable {
    let stationUUID: String
    let name: String
    let url: String?
    let urlResolved: String?
    let favicon: String?
    let tags: String?
    let country: String?
    let countryCode: String?
    let state: String?
    let language: String?
    let codec: String?
    let bitrate: Int?
    let geoLat: Double?
    let geoLong: Double?
    let clickCount: Int?
    let lastCheckOK: Int?

    var id: String { stationUUID }

    enum CodingKeys: String, CodingKey {
        case stationUUID = "stationuuid"
        case name, url
        case urlResolved = "url_resolved"
        case favicon, tags, country
        case countryCode = "countrycode"
        case state, language, codec, bitrate
        case geoLat = "geo_lat"
        case geoLong = "geo_long"
        case clickCount = "clickcount"
        case lastCheckOK = "lastcheckok"
    }

    init(stationUUID: String, name: String, url: String?, urlResolved: String? = nil, favicon: String? = nil,
         tags: String? = nil, country: String? = nil, countryCode: String? = nil, state: String? = nil,
         language: String? = nil, codec: String? = nil, bitrate: Int? = nil, geoLat: Double? = nil,
         geoLong: Double? = nil, clickCount: Int? = nil, lastCheckOK: Int? = 1) {
        self.stationUUID = stationUUID; self.name = name; self.url = url; self.urlResolved = urlResolved
        self.favicon = favicon; self.tags = tags; self.country = country; self.countryCode = countryCode
        self.state = state; self.language = language; self.codec = codec; self.bitrate = bitrate
        self.geoLat = geoLat; self.geoLong = geoLong; self.clickCount = clickCount; self.lastCheckOK = lastCheckOK
    }

    /// Decodificación tolerante: el API a veces devuelve tipos inconsistentes.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        stationUUID = try c.decode(String.self, forKey: .stationUUID)
        name = (try? c.decode(String.self, forKey: .name))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        url = try? c.decodeIfPresent(String.self, forKey: .url)
        urlResolved = try? c.decodeIfPresent(String.self, forKey: .urlResolved)
        favicon = try? c.decodeIfPresent(String.self, forKey: .favicon)
        tags = try? c.decodeIfPresent(String.self, forKey: .tags)
        country = try? c.decodeIfPresent(String.self, forKey: .country)
        countryCode = try? c.decodeIfPresent(String.self, forKey: .countryCode)
        state = try? c.decodeIfPresent(String.self, forKey: .state)
        language = try? c.decodeIfPresent(String.self, forKey: .language)
        codec = try? c.decodeIfPresent(String.self, forKey: .codec)
        bitrate = try? c.decodeIfPresent(Int.self, forKey: .bitrate)
        geoLat = try? c.decodeIfPresent(Double.self, forKey: .geoLat)
        geoLong = try? c.decodeIfPresent(Double.self, forKey: .geoLong)
        clickCount = try? c.decodeIfPresent(Int.self, forKey: .clickCount)
        lastCheckOK = try? c.decodeIfPresent(Int.self, forKey: .lastCheckOK)
    }

    var streamURL: URL? {
        if let urlResolved, !urlResolved.isEmpty, let resolved = URL(string: urlResolved) { return resolved }
        return url.flatMap(URL.init(string:))
    }

    /// Los favicons http se intentan por https (ATS).
    var faviconURL: URL? {
        guard var favicon, !favicon.isEmpty else { return nil }
        if favicon.hasPrefix("http://") { favicon = "https://" + favicon.dropFirst(7) }
        return URL(string: favicon)
    }

    var location: CLLocation? {
        guard let geoLat, let geoLong, geoLat != 0 || geoLong != 0 else { return nil }
        return CLLocation(latitude: geoLat, longitude: geoLong)
    }

    var subtitle: String {
        var parts: [String] = []
        if let state, !state.isEmpty { parts.append(state) }
        if let tag = tags?.split(separator: ",").first, !tag.isEmpty { parts.append(String(tag).capitalized) }
        if let bitrate, bitrate > 0 { parts.append("\(bitrate) kbps") }
        return parts.joined(separator: " · ")
    }
}

struct RadioCountry: Identifiable, Codable, Hashable, Sendable {
    let name: String
    let code: String
    let stationCount: Int

    var id: String { code }

    var flag: String {
        code.uppercased().unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }
            .map(String.init).joined()
    }

    var localizedName: String {
        Locale.current.localizedString(forRegionCode: code) ?? name
    }

    enum CodingKeys: String, CodingKey {
        case name
        case code = "iso_3166_1"
        case stationCount = "stationcount"
    }
}

/// Lugar para el que se buscan estaciones (ciudad detectada o elegida, o solo país).
struct RadioPlace: Codable, Hashable, Sendable {
    var city: String?
    var state: String?
    var countryCode: String
    var countryName: String?
    var latitude: Double?
    var longitude: Double?

    var location: CLLocation? {
        guard let latitude, let longitude else { return nil }
        return CLLocation(latitude: latitude, longitude: longitude)
    }

    var title: String {
        if let city, !city.isEmpty { return city }
        if let state, !state.isEmpty { return state }
        return countryName ?? Locale.current.localizedString(forRegionCode: countryCode) ?? countryCode
    }

    var detail: String {
        let country = countryName ?? Locale.current.localizedString(forRegionCode: countryCode) ?? countryCode
        if let state, !state.isEmpty, state != title { return "\(state), \(country)" }
        return title == country ? "" : country
    }
}
