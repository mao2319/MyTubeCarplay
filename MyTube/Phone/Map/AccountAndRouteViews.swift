import MapKit
import SwiftUI

// MARK: - Fecha, clima y hora en la cabecera

struct HeaderInfo: View {
    let weather: WeatherReport?
    var showsTime = true
    var showsWeather = true
    let openCalendar: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            Button(action: openCalendar) { TodayTile(size: 30) }
                .buttonStyle(PressableStyle())
            if showsWeather, let weather {
                HStack(spacing: 3) {
                    Image(systemName: WeatherReport.symbol(weather.code)).symbolRenderingMode(.multicolor)
                    Text("\(Int(weather.temperature.rounded()))°").monospacedDigit()
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(Int(weather.temperature.rounded()))°, \(WeatherReport.description(weather.code, GameLanguage.current))"))
            }
            if showsTime {
                TimelineView(.everyMinute) { timeline in
                    Text(timeline.date.formatted(date: .omitted, time: .shortened)).monospacedDigit()
                }
            }
        }
        .font(.subheadline.weight(.bold))
        .foregroundStyle(Color.primary)
        .lineLimit(1)
    }
}

// MARK: - Avatar del conductor

struct DriverAvatarView: View {
    let avatar: String
    var size: CGFloat = 36

    var body: some View {
        if DriverAvatar.isImage(avatar) {
            Image("avatar-\(avatar.dropFirst(2))")
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        } else {
            Text(avatar).font(.system(size: size * 0.8)).frame(width: size, height: size)
        }
    }
}

// MARK: - Tipo de transporte

struct TravelModePicker: View {
    @ObservedObject private var store = MapStore.shared
    @ObservedObject var engine: NavigationEngine

    var body: some View {
        HStack(spacing: 6) {
            ForEach(TravelMode.allCases) { mode in
                let selected = store.travelMode == mode
                Button {
                    guard !selected else { return }
                    store.travelMode = mode
                    Task { await engine.travelModeChanged() }
                } label: {
                    Image(systemName: mode.symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(selected ? Color.white : Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(selected ? Color(hex: "#1A5CFF") : Color.secondary.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(mode.title))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

/// Bicicleta y transporte público (TransMilenio, SITP, metro…): tiempo estimado y ruta en Apple Maps.
struct ExternalRouteCard: View {
    @ObservedObject var engine: NavigationEngine
    @ObservedObject private var store = MapStore.shared

    var body: some View {
        if let place = engine.destination {
            VStack(alignment: .leading, spacing: 12) {
                TravelModePicker(engine: engine)
                HStack(spacing: 12) {
                    Image(systemName: store.travelMode.symbol)
                        .font(.title2)
                        .foregroundStyle(.white)
                        .frame(width: 46, height: 46)
                        .background(Color(hex: "#1A5CFF").gradient, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(place.name).font(.headline).lineLimit(1)
                        Text(estimate).font(.subheadline).foregroundStyle(Color.secondary)
                    }
                    Spacer(minLength: 0)
                }
                if store.travelMode == .transit {
                    Text("Rutas de TransMilenio, SITP, metro y buses según lo que Apple Maps tenga en tu ciudad.")
                        .font(.caption).foregroundStyle(Color.secondary)
                }
                HStack(spacing: 10) {
                    Button { RouteOptions.openInMaps(place, mode: store.travelMode) } label: {
                        Label("Abrir en Mapas", systemImage: "arrow.up.right.square.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    ShareLink(item: RouteOptions.shareURL(place), message: Text(shareMessage(place))) {
                        Image(systemName: "square.and.arrow.up").frame(width: 30)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel(Text("Compartir destino"))
                    Button { Task { await engine.cancelRoute() } } label: { Text("Cancelar") }
                        .buttonStyle(.bordered)
                }
                .controlSize(.large)
            }
            .foregroundStyle(Color.primary)
            .padding(14)
            .liquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }

    private var estimate: String {
        guard let eta = engine.externalETA else { return String(localized: "Calculando el tiempo…") }
        return String(localized: "Unos \(RouteOptions.duration(eta)) (\(store.travelMode.title.lowercased()))")
    }

    private func shareMessage(_ place: SavedPlace) -> String {
        String(localized: "Voy a \(place.name)")
    }
}

/// Mensaje para compartir el destino o la llegada.
enum ShareText {
    static func route(_ place: SavedPlace, eta: Date?) -> String {
        guard let eta else { return String(localized: "Voy a \(place.name)") }
        return String(localized: "Voy a \(place.name). Llego hacia las \(eta.formatted(date: .omitted, time: .shortened)).")
    }
}

// MARK: - Cuenta con correo

/// Asociar el correo (código de seguridad) para conservar el perfil y entrar desde otro iPhone.
struct AccountView: View {
    @ObservedObject private var cloud = LetsGoCloud.shared
    @State private var email = ""
    @State private var code = ""
    @State private var flow: LetsGoCloud.EmailFlow?
    @State private var working = false
    @State private var message: String?
    @State private var confirmSignOut = false

    var body: some View {
        Form {
            if let current = cloud.email {
                Section {
                    LabeledContent("Correo", value: current)
                    LabeledContent { Text("\(cloud.myStars)").monospacedDigit() } label: {
                        Label { Text("Estrellas de reconocimiento") } icon: { Image("report-star").resizable().scaledToFit() }
                    }
                } footer: {
                    Text("Tu apodo, avatar, vehículo, estrellas y reportes quedan en tu cuenta.")
                }
                Section {
                    Button("Cerrar sesión", role: .destructive) { confirmSignOut = true }
                }
            } else {
                Section {
                    TextField("tu@correo.com", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(flow != nil)
                    if flow != nil {
                        TextField("Código de seguridad", text: $code)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                    }
                    Button(action: submit) {
                        HStack {
                            Text(flow == nil ? "Enviar código" : "Confirmar")
                            Spacer()
                            if working { ProgressView() }
                        }
                    }
                    .disabled(working || (flow == nil ? email.isEmpty : code.filter(\.isNumber).count < 6))
                    if flow != nil {
                        Button("Usar otro correo") {
                            flow = nil
                            code = ""
                            message = nil
                        }
                    }
                } header: {
                    Text("Cuenta de conductor")
                } footer: {
                    Text(flow == .signIn
                         ? "Ese correo ya tiene una cuenta: con el código entras en ella y se cargan tu perfil y tus estrellas."
                         : "Asocia tu correo para conservar tu apodo, avatar, estrellas y reportes, o para entrar desde otro iPhone. Te enviamos un código de seguridad; no hay contraseñas.")
                }
            }
            if let message {
                Section { Text(message).foregroundStyle(message.hasPrefix("✓") ? Color.green : Color.red) }
            }
        }
        .navigationTitle("Cuenta")
        .navigationBarTitleDisplayMode(.inline)
        .task { await cloud.refreshAccount() }
        .confirmationDialog("¿Cerrar sesión?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Cerrar sesión", role: .destructive) { cloud.signOutAccount() }
        } message: {
            Text("En este iPhone seguirás como conductor anónimo. Puedes volver a entrar con tu correo.")
        }
    }

    private func submit() {
        working = true
        message = nil
        Task {
            do {
                if let flow {
                    try await cloud.verifyEmailCode(email, code: code, flow: flow)
                    message = String(localized: "✓ Listo, tu cuenta quedó asociada.")
                    self.flow = nil
                    code = ""
                } else {
                    flow = try await cloud.requestEmailCode(email)
                    message = String(localized: "✓ Te enviamos un código a \(email.lowercased()).")
                }
            } catch {
                message = error.localizedDescription
            }
            working = false
        }
    }
}

// MARK: - Pico y placa en el garaje

struct PicoYPlacaStatus: View {
    let profile: DriverProfile
    @ObservedObject private var engine = NavigationEngine.shared

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).font(.title3).foregroundStyle(color)
            Text(text).font(.subheadline).foregroundStyle(Color.primary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var city: PicoYPlacaCity? { engine.location.flatMap { PicoYPlaca.city(near: $0.coordinate) } }

    private var result: PicoYPlaca.Result? {
        guard let plate = profile.plate, let city else { return nil }
        return PicoYPlaca.check(plate: plate, vehicle: profile.vehicle, city: city)
    }

    private var text: String {
        guard let plate = profile.plate, !plate.isEmpty else { return String(localized: "Escribe tu placa para saber si tienes pico y placa.") }
        guard let city else { return String(localized: "Aún no tenemos las reglas de pico y placa de tu ciudad.") }
        guard PicoYPlaca.category(profile.vehicle) != nil, city.veh.contains(PicoYPlaca.category(profile.vehicle) ?? "") else {
            return String(localized: "En \(city.n) el pico y placa no aplica a este tipo de vehículo.")
        }
        if let result {
            let style = Date.FormatStyle(date: .omitted, time: .shortened)
            return String(localized: "Hoy tienes pico y placa en \(city.n) de \(result.start.formatted(style)) a \(result.end.formatted(style)). Te lo recordamos al iniciar el viaje.")
        }
        return String(localized: "Hoy no tienes pico y placa en \(city.n).")
    }

    private var icon: String { result == nil ? "checkmark.circle.fill" : "exclamationmark.triangle.fill" }
    private var color: Color { result == nil ? Color(hex: "#1E9E4A") : Color(hex: "#FF9F0A") }
}
