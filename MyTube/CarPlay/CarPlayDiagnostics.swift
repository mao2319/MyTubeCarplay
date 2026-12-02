import Foundation

/// Revisa si la compilación instalada trae el permiso (entitlement) de CarPlay.
/// iOS solo muestra una app en CarPlay si su perfil de aprovisionamiento incluye
/// `com.apple.developer.carplay-*`. Al firmar con un Apple ID gratuito, Sideloadly o AltStore
/// ese permiso se elimina y la app no aparece en el auto aunque el código esté bien.
enum CarPlayDiagnostics {
    enum Status: Equatable {
        /// El perfil incluye permisos de CarPlay (p. ej. "carplay-maps").
        case granted([String])
        /// Hay perfil, pero sin permisos de CarPlay.
        case missing
        /// Sin perfil embebido (App Store / TestFlight / simulador): no se puede verificar.
        case unknown
    }

    static var status: Status {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let entitlements = entitlements(fromProvisioningProfile: data) else { return .unknown }
        let carPlay = entitlements
            .filter { $0.key.hasPrefix("com.apple.developer.carplay") && ($0.value as? Bool) == true }
            .map { $0.key.replacingOccurrences(of: "com.apple.developer.", with: "") }
            .sorted()
        return carPlay.isEmpty ? .missing : .granted(carPlay)
    }

    /// El perfil es un plist firmado con CMS; el XML va en claro dentro del contenedor.
    static func entitlements(fromProvisioningProfile data: Data) -> [String: Any]? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any]
        else { return nil }
        return plist["Entitlements"] as? [String: Any]
    }
}
