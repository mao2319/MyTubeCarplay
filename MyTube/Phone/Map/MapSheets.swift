import MapKit
import SwiftUI

/// Contenido de cada hoja de Lets Go Map.
struct MapSheetContent: View {
    let sheet: LetsGoMapView.MapSheet
    @ObservedObject var recorder: AudioNoteRecorder
    let show: (String) -> Void

    var body: some View {
        NavigationStack {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        switch sheet {
        case .report: ReportSheet(show: show)
        case .chat: ChatSheet(show: show)
        case .search: ServiceSearchSheet()
        case .places: PlacesSheet()
        case .garage: GarageSheet()
        case .settings: MapSettingsSheet()
        case .rules: CommunityRulesSheet()
        case .pin(let pin): PinDetailSheet(pin: pin, show: show)
        case .driver(let driver): DriverSheet(driver: driver, show: show)
        }
    }
}

// MARK: - Reportar

struct ReportSheet: View {
    let show: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kind: IncidentKind?
    @State private var sending = false

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 12)]

    var body: some View {
        ScrollView {
            if let kind {
                subtypes(for: kind)
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(IncidentKind.allCases) { item in
                        Button { withAnimation(.snappy) { kind = item } } label: { IncidentTile(kind: item) }
                            .buttonStyle(PressableStyle())
                    }
                }
                .padding()
            }
        }
        .navigationTitle(kind?.title ?? String(localized: "Reportar en la vía"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if kind != nil {
                ToolbarItem(placement: .cancellationAction) { Button("Atrás") { withAnimation { kind = nil } } }
            }
        }
    }

    private func subtypes(for kind: IncidentKind) -> some View {
        VStack(spacing: 10) {
            ForEach(kind.subtypes, id: \.id) { subtype in
                Button { send(kind, subtype.id) } label: {
                    HStack {
                        Image(systemName: kind.symbol).foregroundStyle(Color(hex: kind.colorHex))
                        Text(subtype.title).font(.headline)
                        Spacer()
                        Image(systemName: "paperplane.fill").foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .foregroundStyle(.primary)
                .disabled(sending)
            }
            Text("El reporte se fija en tu ubicación por 1 hora. Otros conductores pueden confirmarlo o quitarlo.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding()
    }

    private func send(_ kind: IncidentKind, _ subtype: String) {
        guard let location = NavigationEngine.shared.location else { return }
        sending = true
        Task {
            do {
                try await LetsGoCloud.shared.publishIncident(kind, subtype: subtype, at: location.coordinate)
                show(String(localized: "¡Gracias! Reporte publicado por 1 hora"))
                dismiss()
            } catch {
                show(error.localizedDescription)
            }
            sending = false
        }
    }
}

struct IncidentTile: View {
    let kind: IncidentKind

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: kind.symbol)
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 64, height: 64)
                .background(Color(hex: kind.colorHex).gradient, in: Circle())
            Text(kind.title).font(.footnote.weight(.semibold)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

// MARK: - Mensaje

struct ChatSheet: View {
    let show: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var sending = false

    private var presets: [String] {
        [String(localized: "Precaución adelante"), String(localized: "Vía lenta"), String(localized: "Hay retén"),
         String(localized: "Despejado"), String(localized: "Animal en la vía"), String(localized: "Neblina fuerte")]
    }

    var body: some View {
        Form {
            Section {
                TextField("Escribe una advertencia o mensaje", text: $text, axis: .vertical)
                    .lineLimit(2...4)
                    .onChange(of: text) { _, value in if value.count > 140 { text = String(value.prefix(140)) } }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(presets, id: \.self) { preset in
                            Button(preset) { text = preset }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                        }
                    }
                }
            } footer: {
                Text("Se fija en el mapa por 1 hora y lo escuchan los conductores cercanos. No escribas mientras conduces: usa la nota de voz o pídeselo a un pasajero.")
            }
            Section {
                Button {
                    guard let location = NavigationEngine.shared.location else { return }
                    sending = true
                    Task {
                        do {
                            try await LetsGoCloud.shared.publishChat(text, at: location.coordinate)
                            show(String(localized: "Mensaje publicado por 1 hora"))
                            dismiss()
                        } catch {
                            show(error.localizedDescription)
                        }
                        sending = false
                    }
                } label: {
                    Label("Publicar en el mapa", systemImage: "mappin.and.ellipse")
                }
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || sending)
            }
        }
        .navigationTitle("Mensaje a la vía")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Buscar servicios

struct ServiceSearchSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = MapStore.shared
    @State private var query = ""
    @State private var results: [MKMapItem] = []
    @State private var loading = false
    @State private var title = ""

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 10)]

    var body: some View {
        List {
            Section {
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(ServiceKind.allCases) { service in
                        Button {
                            dismiss()
                            Task {
                                try? await Task.sleep(for: .milliseconds(600))
                                await MapAssistant.shared.showResults(service: service, addAsStop: NavigationEngine.shared.routeTarget != nil)
                            }
                        } label: { ServiceTile(service: service) }
                            .buttonStyle(PressableStyle())
                    }
                }
                .listRowInsets(EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10))
            }
            if loading {
                ProgressView().frame(maxWidth: .infinity)
            }
            if !results.isEmpty {
                Section(title) {
                    ForEach(results, id: \.self) { item in
                        PlaceRow(item: item) {
                            Task { await NavigationEngine.shared.navigate(to: SavedPlace(item: item)) }
                            dismiss()
                        }
                    }
                }
            }
        }
        .searchable(text: $query, prompt: Text("Buscar cerca: montallantas, hotel…"))
        .onSubmit(of: .search) { Task { await runText() } }
        .navigationTitle("Servicios cerca")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func run(_ service: ServiceKind) async {
        loading = true
        title = service.title
        results = await NavigationEngine.shared.search(service)
        loading = false
        announce()
    }

    private func runText() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        if let service = ServiceKind.match(text) { return await run(service) }
        loading = true
        title = text
        results = await NavigationEngine.shared.search(text: text)
        loading = false
        announce()
    }

    private func announce() {
        let engine = NavigationEngine.shared
        let lang = GameLanguage.current
        guard let first = results.first, let distance = engine.distance(to: first.placemark.coordinate) else {
            engine.say(lang.t("No encontré resultados cerca.", "I couldn't find anything nearby."))
            return
        }
        engine.say(lang.t("El más cercano es \(first.name ?? title), a \(store.unit.spoken(distance, language: lang)).",
                          "The closest is \(first.name ?? title), \(store.unit.spoken(distance, language: lang)) away."))
    }
}

struct ServiceTile: View {
    let service: ServiceKind

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: service.symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(Color(hex: "#5E5CE6").gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(service.title).font(.caption.weight(.semibold)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

struct PlaceRow: View {
    let item: MKMapItem
    let onGo: () -> Void
    @ObservedObject private var store = MapStore.shared

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name ?? "").font(.headline)
                Text(item.placemark.title ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if let distance = NavigationEngine.shared.distance(to: item.placemark.coordinate) {
                Text(store.unit.short(distance)).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
            }
            Button {
                store.addFavorite(SavedPlace(item: item))
            } label: {
                Image(systemName: store.isFavorite(item.placemark.coordinate) ? "star.fill" : "star")
            }
            .buttonStyle(.borderless)
            Button("Ir", action: onGo)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
        }
    }
}

// MARK: - Lugares: Hogar, favoritos e historial

struct PlacesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = MapStore.shared
    @State private var query = ""
    @State private var results: [MKMapItem] = []

    var body: some View {
        List {
            if !results.isEmpty {
                Section("Resultados") {
                    ForEach(results, id: \.self) { item in
                        PlaceRow(item: item) { go(SavedPlace(item: item)) }
                            .swipeActions {
                                Button("Hogar") { store.setHome(SavedPlace(item: item)) }.tint(.green)
                            }
                    }
                }
            }
            Section {
                if let home = store.home {
                    Button { go(home) } label: {
                        Label { VStack(alignment: .leading) { Text("Hogar").font(.headline); Text(home.address).font(.caption).foregroundStyle(.secondary) } }
                        icon: { Image(systemName: "house.fill").foregroundStyle(.green) }
                    }
                    .foregroundStyle(.primary)
                }
                Button {
                    Task {
                        guard let location = NavigationEngine.shared.location else { return }
                        let name = await NavigationEngine.shared.placeName(location) ?? String(localized: "Mi ubicación")
                        store.setHome(SavedPlace(name: name, address: name, coordinate: location.coordinate))
                    }
                } label: {
                    Label(store.home == nil ? "Fijar Hogar aquí" : "Cambiar Hogar a mi ubicación", systemImage: "house.badge.plus")
                }
                Button {
                    Task {
                        guard let location = NavigationEngine.shared.location else { return }
                        let name = await NavigationEngine.shared.placeName(location) ?? String(localized: "Lugar guardado")
                        store.addFavorite(SavedPlace(name: name, address: name, coordinate: location.coordinate))
                    }
                } label: {
                    Label("Guardar mi ubicación en favoritos", systemImage: "star.circle")
                }
            } header: {
                Text("Hogar")
            } footer: {
                Text("Desliza un resultado de búsqueda para fijarlo como Hogar.")
            }
            Section("Favoritos") {
                if store.favorites.isEmpty {
                    Text("Toca ☆ en un resultado para guardarlo.").foregroundStyle(.secondary)
                }
                ForEach(store.favorites) { place in
                    Button { go(place) } label: {
                        Label { VStack(alignment: .leading) { Text(place.name).font(.headline); Text(place.address).font(.caption).foregroundStyle(.secondary) } }
                        icon: { Image(systemName: "star.fill").foregroundStyle(.yellow) }
                    }
                    .foregroundStyle(.primary)
                }
                .onDelete { offsets in offsets.map { store.favorites[$0].id }.forEach(store.removeFavorite) }
            }
            Section("Historial de viajes") {
                if store.trips.isEmpty {
                    Text("Tus viajes aparecerán aquí con su duración y recompensas.").foregroundStyle(.secondary)
                }
                ForEach(store.trips) { trip in TripRow(trip: trip) }
                    .onDelete { offsets in offsets.map { store.trips[$0].id }.forEach(store.deleteTrip) }
            }
        }
        .searchable(text: $query, prompt: Text("Dirección o lugar"))
        .onSubmit(of: .search) {
            let text = query
            dismiss()
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                await MapAssistant.shared.showResults(text: text, addAsStop: false)
            }
        }
        .navigationTitle("¿A dónde vamos?")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func go(_ place: SavedPlace) {
        Task { await NavigationEngine.shared.navigate(to: place) }
        dismiss()
    }
}

struct TripRow: View {
    let trip: TripRecord
    @ObservedObject private var store = MapStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(uiImage: Vehicle3D.showcaseImage(for: trip.vehicle, colorHex: trip.vehicle.defaultColor, size: 40))
                    .resizable().frame(width: 32, height: 32)
                Text("\(trip.startName) → \(trip.endName ?? "…")").font(.subheadline.weight(.semibold)).lineLimit(1)
            }
            HStack(spacing: 12) {
                Label(trip.startedAt.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
                Label(Duration.seconds(trip.duration).formatted(.time(pattern: .hourMinute)), systemImage: "clock")
                Label(store.unit.short(trip.distanceMeters), systemImage: "road.lanes")
            }
            .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Label("\(trip.coins)", systemImage: "circle.circle.fill").foregroundStyle(Color(hex: "#FFC300"))
                Label("\(trip.diamonds)", systemImage: "diamond.fill").foregroundStyle(Color(hex: "#3FD0FF"))
                Label("\(store.unit.speed(trip.maxSpeed)) \(store.unit.speedLabel) máx.", systemImage: "speedometer").foregroundStyle(.secondary)
            }
            .font(.caption.weight(.semibold))
        }
    }
}

// MARK: - Garaje (vehículos 3D y avatar)

struct GarageSheet: View {
    @ObservedObject private var store = MapStore.shared
    @ObservedObject private var purchases = PurchaseStore.shared
    @State private var showPaywall = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VehicleShowroom(kind: store.profile.vehicle, colorHex: store.profile.colorHex)
                    .frame(height: 240)
                    .background(LinearGradient(colors: [Color(hex: "#1C1C2E"), Color(hex: "#07070C")], startPoint: .top, endPoint: .bottom),
                                in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(alignment: .topLeading) {
                        Text(store.profile.vehicle.title).font(.headline).foregroundStyle(.white).padding(14)
                    }
                colorPicker
                ForEach(VehicleKind.Group.allCases, id: \.self) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.title).font(.headline)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(VehicleKind.allCases.filter { $0.group == group }) { kind in
                                    VehicleTile(kind: kind, colorHex: store.profile.colorHex, selected: store.profile.vehicle == kind,
                                                locked: !purchases.hasFullAccess && kind != .car) {
                                        if purchases.hasFullAccess || kind == .car {
                                            store.profile.vehicle = kind
                                        } else {
                                            showPaywall = true
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                driverSection
            }
            .padding()
        }
        .navigationTitle("Garaje")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showPaywall) { PaywallView() }
    }

    private var colorPicker: some View {
        HStack(spacing: 8) {
            ForEach(DriverProfile.colors, id: \.self) { hex in
                Circle()
                    .fill(Color(hex: hex))
                    .frame(width: 26, height: 26)
                    .overlay(Circle().strokeBorder(.primary, lineWidth: store.profile.colorHex == hex ? 3 : 0))
                    .onTapGesture { store.profile.colorHex = hex }
            }
        }
    }

    private var driverSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Conductor").font(.headline)
            TextField("Apodo", text: $store.profile.nickname)
                .textFieldStyle(.roundedBorder)
                .onChange(of: store.profile.nickname) { _, value in
                    if value.count > 20 { store.profile.nickname = String(value.prefix(20)) }
                }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 8) {
                ForEach(DriverProfile.avatars, id: \.self) { avatar in
                    Text(avatar)
                        .font(.system(size: 30))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(store.profile.avatar == avatar ? Color.accentColor.opacity(0.25) : .clear))
                        .onTapGesture { store.profile.avatar = avatar }
                }
            }
            Text("Tu apodo y avatar los ven otros conductores solo si activas «Mostrarme a otros conductores».")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct VehicleTile: View {
    let kind: VehicleKind
    let colorHex: String
    let selected: Bool
    let locked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(uiImage: Vehicle3D.showcaseImage(for: kind, colorHex: colorHex, size: 70))
                    .resizable().scaledToFit().frame(width: 76, height: 76)
                Text(kind.title).font(.caption.weight(.semibold)).lineLimit(1)
            }
            .padding(8)
            .frame(width: 100)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(.secondarySystemBackground)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2.5))
            .overlay(alignment: .topTrailing) {
                if locked { Image(systemName: "lock.fill").font(.caption).padding(6).foregroundStyle(.secondary) }
            }
        }
        .buttonStyle(PressableStyle())
        .foregroundStyle(.primary)
    }
}

// MARK: - Ajustes del mapa

struct MapSettingsSheet: View {
    @ObservedObject private var store = MapStore.shared

    var body: some View {
        Form {
            Section {
                Picker("Unidad de distancia", selection: $store.unit) {
                    ForEach(DistanceUnit.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("Se usa en los avisos de voz, la velocidad y las distancias del mapa.")
            }
            Section {
                Toggle("Manos libres: escuchar «Lets Go»", isOn: $store.handsFree)
                    .onChange(of: store.handsFree) { _, on in
                        if on { MapAssistant.shared.startHandsFree() } else { MapAssistant.shared.stopHandsFree() }
                    }
            } header: {
                Text("Asistente")
            } footer: {
                Text("Con el mapa abierto, di «Lets Go» y tu orden: «Lets Go, llévame a casa», «Lets Go, busca un restaurante», «Lets Go, agrega una parada en una gasolinera». El reconocimiento se hace en el iPhone cuando el idioma lo permite.")
            }
            Section {
                Toggle("Avisar cámaras de velocidad", isOn: $store.cameraAlerts)
                Toggle("Avisar semáforos", isOn: $store.trafficLightAlerts)
            } header: {
                Text("Cámaras y semáforos")
            } footer: {
                Text("Datos de OpenStreetMap (© colaboradores de OpenStreetMap, ODbL) y reportes de la comunidad.")
            }
            Section {
                Toggle("Avisar lugares cercanos", isOn: $store.nearbyAlerts)
                VStack(alignment: .leading) {
                    Text("Radio de aviso: \(store.unit.short(store.alertRadius))")
                    Slider(value: $store.alertRadius, in: 200...3_000, step: 100)
                }
            } header: {
                Text("Avisos")
            } footer: {
                Text("Gasolineras, restaurantes, hoteles y policía delante de ti.")
            }
            Section {
                VStack(alignment: .leading) {
                    Text("Una moneda cada \(store.unit.short(store.rewardSpacing))")
                    Slider(value: $store.rewardSpacing, in: 100...2_000, step: 50)
                }
            } header: {
                Text("Recompensas")
            } footer: {
                Text("Cada quinta recompensa es un diamante.")
            }
            Section {
                Toggle("Mostrarme a otros conductores", isOn: $store.shareLocation)
                    .onChange(of: store.shareLocation) { _, sharing in
                        if !sharing { Task { await LetsGoCloud.shared.hideMe() } }
                    }
                Toggle("Leer reportes y mensajes cercanos", isOn: $store.readCommunity)
                Toggle("Reproducir notas de voz al acercarme", isOn: $store.autoPlayAudio)
                if !store.blockedDrivers.isEmpty {
                    Button("Desbloquear \(store.blockedDrivers.count) conductores") { store.unblockAll() }
                }
            } header: {
                Text("Comunidad")
            } footer: {
                Text("Viene activado: otros conductores ven tu apodo, avatar, vehículo y posición aproximada mientras el mapa está abierto. Puedes ocultarte cuando quieras.")
            }
        }
        .navigationTitle("Ajustes del mapa")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - Normas de la comunidad (requisito de Apple para contenido de usuarios)

struct CommunityRulesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = MapStore.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Normas de la comunidad").font(.title2.weight(.bold))
                rule("hand.raised.fill", "Seguridad primero", "No escribas ni mires la pantalla mientras conduces. Usa la voz o pide ayuda a un pasajero.")
                rule("checkmark.shield.fill", "Reportes reales", "Reporta solo lo que ves en la vía. Los reportes falsos se eliminan.")
                rule("person.2.fill", "Respeto", "Sin insultos, acoso, contenido sexual, odio ni datos personales de otros.")
                rule("flag.fill", "Reporta y bloquea", "Puedes reportar mensajes y bloquear conductores. El equipo revisa los reportes en menos de 24 horas y expulsa a quien incumpla.")
                rule("clock.fill", "Dura 1 hora", "Mensajes, notas de voz y reportes desaparecen del mapa después de 1 hora.")
                Button {
                    store.acceptedRules = true
                    dismiss()
                } label: {
                    Text("Acepto las normas").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .padding(.top, 8)
            }
            .padding()
        }
    }

    private func rule(_ symbol: String, _ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(Color(hex: "#F23D5C")).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Detalle de un pin y de otro conductor

struct PinDetailSheet: View {
    let pin: MapPin
    let show: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = MapStore.shared
    @ObservedObject private var cloud = LetsGoCloud.shared

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    PinMarker(pin: pin)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.headline)
                        Text("\(pin.authorAvatar) \(pin.authorName) · quedan \(pin.minutesLeft) min").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let body = pin.body { Text(body).font(.body) }
                if let distance = NavigationEngine.shared.distance(to: pin.coordinate) {
                    Label(store.unit.short(distance), systemImage: "location.fill").foregroundStyle(.secondary)
                }
            }
            if pin.kind == .audio {
                Button { Task { await CommunityAnnouncer.shared.play(pin) } } label: {
                    Label("Escuchar nota de voz", systemImage: "play.circle.fill")
                }
            }
            if pin.kind == .incident {
                Section {
                    Button { Task { await cloud.vote(pin, stillThere: true); show(String(localized: "¡Gracias por confirmar!")); dismiss() } } label: {
                        Label("Sigue ahí (\(pin.confirmations))", systemImage: "hand.thumbsup.fill")
                    }
                    Button { Task { await cloud.vote(pin, stillThere: false); show(String(localized: "¡Gracias! Lo quitaremos si otros lo confirman")); dismiss() } } label: {
                        Label("Ya no está (\(pin.dismissals))", systemImage: "hand.thumbsdown.fill")
                    }
                }
            }
            Section {
                if pin.authorId == cloud.userId {
                    Button("Eliminar mi publicación", role: .destructive) {
                        Task { await cloud.deletePin(pin) }
                        dismiss()
                    }
                } else {
                    Button("Reportar contenido inapropiado", role: .destructive) {
                        Task { await cloud.report(pin, reason: "inappropriate") }
                        show(String(localized: "Reporte enviado. El equipo lo revisará."))
                        dismiss()
                    }
                    Button("Bloquear a \(pin.authorName)", role: .destructive) {
                        store.block(pin.authorId)
                        show(String(localized: "Conductor bloqueado"))
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var title: String {
        switch pin.kind {
        case .incident:
            guard let kind = pin.incident else { return String(localized: "Reporte") }
            return [kind.title, kind.subtypeTitle(pin.subtype)].compactMap { $0 }.joined(separator: " · ")
        case .chat: return String(localized: "Mensaje")
        case .audio: return String(localized: "Nota de voz")
        }
    }
}

struct DriverSheet: View {
    let driver: NearbyDriver
    let show: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = MapStore.shared

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image(uiImage: Vehicle3D.showcaseImage(for: driver.vehicle, colorHex: driver.colorHex, size: 70))
                        .resizable().frame(width: 70, height: 70)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(driver.avatar) \(driver.nickname)").font(.title3.weight(.bold))
                        Text(driver.vehicle.title).foregroundStyle(.secondary)
                        Text("\(store.unit.speed(driver.speed)) \(store.unit.speedLabel)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("Enviar saludo") {
                ForEach(Greeting.options, id: \.emoji) { option in
                    Button {
                        Task {
                            do {
                                try await LetsGoCloud.shared.greet(driver, emoji: option.emoji)
                                show(String(localized: "Saludo enviado"))
                            } catch {
                                show(error.localizedDescription)
                            }
                        }
                        dismiss()
                    } label: {
                        Text("\(option.emoji)  \(GameLanguage.current.t(option.es, option.en))")
                    }
                    .foregroundStyle(.primary)
                }
            }
            Section {
                Button("Bloquear a \(driver.nickname)", role: .destructive) {
                    store.block(driver.id)
                    show(String(localized: "Conductor bloqueado"))
                    dismiss()
                }
            }
        }
        .navigationTitle(driver.nickname)
        .navigationBarTitleDisplayMode(.inline)
    }
}
