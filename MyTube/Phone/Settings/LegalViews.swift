import AVFoundation
import CoreLocation
import CoreMotion
import LocalAuthentication
import Speech
import StoreKit
import SwiftUI
import UserNotifications
import WebKit

/// Datos de contacto y enlaces públicos. Reemplazar por los definitivos antes de publicar.
enum AppInfo {
    static let name = "Let's Go MyCar"
    /// Número de la app en App Store Connect. Complétalo al publicar ("1234567890").
    static let appStoreID = ""
    static var writeReviewURL: URL? {
        appStoreID.isEmpty ? nil : URL(string: "https://apps.apple.com/app/id\(appStoreID)?action=write-review")
    }
    static let supportEmail = "mauricio.campos.oviedo@gmail.com"
    static let privacyURL = URL(string: "https://capitalgames.vercel.app/letsgo/privacidad")!
    static let termsURL = URL(string: "https://capitalgames.vercel.app/letsgo/terminos")!
    /// Contrato de licencia estándar de Apple (EULA), válido para suscripciones.
    static let appleEULA = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}

// MARK: - Documentos legales

struct LegalDocumentView: View {
    enum Document { case privacy, terms }
    let document: Document

    private var isSpanish: Bool { GameLanguage.device == .es }

    var body: some View {
        ScrollView {
            Text(markdown)
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
        }
        .navigationTitle(document == .privacy ? "Política de privacidad" : "Términos de uso")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Link(destination: document == .privacy ? AppInfo.privacyURL : AppInfo.termsURL) {
                    Image(systemName: "safari")
                }
                .accessibilityLabel(Text("Abrir en Safari"))
            }
        }
    }

    private var markdown: AttributedString {
        let text = document == .privacy ? (isSpanish ? Self.privacyES : Self.privacyEN) : (isSpanish ? Self.termsES : Self.termsEN)
        return (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }

    static let privacyES = """
    **Política de privacidad de Let's Go MyCar**
    Última actualización: diciembre de 2026

    **Resumen:** no tenemos cuentas de usuario, no vendemos datos, no hay publicidad ni rastreo entre apps. Casi todo se guarda solo en tu iPhone.

    **1. Datos que se guardan en tu iPhone**
    • Apps que vinculas (nombre, enlace, icono) y tus ajustes.
    • Sesiones de los sitios web que abres (cookies de YouTube, Instagram, etc.), cifradas en el Llavero, sin iCloud.
    • Personajes que le enseñas al Genio adivino.
    • Let's Go Maps: historial de viajes (inicio, fin y duración), Hogar, favoritos, monedas y diamantes.
    Puedes borrarlo todo en Configuración › Privacidad y datos › Eliminar todos mis datos.

    **2. Permisos y para qué se usan**
    • Ubicación (solo mientras usas la app): mostrar emisoras de radio de tu ciudad. No se guarda ni se envía a nuestros servidores; se consulta al directorio Radio Browser con tu país y región.
    • Micrófono y reconocimiento de voz: entender tus respuestas en los juegos y el asistente. Cuando el idioma lo permite, el reconocimiento ocurre en el iPhone; si no, Apple procesa el audio según su política.
    • Movimiento: saber si el auto está en marcha para pausar el video por seguridad.
    • Face ID: proteger la administración de apps.
    • Notificaciones: recordatorios opcionales.

    **3. Comunidad de Let's Go Maps**
    • Cuenta: empiezas con un identificador anónimo. Si asocias tu correo (con un código de seguridad), se guarda para entrar en otro iPhone; no se muestra a otros conductores.
    • La placa y la marca de tu vehículo solo se guardan en tu iPhone (para avisarte del pico y placa).
    • «Mostrarme a otros conductores» viene activado: mientras el mapa está abierto, otros conductores ven tu apodo, avatar, vehículo y posición redondeada a unos 10 metros. Puedes desactivarlo en Ajustes del mapa.
    • Manos libres: con el inicio o el mapa en pantalla (o CarPlay conectado), el micrófono espera «Go» o «Let's Go». Se puede apagar en Configuración. El reconocimiento se hace en el iPhone cuando el idioma lo permite y no se graba ni se envía audio, salvo las notas de voz que tú publiques.
    • Los reportes, mensajes y notas de voz que publicas se ven en el mapa por 1 hora y luego se ocultan; se borran del servidor con «Eliminar todos mis datos».
    • Puedes reportar contenido y bloquear conductores; el equipo revisa los reportes en menos de 24 horas.

    **4. Servicios de terceros**
    • Sitios web que abres (YouTube, TikTok, Instagram, X…): se rigen por sus propias políticas.
    • Radio Browser (directorio abierto de emisoras) y las emisoras que escuchas.
    • Apple (App Store, Apple Music/iTunes para avances de canciones, reconocimiento de voz).
    • Nuestro portal (capitalgames.vercel.app) solo para descargar preguntas, contenidos y la configuración de la app; no se envían datos personales.
    • OpenStreetMap (Overpass) para ubicar cámaras de velocidad y semáforos cercanos; se consulta con la zona aproximada, sin identificarte.
    • Solicitudes de ayuda: tu apodo, la ubicación exacta donde la pides y el chat son visibles para conductores cercanos por 3 horas o hasta que la cierres.
    • Viaje en vivo: solo si tú lo compartes. Quien tenga el enlace ve tu apodo, avatar, posición, ruta, destino y hora de llegada mientras dura el viaje; el enlace vence una hora después de terminar (máximo 12 horas) y puedes dejar de compartir cuando quieras. Nunca se publican tu placa ni tu correo.
    • Gastos: se guardan solo en tu iPhone.
    • Calendario: si lo permites, tus eventos se muestran en la app y no salen del iPhone.
    • LibriVox y archive.org para los audiolibros (dominio público); no se envían datos personales.
    • Open-Meteo para el clima: se envían solo coordenadas redondeadas (~1 km), sin identificarte.
    • Apple Intelligence: las preguntas libres al asistente se responden con el modelo de Apple en tu iPhone; no salen del dispositivo.

    **5. Compras**
    Las compras las procesa Apple. No recibimos tus datos de pago.

    **6. Menores**
    La app no está dirigida a menores de 13 años y no recopila datos de ellos a sabiendas.

    **7. Tus derechos**
    Puedes ver y borrar tus datos desde la app en cualquier momento. Para dudas: \(AppInfo.supportEmail).
    """

    static let privacyEN = """
    **Let's Go MyCar Privacy Policy**
    Last updated: December 2026

    **Summary:** no user accounts, no data selling, no ads and no cross-app tracking. Almost everything stays on your iPhone.

    **1. Data stored on your iPhone**
    • Apps you link (name, link, icon) and your settings.
    • Sessions for the websites you open (YouTube, Instagram cookies, etc.), encrypted in the Keychain, never in iCloud.
    • Characters you teach the Mind Genie.
    You can erase everything in Settings › Privacy & Data › Delete All My Data.

    **2. Permissions and why**
    • Location (only while using the app): show radio stations in your city. It isn't stored or sent to our servers; Radio Browser is queried with your country and region.
    • Microphone and speech recognition: understand your answers in games and the assistant. When the language allows it, recognition runs on the iPhone; otherwise Apple processes the audio under its policy.
    • Motion: detect when the car is moving to pause video for safety.
    • Face ID: protect app management.
    • Notifications: optional reminders.

    **3. Let's Go Maps community**
    • Account: you start with an anonymous identifier. If you link your email (with a security code), it's stored so you can sign in on another iPhone; other drivers never see it.
    • Your plate and car brand are stored only on your iPhone (for pico y placa reminders).
    • “Show me to other drivers” is on by default: while the map is open, other drivers see your nickname, avatar, vehicle and position rounded to about 10 meters. You can turn it off in Map Settings.
    • Hands-free: with the home screen or map visible (or CarPlay connected), the microphone listens for “Go” or “Let's Go”. You can turn it off in Settings. Recognition runs on the iPhone when the language allows it, and no audio is recorded or sent except voice notes you post.
    • Reports, messages and voice notes you post are visible on the map for 1 hour and then hidden; they're deleted from the server with “Delete All My Data”.
    • You can report content and block drivers; the team reviews reports within 24 hours.

    **4. Third-party services**
    • Websites you open (YouTube, TikTok, Instagram, X…) follow their own policies.
    • Radio Browser (open station directory) and the stations you listen to.
    • Apple (App Store, Apple Music/iTunes song previews, speech recognition).
    • Our portal (capitalgames.vercel.app) only to download game questions, content and app settings; no personal data is sent.
    • OpenStreetMap (Overpass) to locate nearby speed cameras and traffic lights; it's queried with your approximate area, without identifying you.
    • Help requests: your nickname, the exact location where you ask and the chat are visible to nearby drivers for 3 hours or until you close it.
    • Live trip: only if you share it. Anyone with the link sees your nickname, avatar, position, route, destination and arrival time while the trip lasts; the link expires one hour after it ends (12 hours max) and you can stop sharing anytime. Your plate and email are never published.
    • Expenses: stored only on your iPhone.
    • Calendar: if you allow it, your events are shown in the app and never leave the iPhone.
    • LibriVox and archive.org for audiobooks (public domain); no personal data is sent.
    • Open-Meteo for the weather: only rounded coordinates (~1 km) are sent, without identifying you.
    • Apple Intelligence: open questions to the assistant are answered by Apple's model on your iPhone; they don't leave the device.

    **5. Purchases**
    Purchases are processed by Apple. We never receive your payment details.

    **6. Children**
    The app isn't directed to children under 13 and doesn't knowingly collect their data.

    **7. Your rights**
    You can view and delete your data in the app at any time. Questions: \(AppInfo.supportEmail).
    """

    static let termsES = """
    **Términos de uso de Let's Go MyCar**
    Última actualización: diciembre de 2026

    **1. Licencia.** El uso de la app se rige por el Contrato de licencia estándar de Apple (EULA) y por estos términos.

    **2. Seguridad al conducir.** Úsala solo de forma segura y respetando las leyes de tránsito. El video se pausa con el vehículo en movimiento; el conductor no debe interactuar con la pantalla mientras conduce. Los juegos y el asistente están pensados para usarse por voz o por los pasajeros.

    **3. Contenido de terceros.** Los sitios web, emisoras y canciones pertenecen a sus dueños y se acceden con sus propias condiciones. Let's Go MyCar no aloja ese contenido.

    **4. Suscripciones y prueba gratis.**
    • La prueba de 30 días es gratuita y no se renueva ni genera cobros.
    • Premium mensual y anual son suscripciones con renovación automática; el cobro se hace a tu Apple ID al confirmar y en cada renovación, salvo que canceles al menos 24 horas antes del fin del periodo.
    • Puedes gestionar o cancelar en Ajustes › tu nombre › Suscripciones.
    • Premium de por vida es un pago único.
    • Los reembolsos los gestiona Apple en reportaproblem.apple.com.

    **5. Cambios.** Podemos actualizar estos términos; los cambios importantes se avisarán en la app.

    **6. Contacto.** \(AppInfo.supportEmail)
    """

    static let termsEN = """
    **Let's Go MyCar Terms of Use**
    Last updated: December 2026

    **1. License.** Use of the app is governed by Apple's Standard License Agreement (EULA) and these terms.

    **2. Driving safety.** Use it only in a safe way and follow traffic laws. Video pauses while the vehicle is moving; the driver must not interact with the screen while driving. Games and the assistant are designed for voice or for passengers.

    **3. Third-party content.** Websites, stations and songs belong to their owners and are accessed under their own terms. Let's Go MyCar doesn't host that content.

    **4. Subscriptions and free trial.**
    • The 30-day trial is free and never renews or charges.
    • Premium monthly and yearly are auto-renewing subscriptions charged to your Apple ID at confirmation and at each renewal, unless canceled at least 24 hours before the period ends.
    • Manage or cancel in Settings › your name › Subscriptions.
    • Premium lifetime is a one-time purchase.
    • Refunds are handled by Apple at reportaproblem.apple.com.

    **5. Changes.** We may update these terms; important changes will be announced in the app.

    **6. Contact.** \(AppInfo.supportEmail)
    """
}

// MARK: - Privacidad y datos

/// Qué se guarda, permisos y borrado completo de datos (requisito de Apple: el usuario debe poder
/// eliminar sus datos desde la app; no hay cuentas, así que se borra todo lo local).
struct PrivacyDataView: View {
    @EnvironmentObject private var catalog: AppCatalogStore
    @ObservedObject private var notifications = NotificationManager.shared
    @State private var cacheSize = "…"
    @State private var confirmDelete = false
    @State private var confirmSessions = false
    @State private var deleted = false

    var body: some View {
        Form {
            Section {
                NavigationLink { LegalDocumentView(document: .privacy) } label: {
                    SettingsRow(title: "Política de privacidad", systemImage: "hand.raised.fill", tint: .blue)
                }
                NavigationLink { LegalDocumentView(document: .terms) } label: {
                    SettingsRow(title: "Términos de uso", systemImage: "doc.text.fill", tint: .gray)
                }
                Link(destination: AppInfo.appleEULA) {
                    SettingsRow(title: "Contrato de licencia (EULA)", systemImage: "checkmark.seal.fill", tint: .gray)
                }
            } header: { Text("Legal") }

            Section {
                NavigationLink { PermissionsView() } label: {
                    SettingsRow(title: "Permisos", systemImage: "lock.shield.fill", tint: .green)
                }
                Toggle(isOn: Binding(get: { notifications.enabled }, set: { value in Task { await notifications.setEnabled(value) } })) {
                    SettingsRow(title: "Recordatorios", systemImage: "bell.badge.fill", tint: .red)
                }
            } header: {
                Text("Permisos y notificaciones")
            } footer: {
                Text("Recordatorios opcionales para jugar o escuchar radio. Puedes desactivarlos cuando quieras.")
            }

            Section {
                LabeledContent("Apps vinculadas", value: "\(catalog.apps.count)")
                LabeledContent("Caché (iconos y web)", value: cacheSize)
                Button("Borrar caché") {
                    Task { await DataEraser.clearCaches(); await refreshSize() }
                }
                Button("Cerrar todas las sesiones web", role: .destructive) { confirmSessions = true }
            } header: {
                Text("Datos en este iPhone")
            } footer: {
                Text("No tenemos cuentas ni servidores con tus datos personales. Todo se guarda en este iPhone.")
            }

            Section {
                Button(role: .destructive) { confirmDelete = true } label: {
                    Label("Eliminar todos mis datos", systemImage: "trash.fill")
                }
            } footer: {
                Text("Borra apps vinculadas, sesiones, ajustes, personajes aprendidos, viajes, favoritos, recompensas, tus publicaciones en Let's Go Maps, contenidos descargados y caché. Las compras no se pierden: se recuperan con «Restaurar compras».")
            }
        }
        .navigationTitle("Privacidad y datos")
        .task { await refreshSize() }
        .confirmationDialog("¿Cerrar todas las sesiones?", isPresented: $confirmSessions, titleVisibility: .visible) {
            Button("Cerrar sesiones", role: .destructive) { Task { await DataEraser.signOutAll() } }
        }
        .confirmationDialog("¿Eliminar todos tus datos?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Eliminar todo", role: .destructive) {
                AdminAuth.shared.perform {
                    Task {
                        await DataEraser.eraseEverything()
                        await refreshSize()
                        deleted = true
                    }
                }
            }
        } message: {
            Text("Esta acción no se puede deshacer.")
        }
        .alert("Datos eliminados", isPresented: $deleted) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("La app volvió a su estado inicial.")
        }
    }

    private func refreshSize() async {
        let bytes = await DataEraser.cacheBytes()
        cacheSize = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

/// Borrado de datos locales.
@MainActor
enum DataEraser {
    static func cacheBytes() async -> Int {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        guard let enumerator = FileManager.default.enumerator(at: caches, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total = 0
        for case let url as URL in enumerator {
            total += (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return total
    }

    static func clearCaches() async {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        if let items = try? FileManager.default.contentsOfDirectory(at: caches, includingPropertiesForKeys: nil) {
            for item in items { try? FileManager.default.removeItem(at: item) }
        }
        URLCache.shared.removeAllCachedResponses()
        await WKWebsiteDataStore.default().removeData(ofTypes: [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache],
                                                      modifiedSince: .distantPast)
    }

    static func signOutAll() async {
        for app in AppCatalogStore.shared.apps {
            await SessionVault.shared.signOut(of: app)
        }
    }

    /// "Eliminar todos mis datos": sesiones, catálogo, ajustes, aprendizaje, descargas y caché.
    static func eraseEverything() async {
        GameCenter.shared.stop()
        RadioPlayer.shared.stop()
        WebPlayback.shared.close()
        // Let's Go Maps: publicaciones, notas de voz, saludos y vehículo en el servidor.
        await LetsGoCloud.shared.deleteMyData()
        ExpenseStore.shared.clear()
        await NavigationEngine.shared.endTrip()
        await signOutAll()
        for id in await WKWebsiteDataStore.allDataStoreIdentifiers {
            try? await WKWebsiteDataStore.remove(forIdentifier: id)
        }
        await clearCaches()
        KnowledgeSync.shared.reset()
        NotificationManager.shared.cancelAll()
        AppCatalogStore.shared.resetToDefaults()
        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        if let items = try? FileManager.default.contentsOfDirectory(at: support, includingPropertiesForKeys: nil) {
            for item in items where item.lastPathComponent != "catalog.json" { try? FileManager.default.removeItem(at: item) }
        }
        AppSettings.shared.resetToDefaults()
    }
}

// MARK: - Permisos

struct PermissionsView: View {
    @State private var rows: [PermissionRow] = []
    @Environment(\.scenePhase) private var scenePhase

    struct PermissionRow: Identifiable {
        let id: String
        let title: LocalizedStringKey
        let symbol: String
        let tint: Color
        let reason: LocalizedStringKey
        let status: LocalizedStringKey
        let granted: Bool?
    }

    var body: some View {
        List {
            Section {
                ForEach(rows) { row in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: row.symbol)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 29, height: 29)
                            .background(row.tint.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.title).font(.body.weight(.medium))
                            Text(row.reason).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(row.status)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(row.granted == true ? .green : (row.granted == false ? .red : .secondary))
                    }
                    .padding(.vertical, 2)
                }
            } footer: {
                Text("Los permisos se piden solo cuando se necesitan. Puedes cambiarlos en Ajustes.")
            }
            Section {
                Button("Abrir Ajustes del iPhone") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
        }
        .navigationTitle("Permisos")
        .task { await reload() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { Task { await reload() } } }
    }

    private func reload() async {
        let location: (LocalizedStringKey, Bool?) = {
            switch CLLocationManager().authorizationStatus {
            case .authorizedWhenInUse, .authorizedAlways: return ("Permitido", true)
            case .denied, .restricted: return ("Denegado", false)
            default: return ("Sin pedir", nil)
            }
        }()
        let mic: (LocalizedStringKey, Bool?) = {
            switch AVAudioApplication.shared.recordPermission {
            case .granted: return ("Permitido", true)
            case .denied: return ("Denegado", false)
            default: return ("Sin pedir", nil)
            }
        }()
        let speech: (LocalizedStringKey, Bool?) = {
            switch SFSpeechRecognizer.authorizationStatus() {
            case .authorized: return ("Permitido", true)
            case .denied, .restricted: return ("Denegado", false)
            default: return ("Sin pedir", nil)
            }
        }()
        let motion: (LocalizedStringKey, Bool?) = {
            switch CMMotionActivityManager.authorizationStatus() {
            case .authorized: return ("Permitido", true)
            case .denied, .restricted: return ("Denegado", false)
            default: return ("Sin pedir", nil)
            }
        }()
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        let notif: (LocalizedStringKey, Bool?) = {
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral: return ("Permitido", true)
            case .denied: return ("Denegado", false)
            default: return ("Sin pedir", nil)
            }
        }()
        let biometry: (LocalizedStringKey, Bool?) = LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) ? ("Disponible", true) : ("No disponible", nil)

        rows = [
            .init(id: "location", title: "Ubicación", symbol: "location.fill", tint: .blue, reason: "Radio de tu ciudad", status: location.0, granted: location.1),
            .init(id: "mic", title: "Micrófono", symbol: "mic.fill", tint: .orange, reason: "Juegos y asistente por voz", status: mic.0, granted: mic.1),
            .init(id: "speech", title: "Reconocimiento de voz", symbol: "waveform", tint: .purple, reason: "Entender tus respuestas", status: speech.0, granted: speech.1),
            .init(id: "motion", title: "Movimiento", symbol: "car.side.fill", tint: .green, reason: "Pausar el video al conducir", status: motion.0, granted: motion.1),
            .init(id: "notifications", title: "Notificaciones", symbol: "bell.fill", tint: .red, reason: "Recordatorios opcionales", status: notif.0, granted: notif.1),
            .init(id: "faceid", title: "Face ID / código", symbol: "faceid", tint: .gray, reason: "Proteger la administración", status: biometry.0, granted: biometry.1),
        ]
    }
}

// MARK: - Notificaciones

/// Notificaciones locales (recordatorios) y registro para notificaciones push.
/// Las push requieren la capacidad "Push Notifications" (aps-environment) en la cuenta de desarrollador
/// de pago; el registro está listo y el token se guarda para enviarlo al portal cuando exista.
@MainActor
final class NotificationManager: ObservableObject {
    static let shared = NotificationManager()

    @Published private(set) var enabled: Bool
    @Published private(set) var deviceToken: String?

    private let key = "notifications.enabled"

    private init() {
        enabled = UserDefaults.standard.bool(forKey: key)
    }

    func setEnabled(_ value: Bool) async {
        if value {
            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
            enabled = granted
            if granted {
                UIApplication.shared.registerForRemoteNotifications()
                scheduleWeeklyReminder()
            }
        } else {
            enabled = false
            cancelAll()
        }
        UserDefaults.standard.set(enabled, forKey: key)
    }

    func didRegister(token: Data) {
        deviceToken = token.map { String(format: "%02x", $0) }.joined()
    }

    /// Recordatorio semanal (viernes 6 p. m.): "¿Listo para el viaje del fin de semana?".
    func scheduleWeeklyReminder() {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "¿Viaje este fin de semana?")
        content.body = String(localized: "Prepara la radio, el karaoke y los juegos de voz para el camino.")
        content.sound = .default
        var date = DateComponents()
        date.weekday = 6
        date.hour = 18
        let request = UNNotificationRequest(identifier: "weekly.trip", content: content,
                                            trigger: UNCalendarNotificationTrigger(dateMatching: date, repeats: true))
        UNUserNotificationCenter.current().add(request)
    }

    func cancelAll() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        UIApplication.shared.unregisterForRemoteNotifications()
    }
}
