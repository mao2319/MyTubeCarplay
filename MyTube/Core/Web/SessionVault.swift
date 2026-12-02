import Foundation
import Security
import WebKit

/// Mantiene la sesión del usuario (YouTube, Instagram…) entre conexiones a CarPlay:
///
/// 1. **Almacén persistente por app** (`WKWebsiteDataStore(forIdentifier:)`, iOS 17): cookies,
///    localStorage e IndexedDB de cada app viven aislados y sobreviven a cerrar la app o reiniciar el iPhone.
/// 2. **Respaldo en el Llavero** (`AfterFirstUnlockThisDeviceOnly`): copia de las cookies que se
///    restaura si WebKit pierde el almacén. Funciona con el iPhone bloqueado (típico al conectar CarPlay)
///    después del primer desbloqueo, y nunca se sincroniza con iCloud ni sale del dispositivo.
/// 3. **Cookies de sesión** (sin fecha de vencimiento) se guardan con 30 días de vigencia para que no
///    se pierdan al cerrar la app.
@MainActor
final class SessionVault {
    static let shared = SessionVault()

    enum SessionState: Equatable {
        case signedIn, siteData, empty
    }

    /// Cookies que indican una sesión iniciada en los sitios más comunes.
    static let loginCookieNames: Set<String> = [
        "SID", "__Secure-1PSID", "__Secure-3PSID", "LOGIN_INFO", // Google / YouTube
        "sessionid",                                              // Instagram, TikTok
        "sid_tt", "sessionid_ss",                                 // TikTok
        "auth_token",                                             // X
    ]

    nonisolated static let sessionCookieLifetime: TimeInterval = 30 * 24 * 3600

    private var stores: [UUID: WKWebsiteDataStore] = [:]

    func dataStore(for app: LinkedApp) -> WKWebsiteDataStore {
        if let store = stores[app.id] { return store }
        let store = WKWebsiteDataStore(forIdentifier: app.id)
        stores[app.id] = store
        return store
    }

    /// Restaura el respaldo solo si el almacén está vacío, para no pisar cookies más nuevas
    /// (Google rota algunas cookies de sesión con frecuencia).
    func restoreIfNeeded(for app: LinkedApp) async {
        let cookieStore = dataStore(for: app).httpCookieStore
        guard await cookieStore.allCookies().isEmpty,
              let data = KeychainStore.load(account: app.id.uuidString),
              let stored = try? JSONDecoder().decode([StoredCookie].self, from: data) else { return }
        for cookie in stored.compactMap(\.httpCookie) {
            await cookieStore.setCookie(cookie)
        }
    }

    func backup(for app: LinkedApp) async {
        let cookies = await dataStore(for: app).httpCookieStore.allCookies()
        let stored = cookies.compactMap(StoredCookie.init(cookie:))
        guard !stored.isEmpty, let data = try? JSONEncoder().encode(stored) else { return }
        KeychainStore.save(data, account: app.id.uuidString)
    }

    func state(for app: LinkedApp) async -> SessionState {
        var names = Set(await dataStore(for: app).httpCookieStore.allCookies().map(\.name))
        if names.isEmpty,
           let data = KeychainStore.load(account: app.id.uuidString),
           let stored = try? JSONDecoder().decode([StoredCookie].self, from: data) {
            names = Set(stored.map(\.name))
        }
        if !names.isDisjoint(with: Self.loginCookieNames) { return .signedIn }
        return names.isEmpty ? .empty : .siteData
    }

    /// Cierra sesión: borra cookies, caché y almacenamiento del sitio, y el respaldo del Llavero.
    func signOut(of app: LinkedApp) async {
        let store = dataStore(for: app)
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        KeychainStore.delete(account: app.id.uuidString)
    }
}

/// Representación serializable de una HTTPCookie.
struct StoredCookie: Codable, Equatable {
    var name: String
    var value: String
    var domain: String
    var path: String
    var expires: Date?
    var isSecure: Bool
    var isHTTPOnly: Bool
    var sameSite: String?

    init?(cookie: HTTPCookie) {
        if let expires = cookie.expiresDate, expires < Date() { return nil }
        name = cookie.name
        value = cookie.value
        domain = cookie.domain
        path = cookie.path
        expires = cookie.expiresDate ?? Date().addingTimeInterval(SessionVault.sessionCookieLifetime)
        isSecure = cookie.isSecure
        isHTTPOnly = cookie.isHTTPOnly
        sameSite = cookie.sameSitePolicy?.rawValue
    }

    var httpCookie: HTTPCookie? {
        if let expires, expires < Date() { return nil }
        var properties: [HTTPCookiePropertyKey: Any] = [
            .name: name, .value: value, .domain: domain, .path: path,
        ]
        if let expires { properties[.expires] = expires }
        if isSecure { properties[.secure] = "TRUE" }
        if isHTTPOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        if let sameSite { properties[.sameSitePolicy] = sameSite }
        return HTTPCookie(properties: properties)
    }
}

/// Acceso mínimo al Llavero para datos genéricos del dispositivo.
enum KeychainStore {
    private static let service = "com.mao2319.mytube.sessions"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func save(_ data: Data, account: String) {
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(query(account) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            SecItemAdd(query(account).merging(attributes) { $1 } as CFDictionary, nil)
        }
    }

    static func load(account: String) -> Data? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    static func delete(account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}
