import MapKit
import SwiftUI

/// Contenido de cada hoja de Let's Go Maps.
struct MapSheetContent: View {
    let sheet: LetsGoMapView.MapSheet
    @ObservedObject var recorder: AudioNoteRecorder
    let show: (String) -> Void
    /// Abre un reporte desde el historial.
    let open: (MapPin) -> Void
    /// Desde «Más»: abrir otra hoja.
    var switchTo: (LetsGoMapView.MapSheet) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss

    /// Hojas sin botón propio de cerrar.
    private var needsClose: Bool {
        switch sheet {
        case .helpChat, .tolls, .shareConsent, .sos, .sosDriver: false
        default: true
        }
    }

    var body: some View {
        NavigationStack {
            content.toolbar {
                if needsClose {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").symbolRenderingMode(.hierarchical).foregroundStyle(Color.secondary) }
                            .accessibilityLabel(Text("Cerrar"))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch sheet {
        case .report: ReportSheet(show: show, recorder: recorder)
        case .chat: ChatSheet(show: show)
        case .search: ServiceSearchSheet()
        case .places: PlacesSheet()
        case .garage: GarageSheet()
        case .weather: WeatherScreen().navigationTitle("Tiempo").navigationBarTitleDisplayMode(.inline)
        case .settings: MapSettingsSheet()
        case .rules: CommunityRulesSheet()
        case .help: HelpRequestSheet(show: show)
        case .helpChat(let pin): HelpChatSheet(pin: pin, recorder: recorder, show: show)
        case .expenses: ExpensesView().navigationTitle("Gastos").navigationBarTitleDisplayMode(.inline)
        case .calendar: CalendarView().navigationTitle("Calendario").navigationBarTitleDisplayMode(.inline)
        case .history: ReportHistorySheet(open: open)
        case .tolls: TollsSheet()
        case .pin(let pin): PinDetailSheet(pin: pin, show: show)
        case .driver(let driver): DriverSheet(driver: driver, show: show)
        case .more: MapMoreSheet(recorder: recorder, show: show, switchTo: switchTo)
        case .shareConsent: ShareConsentSheet()
        case .inbox: InboxView()
        case .sos: SOSSheet(show: show)
        case .sosDriver(let driver): SOSDriverSheet(driver: driver, show: show)
        }
    }
}

// MARK: - Reportar

struct ReportSheet: View {
    let show: (String) -> Void
    @ObservedObject var recorder: AudioNoteRecorder
    @Environment(\.dismiss) private var dismiss
    @State private var kind: IncidentKind?
    @State private var writing = false
    @State private var sending = false
    /// «Ayuda en la vía» abre la solicitud completa: qué pasó y qué servicio (grúa, ambulancia, policía, talleres).
    @State private var askingHelp = false

    /// Tres columnas fijas: caben todos los tipos, el mensaje de texto y el reporte de voz sin desplazarse.
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 3)

    var body: some View {
        if writing {
            ChatSheet(show: show)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Atrás") { withAnimation { writing = false } } } }
        } else if askingHelp {
            Group {
                // Ya hay una solicitud activa: se sigue esa (proveedor asignado, chat) en vez de crear otra.
                if let mine = LetsGoCloud.shared.myHelp {
                    HelpChatSheet(pin: mine, recorder: recorder, show: show)
                } else {
                    HelpRequestSheet(show: show)
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Atrás") { withAnimation { askingHelp = false } } } }
        } else {
            incidents
        }
    }

    private var incidents: some View {
        ScrollView {
            if let kind {
                subtypes(for: kind)
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(IncidentKind.allCases.filter { $0 != .help && $0 != .trafficLight }) { item in
                        Button {
                            withAnimation(.snappy) {
                                if item == .roadside { askingHelp = true } else { kind = item }
                            }
                        } label: { IncidentTile(kind: item) }
                            .buttonStyle(PressableStyle())
                    }
                    Button { withAnimation(.snappy) { writing = true } } label: {
                        VStack(spacing: 8) {
                            Image(systemName: "text.bubble.fill")
                                .font(.system(size: 26, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 64, height: 64)
                                .background(Color(hex: "#5E5CE6").gradient, in: Circle())
                            Text("Mensaje").font(.footnote.weight(.semibold)).foregroundStyle(Color.primary)
                        }
                    }
                    .buttonStyle(PressableStyle())
                    // Reporte de voz: mantener presionado para grabar (se publica donde estás por 1 hora).
                    VStack(spacing: 8) {
                        VoiceNoteButton(recorder: recorder, size: 64) { file in
                            guard let file, let location = NavigationEngine.shared.location else { return }
                            Task {
                                do {
                                    try await LetsGoCloud.shared.publishAudio(file, at: location.coordinate)
                                    show(String(localized: "Nota de voz publicada por 1 hora"))
                                    dismiss()
                                } catch {
                                    show(error.localizedDescription)
                                }
                            }
                        }
                        .frame(width: 68, height: 68)
                        .disabled(!MapStore.shared.acceptedRules || !LetsGoCloud.shared.isConfigured)
                        Text(recorder.isRecording ? "Grabando… suelta" : "Reporte de voz").font(.footnote.weight(.semibold)).foregroundStyle(Color.primary)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Text("Mantén presionado").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .padding()
            }
        }
        .navigationTitle(kind?.title ?? String(localized: "Reportar"))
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
                        ReportIcon(kind: kind, subtype: subtype.id, size: 34)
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
            ReportIcon(kind: kind, size: 52)
                .frame(width: 68, height: 68)
                .background(Color(hex: kind.colorHex).opacity(0.14), in: Circle())
            Text(kind.title).font(.footnote.weight(.semibold)).foregroundStyle(.primary).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7)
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
    @State private var query = ""

    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 10)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(ServiceKind.sortedByTitle) { service in
                    Button { search(service) } label: { ServiceTile(service: service) }
                        .buttonStyle(PressableStyle())
                }
            }
            .padding(16)
        }
        .searchable(text: $query, prompt: Text("Buscar cerca: montallantas, hotel…"))
        .onSubmit(of: .search) { searchText() }
        .navigationTitle("Servicios cerca")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func search(_ service: ServiceKind) {
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            await MapAssistant.shared.showResults(service: service, addAsStop: NavigationEngine.shared.routeTarget != nil)
        }
    }

    private func searchText() {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        if let service = ServiceKind.match(text) { return search(service) }
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            await MapAssistant.shared.showResults(text: text, addAsStop: NavigationEngine.shared.routeTarget != nil)
        }
    }
}

/// Icono 3D del servicio (Microsoft Fluent Emoji, licencia MIT).
struct ServiceIcon: View {
    let service: ServiceKind
    var size: CGFloat = 46

    var body: some View {
        Image("service-\(service.rawValue)")
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.18), radius: 4, y: 3)
            .accessibilityHidden(true)
    }
}

struct ServiceTile: View {
    let service: ServiceKind

    var body: some View {
        VStack(spacing: 6) {
            ServiceIcon(service: service, size: 52)
            Text(service.title).font(.caption.weight(.semibold)).foregroundStyle(Color.primary).lineLimit(1).minimumScaleFactor(0.7)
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
                    .foregroundStyle(.yellow)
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
    /// Sugerencias mientras se escribe (tipo Waze): lugares cercanos, direcciones, Hogar, favoritos y recientes.
    @StateObject private var search = DestinationSearch()
    @State private var confirmClear = false
    /// Dictar el destino (como el micrófono de Waze o Google Maps).
    @StateObject private var voice = VoiceEngine()
    @State private var dictating = false

    /// Atajos con el campo vacío.
    private let quickServices: [ServiceKind] = [.gasStation, .restaurant, .parking, .atm, .pharmacy, .supermarket, .hospital, .carWash]

    var body: some View {
        List {
            Section {
                Button { dictate() } label: {
                    HStack(spacing: 12) {
                        Image(systemName: dictating ? "waveform" : "mic.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Color(hex: "#0A84FF").gradient, in: Circle())
                            .symbolEffect(.variableColor.iterative, isActive: dictating)
                        Text(dictating ? "Te escucho… di el destino" : "Decir el destino")
                            .font(.headline).foregroundStyle(Color.primary)
                    }
                }
                .disabled(dictating)
            }
            if search.query.trimmingCharacters(in: .whitespaces).isEmpty {
                quickSection
                if !search.recentSearches.isEmpty {
                    Section {
                        ForEach(search.recentSearches, id: \.self) { text in
                            Button { search.query = text } label: {
                                Label(text, systemImage: "clock.arrow.circlepath").foregroundStyle(Color.primary)
                            }
                        }
                    } header: {
                        HStack {
                            Text("Búsquedas recientes")
                            Spacer()
                            Button("Borrar") { withAnimation { search.clearRecentSearches() } }.font(.caption)
                        }
                    }
                }
            } else {
                suggestionSections
            }
            Section {
                if let home = store.home {
                    Button { go(home) } label: {
                        Label { VStack(alignment: .leading) { Text("Hogar").font(.headline).foregroundStyle(Color.primary); Text(home.address).font(.caption).foregroundStyle(Color.secondary) } }
                        icon: { Image(systemName: "house.fill").foregroundStyle(.green) }
                    }
                }
                Button {
                    Task {
                        guard let location = NavigationEngine.shared.location else { return }
                        let name = await NavigationEngine.shared.placeName(location) ?? String(localized: "Mi ubicación")
                        store.setHome(SavedPlace(name: name, address: name, coordinate: location.coordinate))
                    }
                } label: {
                    Label(store.home == nil ? "Fijar Hogar aquí" : "Cambiar Hogar a mi ubicación", systemImage: "house.badge.plus")
                        .foregroundStyle(Color.primary)
                }
                Button {
                    Task {
                        guard let location = NavigationEngine.shared.location else { return }
                        let name = await NavigationEngine.shared.placeName(location) ?? String(localized: "Lugar guardado")
                        store.addFavorite(SavedPlace(name: name, address: name, coordinate: location.coordinate))
                    }
                } label: {
                    Label("Guardar mi ubicación en favoritos", systemImage: "star.circle")
                        .foregroundStyle(Color.primary)
                }
            } header: {
                Text("Hogar")
            } footer: {
                Text("Desliza un resultado de búsqueda para fijarlo como Hogar.")
            }
            Section("Favoritos") {
                if store.favorites.isEmpty {
                    Text("Toca ☆ en un resultado para guardarlo.").foregroundStyle(Color.secondary)
                }
                ForEach(store.favorites) { place in
                    Button { go(place) } label: {
                        Label { VStack(alignment: .leading) { Text(place.name).font(.headline).foregroundStyle(Color.primary); Text(place.address).font(.caption).foregroundStyle(Color.secondary) } }
                        icon: { Image(systemName: "star.fill").foregroundStyle(.yellow) }
                    }
                }
                .onDelete { offsets in offsets.map { store.favorites[$0].id }.forEach(store.removeFavorite) }
            }
            Section {
                if store.trips.isEmpty {
                    Text("Tus viajes aparecerán aquí con su duración y distancia.").foregroundStyle(Color.secondary)
                }
                ForEach(store.trips) { trip in
                    NavigationLink { TripDetailView(trip: trip) { place in go(place) } } label: { TripRow(trip: trip) }
                        // Deslizar a la derecha: volver a ir a ese destino.
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            if let place = Self.destination(of: trip) {
                                Button { go(place) } label: { Label("Ir", systemImage: "arrow.triangle.turn.up.right.diamond.fill") }
                                    .tint(Color(hex: "#1A5CFF"))
                            }
                        }
                }
                    .onDelete { offsets in offsets.map { store.trips[$0].id }.forEach(store.deleteTrip) }
            } header: {
                HStack {
                    Text("Historial de viajes")
                    Spacer()
                    if !store.trips.isEmpty {
                        Button("Borrar todo", role: .destructive) { confirmClear = true }.font(.caption)
                    }
                }
            } footer: {
                if !store.trips.isEmpty {
                    Text("Desliza a la derecha para volver a ir; a la izquierda para borrar.")
                }
            }
        }
        .searchable(text: $search.query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Dirección, lugar o negocio"))
        .onDisappear { voice.stop() }
        .confirmationDialog("¿Borrar todo el historial?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Borrar viajes y búsquedas", role: .destructive) {
                withAnimation {
                    store.clearTrips()
                    search.clearRecentSearches()
                }
            }
        } message: {
            Text("Se borran todos tus viajes guardados y las búsquedas recientes de este iPhone. No se puede deshacer.")
        }
        .onSubmit(of: .search) {
            let text = search.query
            search.remember(text)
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

    /// A dónde fue ese viaje: el destino planeado o, si no hubo, donde terminó.
    static func destination(of trip: TripRecord) -> SavedPlace? {
        if let planned = trip.plannedPlace { return planned }
        guard let lat = trip.endLatitude, let lng = trip.endLongitude else { return nil }
        let name = trip.endName ?? String(localized: "Destino")
        return SavedPlace(name: name, address: name, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng))
    }

    private var quickSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(quickServices) { service in
                        Button { searchService(service) } label: {
                            VStack(spacing: 4) {
                                ServiceIcon(service: service, size: 40)
                                Text(service.title).font(.caption2.weight(.semibold)).foregroundStyle(Color.primary).lineLimit(1)
                            }
                            .frame(width: 74)
                        }
                        .buttonStyle(PressableStyle())
                    }
                }
                .padding(.vertical, 4)
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
        }
    }

    @ViewBuilder
    private var suggestionSections: some View {
        let mine = search.localMatches(store: store)
        if !mine.isEmpty {
            Section("Tus lugares") {
                ForEach(mine) { place in
                    Button { go(place) } label: {
                        Label { VStack(alignment: .leading) { Text(place.name).font(.headline).foregroundStyle(Color.primary); Text(place.address).font(.caption).foregroundStyle(Color.secondary).lineLimit(1) } }
                        icon: { Image(systemName: place.isHome ? "house.fill" : (store.isFavorite(place.coordinate) ? "star.fill" : "clock")).foregroundStyle(place.isHome ? .green : .orange) }
                    }
                }
            }
        }
        Section {
            ForEach(search.suggestions) { suggestion in
                Button { pick(suggestion) } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(suggestion.title).font(.headline).foregroundStyle(Color.primary).lineLimit(1)
                            if !suggestion.subtitle.isEmpty {
                                Text(suggestion.subtitle).font(.caption).foregroundStyle(Color.secondary).lineLimit(1)
                            }
                        }
                    } icon: { Image(systemName: "mappin.circle.fill").foregroundStyle(Color(hex: "#FF3B30")) }
                }
                .disabled(search.resolving)
            }
            // Buscar todo lo que coincide (lista en el mapa).
            Button {
                let text = search.query
                search.remember(text)
                dismiss()
                Task {
                    try? await Task.sleep(for: .milliseconds(600))
                    await MapAssistant.shared.showResults(text: text, addAsStop: false)
                }
            } label: {
                Label("Buscar «\(search.query)» en el mapa", systemImage: "magnifyingglass").foregroundStyle(Color.accentColor)
            }
        } header: {
            Text("Sugerencias")
        }
    }

    /// Escucha el destino y lo pone en la búsqueda (aparecen las sugerencias).
    private func dictate() {
        dictating = true
        Task {
            await voice.prepare(language: GameLanguage.current)
            let heard = await voice.listen(timeout: 8)
            voice.stop()
            dictating = false
            if let heard, !heard.isEmpty {
                // «Llévame a…», «vamos a…» no son parte del lugar.
                let place = MapAssistant.destinationQuery(from: heard)
                search.query = place.isEmpty ? heard : place
            }
        }
    }

    private func pick(_ suggestion: DestinationSearch.Suggestion) {
        Task {
            guard let item = await search.resolve(suggestion) else { return }
            go(SavedPlace(item: item))
        }
    }

    private func searchService(_ service: ServiceKind) {
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            await MapAssistant.shared.showResults(service: service, addAsStop: NavigationEngine.shared.routeTarget != nil)
        }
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
                Text("\(trip.startName) → \(trip.plannedName ?? trip.endName ?? "…")").font(.subheadline.weight(.semibold)).lineLimit(1)
            }
            HStack(spacing: 12) {
                Label(trip.startedAt.formatted(date: .abbreviated, time: .shortened), systemImage: "calendar")
                Label(Duration.seconds(trip.duration).formatted(.time(pattern: .hourMinute)), systemImage: "clock")
                Label(store.unit.short(trip.distanceMeters), systemImage: "road.lanes")
            }
            .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                if RemoteConfigStore.shared.config.rewards.enabled {
                    Label("\(trip.coins)", systemImage: "circle.circle.fill").foregroundStyle(Color(hex: "#FFC300"))
                    Label("\(trip.diamonds)", systemImage: "diamond.fill").foregroundStyle(Color(hex: "#3FD0FF"))
                }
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
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle("Garaje")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showPaywall) { PaywallView() }
    }

    /// Cuadrícula que se acomoda al ancho: en una sola fila los 12 colores desbordaban la pantalla.
    /// Grupo de avatares 3D; el elegido se marca con un anillo.
    private func avatarGroup(_ title: LocalizedStringKey, _ keys: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 50, maximum: 64), spacing: 6)], spacing: 8) {
                ForEach(keys.map { "f:" + $0 }, id: \.self) { avatar in
                    let selected = store.profile.avatar == avatar
                    DriverAvatarView(avatar: avatar, size: 42)
                        .padding(4)
                        .background(Circle().fill(selected ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.08)))
                        .overlay(Circle().strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2.5))
                        .frame(maxWidth: .infinity)
                        .contentShape(Circle())
                        .onTapGesture { store.profile.avatar = avatar }
                        .accessibilityLabel(Text(DriverAvatar.emoji(avatar)))
                        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                }
            }
        }
    }

    private var colorPicker: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 34, maximum: 44), spacing: 8)], spacing: 8) {
            ForEach(DriverProfile.colors, id: \.self) { hex in
                Circle()
                    .fill(Color(hex: hex))
                    .frame(width: 30, height: 30)
                    .overlay(Circle().strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1))
                    .overlay(Circle().strokeBorder(.primary, lineWidth: store.profile.colorHex == hex ? 3 : 0))
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .contentShape(Rectangle())
                    .onTapGesture { store.profile.colorHex = hex }
                    .accessibilityAddTraits(store.profile.colorHex == hex ? [.isButton, .isSelected] : .isButton)
            }
        }
    }

    private var driverSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Conductor").font(.headline)
            NavigationLink { AccountView() } label: {
                HStack(spacing: 12) {
                    DriverAvatarView(avatar: store.profile.avatar, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(LetsGoCloud.shared.email ?? String(localized: "Asocia tu correo")).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)
                            .lineLimit(1).truncationMode(.middle)
                        Label("\(LetsGoCloud.shared.myStars) estrellas", systemImage: "star.fill").font(.caption).foregroundStyle(Color(hex: "#E0A800"))
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Color.secondary)
                }
                .padding(12)
                .background(Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            TextField("Apodo", text: $store.profile.nickname)
                .textFieldStyle(.roundedBorder)
                .onChange(of: store.profile.nickname) { _, value in
                    if value.count > 20 { store.profile.nickname = String(value.prefix(20)) }
                }
            Text("Avatar").font(.subheadline.weight(.semibold))
            avatarGroup("Personas", DriverProfile.avatarPeople)
            avatarGroup("Oficios", DriverProfile.avatarJobs)
            avatarGroup("Divertidos", DriverProfile.avatarFun)
            Text("Vehículo").font(.subheadline.weight(.semibold))
            HStack(spacing: 8) {
                TextField("Placa (ABC123)", text: Binding(
                    get: { store.profile.plate ?? "" },
                    set: { store.profile.plate = String($0.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(7)) }))
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .frame(maxWidth: .infinity)
                TextField("Marca", text: Binding(get: { store.profile.brand ?? "" }, set: { store.profile.brand = String($0.prefix(30)) }))
                    .frame(maxWidth: .infinity)
            }
            .textFieldStyle(.roundedBorder)
            PicoYPlacaStatus(profile: store.profile)
            Text("La placa y la marca solo se guardan en este iPhone para avisarte del pico y placa. Tu apodo, avatar y vehículo los ven otros conductores si activas «Mostrarme a otros conductores».")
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
    @ObservedObject private var cloud = LetsGoCloud.shared

    var body: some View {
        Form {
            Section {
                NavigationLink { ServiceProviderView() } label: {
                    HStack(spacing: 12) {
                        Image(cloud.myProvider?.service.imageName ?? "help-svc-tow").resizable().scaledToFit().frame(width: 34, height: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(cloud.myProvider == nil ? "Soy proveedor de servicio" : "Mi registro de proveedor")
                            if let mine = cloud.myProvider {
                                Text(mine.onDuty ? "En servicio · \(mine.service.title)" : "Fuera de servicio · \(mine.service.title)")
                                    .font(.caption).foregroundStyle(mine.onDuty ? Color(hex: "#1E9E4A") : Color.secondary)
                            }
                        }
                    }
                }
            } header: {
                Text("Servicios de ayuda")
            } footer: {
                Text("Grúas, ambulancias, policía y talleres de carro o moto: regístrate para recibir las solicitudes de ayuda cercanas.")
            }
            Section {
                Picker("Unidad de distancia", selection: $store.unit) {
                    ForEach(DistanceUnit.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                Text("Se usa en los avisos de voz, la velocidad y las distancias del mapa.")
            }
            Section {
                Toggle("Manos libres: escuchar «Go» o «Let's Go»", isOn: $store.handsFree)
                    .onChange(of: store.handsFree) { _, on in
                        if on { MapAssistant.shared.startHandsFree() } else { MapAssistant.shared.stopHandsFree() }
                        HomeAssistant.shared.handsFreeChanged()
                    }
            } header: {
                Text("Asistente")
            } footer: {
                Text("Di «Go», «Hey Go» o «Let's Go» y tu orden: «Go, llévame a casa», «Hey Go, busca un restaurante», «Let's Go, agrega una parada en una gasolinera». El reconocimiento se hace en el iPhone cuando el idioma lo permite.")
            }
            Section {
                Picker("Voz", selection: $store.voiceMode) {
                    ForEach(VoiceMode.allCases) { Text($0.title).tag($0) }
                }
                Picker("Modo del mapa", selection: $store.appearance) {
                    ForEach(MapAppearance.allCases) { Text($0.title).tag($0) }
                }
                Picker("Tipo de mapa", selection: $store.mapType) {
                    ForEach(MapType.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Mapa en 3D", isOn: $store.map3D)
                Toggle("Efecto de lluvia", isOn: $store.rainEffect)
                Toggle("Tráfico en vivo", isOn: $store.showTraffic)
            } footer: {
                Text("Colorea las vías según el tráfico de Apple Maps, ajusta la hora de llegada y busca otra ruta si hay demoras. Necesita internet y no está disponible en todas las zonas.")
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
                Text("Viene desactivado. Si lo activas, otros conductores ven tu apodo, avatar, vehículo y posición aproximada mientras el mapa está abierto. Puedes ocultarte cuando quieras.")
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
                        Text("\(DriverAvatar.emoji(pin.authorAvatar)) \(pin.authorName) · quedan \(pin.minutesLeft) min").font(.caption).foregroundStyle(.secondary)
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
                        Text("\(DriverAvatar.emoji(driver.avatar)) \(driver.nickname)").font(.title3.weight(.bold))
                        if let stars = LetsGoCloud.shared.driverStars[driver.id], stars > 0 {
                            Label("\(stars) estrellas de reconocimiento", systemImage: "star.fill").font(.caption).foregroundStyle(Color(hex: "#E0A800"))
                        }
                        Text(driver.vehicle.title).foregroundStyle(.secondary)
                        Text("\(store.unit.speed(driver.speed)) \(store.unit.speedLabel)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Button {
                    Task {
                        do {
                            try await LetsGoCloud.shared.giveStar(to: driver.id, for: nil)
                            show(String(localized: "Estrella enviada a \(driver.nickname)"))
                        } catch {
                            show(error.localizedDescription)
                        }
                    }
                    dismiss()
                } label: {
                    Label { Text("Enviar una estrella de reconocimiento") } icon: { Image("report-star").resizable().scaledToFit() }
                }
            } footer: {
                Text("Para agradecer a quien te ayudó en la vía.")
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
                NavigationLink {
                    ChatThreadView(otherId: driver.id, otherName: driver.nickname, otherAvatar: driver.avatar)
                } label: {
                    Label("Enviar mensaje a \(driver.nickname)", systemImage: "bubble.left.and.bubble.right.fill")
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

// MARK: - Más (lo que no se usa manejando)

/// Lo secundario del mapa, con botones grandes: voz, tipo de mapa, 3D, tráfico, mensaje, mis reportes y ajustes.
struct MapMoreSheet: View {
    @ObservedObject var recorder: AudioNoteRecorder
    let show: (String) -> Void
    let switchTo: (LetsGoMapView.MapSheet) -> Void
    @ObservedObject private var store = MapStore.shared
    @ObservedObject private var engine = NavigationEngine.shared
    @ObservedObject private var cloud = LetsGoCloud.shared
    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Voz").font(.headline)
                    Picker("Voz", selection: $store.voiceMode) {
                        ForEach(VoiceMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Mapa").font(.headline)
                    Picker("Tipo de mapa", selection: $store.mapType) {
                        ForEach(MapType.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Mapa en 3D", isOn: $store.map3D)
                    Toggle("Tráfico en vivo", isOn: $store.showTraffic)
                }
                LazyVGrid(columns: columns, spacing: 12) {
                    Button { switchTo(.garage) } label: { tile("Garaje", "car.side.fill", Color(hex: "#F23D5C")) }
                    Button { switchTo(.history) } label: { tile("Mis reportes", "clock.arrow.circlepath", Color(hex: "#FF9F0A")) }
                    Button { switchTo(.settings) } label: { tile("Ajustes", "gearshape.fill", Color(hex: "#5B6475")) }
                }
                .buttonStyle(PressableStyle())
            }
            .padding(20)
        }
        .navigationTitle("Más")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func tile(_ title: LocalizedStringKey, _ symbol: String, _ color: Color) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 96)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Consentimiento para mostrarse a otros conductores

struct ShareConsentSheet: View {
    @ObservedObject private var store = MapStore.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "person.2.wave.2.fill")
                .font(.system(size: 44, weight: .semibold))
                .foregroundStyle(Color(hex: "#1A5CFF"))
                .padding(.top, 24)
            Text("¿Quieres que otros conductores te vean?").font(.title3.weight(.bold)).multilineTextAlignment(.center)
            Text("Verán tu apodo, avatar, vehículo y posición aproximada mientras el mapa esté abierto, para saludarte o ayudarte en la vía. Nunca tu nombre, placa ni correo. Puedes cambiarlo en Ajustes del mapa.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            VStack(spacing: 10) {
                Button {
                    store.shareLocation = true
                    dismiss()
                } label: {
                    Text("Sí, mostrarme").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                Button {
                    store.shareLocation = false
                    dismiss()
                } label: {
                    Text("Ahora no").font(.headline).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 20)
    }
}
