import Foundation

/// Preferencias del usuario (UserDefaults).
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var iridescentBorder: Bool { didSet { defaults.set(iridescentBorder, forKey: Keys.iridescent) } }
    @Published var pauseWhileDriving: Bool { didSet { defaults.set(pauseWhileDriving, forKey: Keys.pauseDriving) } }
    @Published var equalizer: EqualizerSettings { didSet { save(equalizer, Keys.equalizer) } }
    /// nil = ubicación automática (por defecto). Si tiene valor, el usuario eligió otra ciudad/país.
    @Published var manualRadioPlace: RadioPlace? { didSet { save(manualRadioPlace, Keys.radioPlace) } }

    private let defaults: UserDefaults

    private enum Keys {
        static let iridescent = "settings.iridescentBorder"
        static let pauseDriving = "settings.pauseWhileDriving"
        static let equalizer = "settings.equalizer"
        static let radioPlace = "settings.manualRadioPlace"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        iridescentBorder = defaults.object(forKey: Keys.iridescent) as? Bool ?? true
        pauseWhileDriving = defaults.object(forKey: Keys.pauseDriving) as? Bool ?? true
        equalizer = Self.load(EqualizerSettings.self, Keys.equalizer, from: defaults) ?? EqualizerSettings()
        manualRadioPlace = Self.load(RadioPlace.self, Keys.radioPlace, from: defaults)
    }

    private func save<T: Encodable>(_ value: T?, _ key: String) {
        if let value, let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    private static func load<T: Decodable>(_ type: T.Type, _ key: String, from defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
