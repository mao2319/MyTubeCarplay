import CoreGraphics
import Foundation

/// Preferencias del usuario (UserDefaults).
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @Published var iridescentBorder: Bool { didSet { defaults.set(iridescentBorder, forKey: Keys.iridescent) } }
    @Published var pauseWhileDriving: Bool { didSet { defaults.set(pauseWhileDriving, forKey: Keys.pauseDriving) } }
    /// Cómo se muestra la web en la pantalla del vehículo (por defecto vertical, como en el iPhone).
    /// Idioma de los juegos de voz. nil = el de la app (el del dispositivo).
    @Published var gameLanguage: GameLanguage? {
        didSet { defaults.set(gameLanguage?.rawValue, forKey: Keys.gameLanguage) }
    }
    @Published var carLayout: CarLayout { didSet { defaults.set(carLayout.rawValue, forKey: Keys.carLayout) } }
    @Published var equalizer: EqualizerSettings { didSet { save(equalizer, Keys.equalizer) } }
    /// nil = ubicación automática (por defecto). Si tiene valor, el usuario eligió otra ciudad/país.
    @Published var manualRadioPlace: RadioPlace? { didSet { save(manualRadioPlace, Keys.radioPlace) } }

    private let defaults: UserDefaults

    private enum Keys {
        static let iridescent = "settings.iridescentBorder"
        static let pauseDriving = "settings.pauseWhileDriving"
        static let carLayout = "settings.carLayout"
        static let gameLanguage = "settings.gameLanguage"
        static let equalizer = "settings.equalizer"
        static let radioPlace = "settings.manualRadioPlace"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        iridescentBorder = defaults.object(forKey: Keys.iridescent) as? Bool ?? true
        pauseWhileDriving = defaults.object(forKey: Keys.pauseDriving) as? Bool ?? true
        gameLanguage = defaults.string(forKey: Keys.gameLanguage).flatMap(GameLanguage.init(rawValue:))
        carLayout = defaults.string(forKey: Keys.carLayout).flatMap(CarLayout.init(rawValue:)) ?? .vertical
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

/// Formato de la web en la pantalla del vehículo. Se recalcula cada vez que la pantalla cambia de tamaño
/// u orientación (pantallas que rotan), sin reconectar CarPlay.
enum CarLayout: String, CaseIterable, Identifiable {
    /// Columna vertical centrada (proporción de iPhone): la web móvil se ve como en el teléfono.
    /// En una pantalla vertical ocupa todo.
    case vertical
    /// Franja horizontal 16:9. En una pantalla horizontal ocupa todo; en una vertical queda centrada.
    case horizontal
    /// Usa toda la pantalla y sigue su orientación al rotar.
    case automatic

    var id: String { rawValue }

    /// Marco de la web dentro de la pantalla del auto.
    func webFrame(in bounds: CGRect) -> CGRect {
        switch self {
        case .automatic:
            return bounds
        case .vertical:
            guard bounds.width > bounds.height else { return bounds }
            let width = min(bounds.width, max(320, (bounds.height * 9 / 16).rounded()))
            return CGRect(x: bounds.midX - width / 2, y: bounds.minY, width: width, height: bounds.height)
        case .horizontal:
            guard bounds.height > bounds.width else { return bounds }
            let height = min(bounds.height, (bounds.width * 9 / 16).rounded())
            return CGRect(x: bounds.minX, y: bounds.midY - height / 2, width: bounds.width, height: height)
        }
    }
}
