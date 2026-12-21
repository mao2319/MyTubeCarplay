import Combine
import MapKit
import SwiftUI

/// Let's Go Maps: mapa interactivo con el vehículo 3D del conductor, ruta con voz, recompensas,
/// avisos cercanos y la comunidad (reportes, mensajes, notas de voz y saludos fijados 1 hora).
struct LetsGoMapView: View {
    /// En CarPlay se muestra sin hojas ni botones táctiles (se controla con los botones del auto).
    var isCar = false

    @ObservedObject private var engine = NavigationEngine.shared
    @ObservedObject private var store = MapStore.shared
    @ObservedObject private var cloud = LetsGoCloud.shared
    @ObservedObject private var assistant = MapAssistant.shared
    @ObservedObject private var road = RoadFeatures.shared
    @ObservedObject private var remote = RemoteConfigStore.shared
    @ObservedObject private var weather = WeatherStore.shared
    /// Avisos que el conductor quitó deslizando.
    @State private var dismissedInstruction: String?
    @State private var dismissedHelp: UUID?
    /// Para el modo día/noche automático.
    @State private var clock = Date()
    @StateObject private var recorder = AudioNoteRecorder()
    @Environment(\.dismiss) private var dismiss

    @State private var position: MapCameraPosition = .automatic
    /// Última cámara visible (para mover o acercar desde CarPlay sin pantalla táctil).
    @State private var lastCamera: MapCamera?
    @ObservedObject private var carControl = CarMapControl.shared
    @State private var cameraHeading: Double = 0
    @State private var cameraPitch: Double = 0
    @State private var roadItems: [CameraClusters.Item] = []
    @State private var mapHeight: CLLocationDistance = 1_000
    @State private var mapRegion: MKCoordinateRegion?
    /// La cámara sigue al vehículo hasta que el usuario mueve el mapa.
    @State private var following = true
    /// Posición del vehículo en pantalla: se anima junto con la cámara para que no salte.
    @State private var carCoordinate: CLLocationCoordinate2D?
    /// Punto que el conductor tocó en el mapa (para ir hasta ahí).
    @State private var droppedPin: DroppedPin?
    /// Rumbo del vehículo: el de la vía cuando va sobre la ruta (no tiembla con la brújula).
    @State private var carHeading: Double?
    /// Límite de velocidad de la vía (velocímetro tipo Waze).
    @ObservedObject private var speedLimit = SpeedLimitStore.shared
    /// La vía por la que va (etiqueta bajo el vehículo).
    @ObservedObject private var streets = StreetNameStore.shared

    /// La etiqueta de la vía: navegando o en movimiento (se oculta tras un minuto detenido).
    private var showsStreet: Bool {
        engine.routeTarget != nil || Date().timeIntervalSince(streets.lastMoved) < 60
    }
    @State private var sheet: MapSheet?
    @ObservedObject private var radio = WalkieTalkieStore.shared
    @State private var radioReport: VoiceReport?
    @State private var showRadio = false
    @State private var toast: String?
    @Namespace private var mapScope

    enum MapSheet: Identifiable {
        case report, chat, search, places, garage, settings, rules, help, tolls, expenses, calendar, history, more, shareConsent, inbox, sos, weather
        case pin(MapPin), driver(NearbyDriver), helpChat(MapPin), sosDriver(NearbyDriver)
        var id: String {
            switch self {
            case .pin(let pin): "pin-\(pin.id)"
            case .driver(let driver): "driver-\(driver.id)"
            case .helpChat(let pin): "help-\(pin.id)"
            case .sosDriver(let driver): "sos-\(driver.id)"
            default: "\(self)"
            }
        }
    }

    var body: some View {
        ZStack {
            // Tocar el mapa: pin y «Ir aquí» (como Apple Maps).
            MapReader { proxy in
                mapLayer
                    .onTapGesture { point in
                        guard !isCar, let coordinate = proxy.convert(point, from: .local) else { return }
                        dropPin(at: coordinate)
                    }
            }
                .sheet(item: $radioReport) { report in
                    ReportBottomSheet(radio: radio, reportId: report.id) { target in
                        radioReport = nil
                        guard let coordinate = target.coordinate else { return }
                        Task { await engine.navigate(to: SavedPlace(name: target.category.title, address: target.city, coordinate: coordinate)) }
                    }
                }
            if let rain = rainIntensity {
                RainOverlay(intensity: rain).transition(.opacity)
            }
            overlays
            if let pin = droppedPin {
                DroppedPinCard(pin: pin, navigating: engine.routeTarget != nil,
                               go: { goToDroppedPin(addStop: false) },
                               addStop: { goToDroppedPin(addStop: true) },
                               close: { withAnimation(.spring(duration: 0.3)) { droppedPin = nil } })
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 110)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .zIndex(3)
            }
        }
        .animation(.spring(duration: 0.3), value: droppedPin?.id)
        .animation(.easeInOut(duration: 1), value: rainIntensity)
        .environment(\.colorScheme, store.appearance.isNight(at: clock) ? .dark : .light)
        .onReceive(Timer.publish(every: 60, on: .main, in: .common).autoconnect()) { clock = $0 }
        .mapScope(mapScope)
        .onAppear {
            engine.start()
            // Mapa abierto: si el conductor se deja ver, sigue visible al salir de la app.
            if !isCar { engine.mapInUse = true }
            CommunityAnnouncer.shared.attach()
            cloud.start()
            RoadFeatures.shared.start()
            // Ubicación compartida: apagada por defecto; se pregunta una vez con su explicación.
            if !store.shareLocation && !store.sharingNoticeShown && !isCar {
                store.sharingNoticeShown = true
                Task {
                    try? await Task.sleep(for: .seconds(2.5))
                    if sheet == nil { sheet = .shareConsent }
                }
            }
            Task {
                try? await Task.sleep(for: .seconds(1))
                assistant.greet()
                assistant.startHandsFree()
            }
        }
        .onDisappear {
            // La ruta y el viaje siguen activos (y guardados) aunque se cierre el mapa.
            if !isCar { engine.mapInUse = false }
            assistant.cancel()
            assistant.stopHandsFree()
            // Con una solicitud de ayuda activa se siguen recibiendo mensajes.
            if cloud.myHelp == nil { cloud.stop() }
            RoadFeatures.shared.stop()
            engine.stopIfIdle()
        }
        .onChange(of: assistant.wantsToLeave) { _, leave in
            guard leave else { return }
            assistant.wantsToLeave = false
            dismiss()
        }
        .onChange(of: assistant.wantsHelp) { _, wants in
            guard wants else { return }
            assistant.wantsHelp = false
            if !isCar { openHelp() }
        }
        .onChange(of: assistant.wantsSOS) { _, wants in
            guard wants else { return }
            assistant.wantsSOS = false
            if !isCar { sheet = .sos }
        }
        .onChange(of: sheet?.id) { _, id in
            // Gastos y las conversaciones usan el micrófono.
            let usesMicrophone = id.map { $0 == "expenses" || $0 == "places" || $0.hasPrefix("sos") || $0.hasPrefix("help-") } ?? false
            if usesMicrophone { assistant.stopHandsFree() } else if !isCar { assistant.startHandsFree() }
        }
        .sheet(item: $sheet) { sheet in
            MapSheetContent(sheet: sheet, recorder: recorder, show: { message in show(message) }, open: { pin in openFromHistory(pin) },
                            switchTo: { next in switchSheet(to: next) })
                .presentationDetents(detents(for: sheet))
                .presentationDragIndicator(.visible)
        }
    }

    private func detents(for sheet: MapSheet) -> Set<PresentationDetent> {
        switch sheet {
        case .pin, .driver, .chat, .shareConsent: [.medium]
        // Reportar: todas las opciones a la vista (incluidos texto y voz).
        case .report: [.large]
        case .garage, .places, .search, .settings, .help, .helpChat, .expenses, .history, .calendar, .inbox: [.large]
        default: [.medium, .large]
        }
    }

    // MARK: - Mapa

    private var mapLayer: some View {
        Map(position: $position, interactionModes: .all, scope: mapScope) {
            routeContent
            roadContent
            collectiblesContent
            pinsContent
            radioContent
            driversContent
            providerContent
            selfContent
            if let pin = droppedPin {
                Marker(pin.name, systemImage: "mappin", coordinate: pin.coordinate).tint(Color(hex: "#FF3B30"))
            }
        }
        .mapStyle(mapStyle)
        .mapControls { MapScaleView() }
        .onMapCameraChange(frequency: .continuous) { context in
            // Solo cambios visibles: en cada cuadro del zoom se redibujaría todo el mapa.
            if abs(cameraHeading - context.camera.heading) > 2 { cameraHeading = context.camera.heading }
            lastCamera = context.camera
            if abs(cameraPitch - context.camera.pitch) > 5 { cameraPitch = context.camera.pitch }
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            mapHeight = context.camera.distance
            mapRegion = context.region
            updateRoadItems()
        }
        .onChange(of: road.features, initial: true) { _, _ in updateRoadItems() }
        .onChange(of: engine.legs.map(\.id)) { _, _ in updateRoadItems() }
        .onChange(of: store.cameraAlerts) { _, _ in updateRoadItems() }
        .onChange(of: store.trafficLightAlerts) { _, _ in updateRoadItems() }
        .onChange(of: engine.location, initial: true) { _, location in
            moveVehicle(to: location)
            // Límite de la vía y aviso si se pasa (velocímetro tipo Waze).
            if let location { streets.update(location) }
            if let location, !isCar {
                speedLimit.update(location)
                speedLimit.checkOverspeed(speedKmh: max(0, location.speed) * 3.6, unit: store.unit, language: GameLanguage.current)
            }
            if let location { Task { await weather.load(at: location) } }
        }
        .onChange(of: engine.showsOptions) { _, show in frameOptions(show) }
        .onChange(of: carControl.request) { _, request in if let request { handleCarControl(request.command) } }
        .onChange(of: engine.nextInstruction) { _, value in
            if value != dismissedInstruction { dismissedInstruction = nil }
        }
        // Detenido, el rumbo viene de la brújula; en movimiento lo maneja moveVehicle.
        // La brújula tiembla unos grados: solo se gira si cambió de verdad.
        .onChange(of: engine.heading) { _, heading in
            let turn = abs((heading - cameraHeading + 540).truncatingRemainder(dividingBy: 360) - 180)
            if engine.speed < 2, turn > 8 { follow() }
        }
        .onChange(of: store.map3D) { _, _ in follow() }
        .onChange(of: store.shareLocation) { _, _ in engine.refreshBackgroundMode() }
        .onChange(of: position.positionedByUser) { _, byUser in
            if byUser { following = false }
        }
        .ignoresSafeArea()
    }

    private var mapStyle: MapStyle {
        let places: PointOfInterestCategories = .including([.gasStation, .restaurant, .hotel, .police, .parking])
        switch store.mapType {
        case .standard: return .standard(elevation: .realistic, pointsOfInterest: places, showsTraffic: store.showTraffic)
        case .muted: return .standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: places, showsTraffic: store.showTraffic)
        case .hybrid: return .hybrid(elevation: .realistic, pointsOfInterest: places, showsTraffic: store.showTraffic)
        case .satellite: return .imagery(elevation: .realistic)
        }
    }

    /// Muestra completas las rutas que se comparan; al cerrar vuelve a seguir al vehículo.
    private func frameOptions(_ show: Bool) {
        guard !isCar else { return }
        guard show, let first = engine.routeOptions.first else {
            following = true
            follow()
            return
        }
        following = false
        var rect = first.route.polyline.boundingMapRect
        for option in engine.routeOptions.dropFirst() { rect = rect.union(option.route.polyline.boundingMapRect) }
        let padded = rect.insetBy(dx: -rect.width * 0.25, dy: -rect.height * 0.45)
        withAnimation(.easeInOut(duration: 0.6)) { position = .rect(padded) }
    }

    private func updateRoadItems() {
        let routes = engine.legs.map { TollBook.points(of: $0.route.polyline) }
        roadItems = CameraClusters.items(visibleRoadFeatures, height: mapHeight, region: mapRegion, routes: routes)
    }

    /// Tocar un grupo acerca el mapa para ver sus cámaras.
    private func zoomIn(to item: CameraClusters.Item) {
        guard case .cluster = item.style, !isCar else { return }
        following = false
        withAnimation(.easeInOut(duration: 0.5)) {
            position = .camera(MapCamera(centerCoordinate: item.coordinate, distance: max(3_500, mapHeight / 4), heading: cameraHeading, pitch: 0))
        }
    }

    private var rainIntensity: Double? {
        guard store.rainEffect, let report = weather.report else { return nil }
        return WeatherReport.rain(report.code)
    }

    /// Perilla, touchpad o botones de CarPlay: mover, acercar, alejar o volver al vehículo.
    private func handleCarControl(_ command: CarMapControl.Command) {
        guard isCar else { return }
        if command == .recenter {
            following = true
            follow()
            return
        }
        guard let camera = lastCamera else { return }
        following = false
        var center = camera.centerCoordinate
        var distance = camera.distance
        switch command {
        case .pan(let dx, let dy):
            // Arriba en la pantalla = hacia donde mira la cámara.
            let angle = atan2(dx, -dy) * 180 / .pi
            let meters = camera.distance * 0.35 * min(1.5, (dx * dx + dy * dy).squareRoot())
            center = RouteSnapper.project(center, bearing: camera.heading + angle, meters: meters)
        case .zoomIn:
            distance = max(300, distance / 2)
        case .zoomOut:
            distance = min(200_000, distance * 2)
        case .recenter:
            break
        }
        withAnimation(.easeInOut(duration: 0.35)) {
            position = .camera(MapCamera(centerCoordinate: center, distance: distance, heading: camera.heading, pitch: camera.pitch))
        }
    }

    private func follow() {
        guard following, let location = engine.location else { return }
        // Donde se dibuja el vehículo (ya estabilizado), no el GPS crudo: si no, se corría de lado en la pantalla.
        let camera = DrivingCamera.camera(at: carCoordinate ?? location.coordinate, heading: engine.heading, speed: engine.speed, is3D: store.map3D)
        withAnimation(.linear(duration: 0.9)) { position = .camera(camera) }
    }

    /// Nueva lectura del GPS: el vehículo y la cámara avanzan juntos en una sola animación lineal
    /// que dura lo mismo que el intervalo real entre lecturas, así el movimiento es continuo.
    /// Como Apple Maps o Waze: el vehículo va sobre la línea de la ruta (el GPS tiene metros de error) y avanza
    /// de forma continua hacia donde estará en un segundo; cada lectura nueva solo corrige el rumbo.
    private func moveVehicle(to location: CLLocation?) {
        guard let location else { carCoordinate = nil; return }
        let speed = max(0, location.speed)
        let lookahead: Double = 1.0
        // Quieto, el GPS inventa pequeñas velocidades: solo cuenta si supera su propio margen de error.
        let moving = speed > 1 && speed > location.speedAccuracy
        var target = location.coordinate
        var heading: Double? = moving && location.course >= 0 ? location.course : nil
        if let polyline = engine.legs.first?.route.polyline {
            let points = RouteSnapper.points(of: polyline)
            if let snap = RouteSnapper.snap(location.coordinate, to: points), snap.distance <= max(35, location.horizontalAccuracy) {
                if moving {
                    let ahead = RouteSnapper.advance(snap, by: speed * lookahead, along: points)
                    target = ahead.coordinate
                    heading = ahead.bearing
                } else {
                    target = snap.coordinate
                    heading = snap.bearing
                }
            } else if moving, let course = heading {
                target = RouteSnapper.project(location.coordinate, bearing: course, meters: speed * lookahead)
            }
        } else if moving, let course = heading {
            target = RouteSnapper.project(location.coordinate, bearing: course, meters: speed * lookahead)
        }
        // Primera lectura o salto grande (túnel, GPS que vuelve): sin animación.
        guard let current = carCoordinate,
              CLLocation(latitude: current.latitude, longitude: current.longitude)
                .distance(from: CLLocation(latitude: target.latitude, longitude: target.longitude)) <= 250 else {
            carCoordinate = target
            carHeading = heading
            follow()
            return
        }
        // Detenido, el GPS tiembla unos metros: el vehículo se queda quieto.
        let moved = CLLocation(latitude: current.latitude, longitude: current.longitude).distance(from: location)
        if !moving, moved < max(10, location.horizontalAccuracy * 1.5) { return }
        // Un poco más que el intervalo entre lecturas: la siguiente redirige sin que el vehículo se detenga.
        withAnimation(.linear(duration: lookahead + 0.15)) {
            carCoordinate = target
            if let heading { carHeading = heading }
            if following {
                position = .camera(DrivingCamera.camera(at: target, heading: heading ?? engine.heading,
                                                        speed: engine.speed, is3D: store.map3D))
            }
        }
    }

    @MapContentBuilder
    private var routeContent: some MapContent {
        if engine.showsOptions {
            ForEach(engine.routeOptions.filter { $0.id != engine.selectedOption }) { option in
                MapPolyline(option.route.polyline)
                    .stroke(Color(hex: "#6B7280").opacity(0.85), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            }
        }
        // Un color por tramo; el actual queda encima, con borde blanco para distinguirse del tráfico.
        ForEach(Array(engine.legs.reversed())) { leg in
            MapPolyline(leg.route.polyline)
                .stroke(.white.opacity(0.95), style: StrokeStyle(lineWidth: leg.id == engine.legs.first?.id ? 12 : 9, lineCap: .round, lineJoin: .round))
            MapPolyline(leg.route.polyline)
                .stroke(Color(hex: leg.colorHex), style: StrokeStyle(lineWidth: leg.id == engine.legs.first?.id ? 8 : 6, lineCap: .round, lineJoin: .round))
        }
        ForEach(Array(engine.legs.dropLast().enumerated()), id: \.element.id) { index, leg in
            Marker(leg.place.name, monogram: Text("\(index + 1)"), coordinate: leg.place.coordinate)
                .tint(Color(hex: leg.colorHex))
        }
        if let destination = engine.destination {
            Marker(destination.name, systemImage: "flag.checkered", coordinate: destination.coordinate)
                .tint(Color(hex: "#F23D5C"))
        }
    }

    /// Cámaras de velocidad (siempre) y semáforos (solo los cercanos, para no llenar el mapa).
    @MapContentBuilder
    private var roadContent: some MapContent {
        ForEach(roadItems) { item in
            Annotation("", coordinate: item.coordinate, anchor: .center) {
                RoadItemMarker(item: item)
                    .onTapGesture { zoomIn(to: item) }
            }
        }
        ForEach(engine.tolls) { item in
            Annotation("", coordinate: item.toll.coordinate, anchor: .center) { TollMarker(item: item) }
        }
    }

    private var visibleRoadFeatures: [RoadFeatures.Feature] {
        guard let location = engine.location else { return [] }
        return road.features.filter { feature in
            switch feature.kind {
            case .speedCamera: return store.cameraAlerts
            case .trafficLight: return store.trafficLightAlerts && RoadFeatures.distance(feature.coordinate, location) < 1_500
            }
        }
    }

    /// Con una ruta larga hay cientos: solo las cercanas y con el mapa acercado.
    private var visibleCollectibles: [Collectible] {
        guard mapHeight < 4_500, let location = engine.location else { return [] }
        let near = engine.collectibles.filter { RoadFeatures.distance($0.coordinate, location) < 2_000 }
        return Array(near.prefix(20))
    }

    @MapContentBuilder
    private var collectiblesContent: some MapContent {
        ForEach(visibleCollectibles) { item in
            Annotation("", coordinate: item.coordinate, anchor: .center) {
                CollectibleView(kind: item.kind)
            }
        }
    }

    /// Reportes de voz del Radioteléfono (misma sesión): fijos donde se hablaron.
    @MapContentBuilder
    private var radioContent: some MapContent {
        ForEach(radio.mapReports) { report in
            Annotation("", coordinate: report.coordinate!, anchor: .bottom) {
                VoiceReportMarker(report: report, size: 34).onTapGesture { radioReport = report }
            }
        }
    }

    @MapContentBuilder
    private var pinsContent: some MapContent {
        // Zonas poco seguras: círculo rojo translúcido bajo el marcador.
        ForEach(cloud.unsafeZones) { zone in
            MapCircle(center: zone.coordinate, radius: zone.zoneRadius)
                .foregroundStyle(Color(hex: "#FF3B30").opacity(0.16))
                .stroke(Color(hex: "#FF3B30").opacity(0.7), lineWidth: 2)
        }
        ForEach(visiblePins) { pin in
            Annotation("", coordinate: pin.coordinate, anchor: .bottom) {
                if pin.incident == .help {
                    HelpMarker(pin: pin).onTapGesture { openPin(pin) }
                } else {
                    PinMarker(pin: pin).onTapGesture { openPin(pin) }
                }
            }
        }
    }

    @MapContentBuilder
    private var driversContent: some MapContent {
        // El proveedor que viene a ayudarme se dibuja aparte (providerContent).
        ForEach(cloud.nearbyDrivers.filter { $0.id != cloud.myHelpProvider?.providerId }) { driver in
            Annotation("", coordinate: driver.coordinate, anchor: .center) {
                if driver.sos {
                    // Sigue su GPS; si pidió un servicio, abre esa solicitud (para que un proveedor la tome).
                    SOSMarker(driver: driver).onTapGesture { openSOS(driver) }
                } else {
                    DriverAnnotation(driver: driver, cameraHeading: cameraHeading).onTapGesture { openDriver(driver) }
                }
            }
        }
    }

    /// Quien va en camino a atender mi solicitud de ayuda (grúa, ambulancia, taller…).
    @MapContentBuilder
    private var providerContent: some MapContent {
        if let provider = cloud.myHelpProvider,
           let coordinate = cloud.nearbyDrivers.first(where: { $0.id == provider.providerId })?.coordinate ?? provider.coordinate {
            Annotation("", coordinate: coordinate, anchor: .center) {
                VStack(spacing: 2) {
                    Image(HelpService(rawValue: provider.service)?.imageName ?? "help-svc-tow")
                        .resizable().scaledToFit()
                        .frame(width: 40, height: 40)
                        .padding(5)
                        .background(Circle().fill(.white))
                        .overlay(Circle().strokeBorder(Color(hex: "#1E9E4A"), lineWidth: 3))
                    Text(provider.name)
                        .font(.system(size: 11, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color(hex: "#1E9E4A"), in: Capsule())
                }
                .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
                .onTapGesture { if let mine = cloud.myHelp { sheet = .helpChat(mine) } }
                .accessibilityLabel(Text("\(provider.name) va en camino"))
            }
        }
    }

    private var vehicleSize: CGFloat { isCar ? 70 : 78 }

    @MapContentBuilder
    private var selfContent: some MapContent {
        if let location = engine.location {
            Annotation("", coordinate: carCoordinate ?? location.coordinate, anchor: .center) {
                VehicleMarker(kind: store.profile.vehicle, colorHex: store.profile.colorHex, avatar: store.profile.avatar,
                              heading: (carHeading ?? engine.heading) - cameraHeading, size: vehicleSize, tilted: cameraPitch > 25)
                // Cuando pido ayuda, veo mi propio SOS (halo rojo) centrado en el vehículo. Va de fondo: no cambia
                // el tamaño del marcador, que así no se corre al activarlo.
                .background(alignment: .bottom) {
                    if cloud.sosActive { SOSSelfHalo().offset(y: (SOSSelfHalo.size - vehicleSize) / 2) }
                }
                .overlay(alignment: .bottom) {
                    // Bajo el vehículo (sin taparlo), como Waze: SOS (si está activo) y la vía por la que va.
                    VStack(spacing: 4) {
                        if cloud.sosActive {
                            Text("SOS").font(.system(size: 11, weight: .black)).foregroundStyle(.white)
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Color(hex: "#FF3B30"), in: Capsule())
                        }
                        if showsStreet, let name = streets.street {
                            Text(name)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .padding(.horizontal, 12).padding(.vertical, 5)
                                .background(Color(hex: "#1E5FAF").opacity(0.92), in: Capsule())
                                .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
                                .fixedSize()
                                .transition(.opacity)
                                .accessibilityLabel(Text("Vas por \(name)"))
                        }
                    }
                    // El borde superior de la etiqueta queda 6 pt por debajo del vehículo, sea cual sea su tamaño.
                    .alignmentGuide(.bottom) { $0[.top] - (cloud.sosActive ? 12 : 6) }
                    .animation(.easeInOut(duration: 0.3), value: streets.street)
                }
            }
        }
    }

    /// Pines sin las solicitudes de quien está en SOS: su marcador se mueve con él (el pin quedaría fijo).
    private var visiblePins: [MapPin] {
        var sosAuthors = Set(cloud.nearbyDrivers.filter(\.sos).map(\.id))
        if cloud.sosActive, let me = cloud.userId { sosAuthors.insert(me) }
        guard !sosAuthors.isEmpty else { return cloud.pins }
        return cloud.pins.filter { !($0.incident == .help && sosAuthors.contains($0.authorId)) }
    }

    private func openSOS(_ driver: NearbyDriver) {
        guard !isCar else { return }
        if let pin = cloud.pins.first(where: { $0.incident == .help && $0.authorId == driver.id && $0.expiresAt > Date() }) {
            sheet = .helpChat(pin)
        } else {
            sheet = .sosDriver(driver)
        }
    }

    // MARK: Tocar el mapa → ir aquí

    private func dropPin(at coordinate: CLLocationCoordinate2D) {
        let pin = DroppedPin(coordinate: coordinate, name: String(localized: "Punto en el mapa"), address: "")
        withAnimation(.spring(duration: 0.3)) { droppedPin = pin }
        UISelectionFeedbackGenerator().selectionChanged()
        Task {
            let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            guard let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first, droppedPin?.id == pin.id else { return }
            let name = placemark.name ?? placemark.thoroughfare ?? pin.name
            let address = [placemark.thoroughfare, placemark.subThoroughfare, placemark.locality].compactMap { $0 }.joined(separator: " ")
            droppedPin?.name = name
            droppedPin?.address = address
        }
    }

    private func goToDroppedPin(addStop: Bool) {
        guard let pin = droppedPin else { return }
        let place = SavedPlace(name: pin.name, address: pin.address.isEmpty ? pin.name : pin.address, coordinate: pin.coordinate)
        withAnimation { droppedPin = nil }
        following = true
        Task {
            if addStop { await engine.addStop(place) } else { await engine.navigate(to: place) }
        }
    }

    private func openPin(_ pin: MapPin) {
        if !isCar { sheet = pin.allowsReplies ? .helpChat(pin) : .pin(pin) }
    }

    /// Desde el historial: se cierra la lista y se abre el reporte.
    private func openFromHistory(_ pin: MapPin) {
        sheet = nil
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            openPin(pin)
        }
    }

    /// Pedir ayuda, o abrir el chat si ya hay una solicitud activa.
    private func openHelp() {
        if let mine = cloud.myHelp { sheet = .helpChat(mine) } else { requireRules(.help) }
    }

    private func openDriver(_ driver: NearbyDriver) {
        if !isCar { sheet = .driver(driver) }
    }

    // MARK: - Capas encima del mapa

    private var overlays: some View {
        VStack(spacing: 10) {
            topBar
            belowHeader
            if let instruction = engine.nextInstruction, instruction != dismissedInstruction {
                InstructionCard(instruction: instruction, distance: engine.distanceToNextStep.map { store.unit.short($0) })
                    .swipeToDismiss { dismissedInstruction = instruction }
            }
            if let banner = engine.banner {
                BannerView(text: banner)
                    .swipeToDismiss { engine.dismissBanner() }
            }
            if !isCar, let mine = cloud.myHelp, mine.id != dismissedHelp {
                Button { sheet = .helpChat(mine) } label: {
                    Label("Tu solicitud de ayuda está activa · Ver chat", systemImage: "sos")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 40)
                        .background(Color(hex: "#FF3B30"), in: Capsule())
                }
                .swipeToDismiss { dismissedHelp = mine.id }
            }
            if let toast {
                BannerView(text: toast, symbol: "checkmark.circle.fill")
                    .swipeToDismiss { self.toast = nil }
            }
            Spacer()
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 10) {
                    mapControls
                    speedometer
                }
                .animation(.spring(duration: 0.3), value: following)
                Spacer()
                if !isCar { sideButtons }
            }
            if !isCar {
                if engine.destination != nil, !store.travelMode.routesInApp {
                    ExternalRouteCard(engine: engine)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else if engine.showsOptions {
                    RouteOptionsCard(engine: engine) { engine.showsOptions = false }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    RouteStrip(engine: engine) { sheet = .tolls }
                    bottomPanel
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
        .overlay {
            if let reward = engine.lastReward {
                RewardBurst(kind: reward)
            }
        }
        .overlay(alignment: .bottom) {
            if assistant.isActive && assistant.results == nil {
                AssistantCard(assistant: assistant)
                    .padding(.horizontal, 14)
                    .padding(.bottom, isCar ? 10 : 90)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay { SiriEdgeGlow(voice: assistant.voice) }
        .animation(.spring(duration: 0.4), value: assistant.isActive)
        .sheet(item: $assistant.results, onDismiss: { assistant.resultsClosed() }) { results in
            PlaceResultsSheet(results: results)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .animation(.spring(duration: 0.4), value: engine.showsOptions)
        .animation(.spring(duration: 0.4), value: radio.isLive)
        .fullScreenCover(isPresented: $showRadio) { WalkieTalkieView(allowsMaps: false) }
        .animation(.spring(duration: 0.4), value: engine.banner)
        .animation(.spring(duration: 0.4), value: engine.nextInstruction)
    }

    /// Cabecera en un solo control de vidrio líquido.
    private var topBar: some View {
        HStack(spacing: 4) {
            ViewThatFits(in: .horizontal) {
                // Sin hora: ya está en la barra del iPhone.
                headerInfo(time: false, weather: true)
                headerInfo(time: false, weather: false)
            }
            Spacer(minLength: 0)
            if cloud.isConfigured {
                CommunityChip(drivers: cloud.nearbyDrivers.count, live: cloud.isLive, sharing: store.shareLocation)
            }
            if !isCar {
                // Mensajes y estrellas recibidas (con contador).
                InboxButton { sheet = .inbox }
                // Cerrar siempre arriba a la derecha, como en el resto de la app.
                MapRoundButton(symbol: "xmark") { dismiss() }
                    .accessibilityLabel(Text("Cerrar"))
            }
        }
        .animation(.spring(duration: 0.3), value: following)
        .padding(.horizontal, 6)
        .frame(minHeight: 52)
        .liquidGlass(in: Capsule())
        .padding(.top, 6)
    }

    private var speedometer: some View {
        Speedometer(speed: store.unit.speed(engine.speed), unit: store.unit.speedLabel,
                    limit: speedLimit.limitKmh.map { store.unit.speed($0 / 3.6) })
    }

    /// Brújula y «Centrar» apilados encima del velocímetro (esquina inferior izquierda).
    @ViewBuilder
    private var mapControls: some View {
        if !isCar {
            VStack(alignment: .leading, spacing: 8) {
                MapCompass(scope: mapScope)
                    .mapControlVisibility(.visible)
                    .frame(width: 44, height: 44)
                if !following {
                    Button {
                        following = true
                        follow()
                    } label: {
                        // Igual que la brújula de Apple: círculo claro de 40 pt con sombra suave.
                        Image(systemName: "location.north.line.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color(hex: "#1A5CFF"))
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Color(.systemBackground)))
                            .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                            .frame(width: 44, height: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(Text("Centrar el mapa en mi posición"))
                    .transition(.scale.combined(with: .opacity))
                }
            }
        }
    }

    private func headerInfo(time: Bool, weather showsWeather: Bool) -> some View {
        HStack(spacing: 6) {
            HeaderInfo(weather: weather.report, showsTime: time, showsWeather: showsWeather,
                       openWeather: { if !isCar { sheet = .weather } }) { if !isCar { sheet = .calendar } }
            if remote.config.rewards.enabled {
                WalletChip(coins: store.wallet.coins, diamonds: store.wallet.diamonds)
            }
        }
    }

    /// Debajo de la cabecera: palabra clave (efecto Siri) al centro y brújula a la derecha.
    private var belowHeader: some View {
        ZStack(alignment: .top) {
            if (assistant.isWaitingForWakeWord || !store.handsFree) && !assistant.isActive {
                SiriWakePill(title: "Di «Go»") { assistant.listen() }
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .frame(minHeight: 44)
        .animation(.spring(duration: 0.35), value: assistant.isWaitingForWakeWord)
    }

    /// Controles de la derecha en vidrio líquido; en pantallas bajas se deslizan.
    private var sideButtons: some View {
        ViewThatFits(in: .vertical) {
            sideContent
            ScrollView(.vertical, showsIndicators: false) { sideContent }
        }
        .fixedSize(horizontal: true, vertical: false)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func sideSymbol(_ name: String, _ color: Color = .primary) -> some View {
        Image(systemName: name).font(.system(size: 19, weight: .semibold)).foregroundStyle(color)
    }

    /// Barra lateral: SOS, reportar, compartir, sonido, gastos, radio y «Más» (mapa, tráfico, garaje,
    /// mis reportes y ajustes). Un solo estilo de icono; si no cabe, se desplaza.
    private var sideContent: some View {
        VStack(spacing: 4) {
            MapLabeledButton(title: cloud.sosActive ? "SOS activo" : "SOS") { sheet = .sos } icon: {
                railIcon("sos", cloud.sosActive ? Color(hex: "#FF9F0A") : Color(hex: "#FF3B30"))
            }
            MapLabeledButton(title: "Reportar") { requireRules(.report) } icon: { railIcon("plus", Color(hex: "#FF9F0A")) }
            ShareMenu(engine: engine, place: engine.destination) {
                MapButtonLabel(title: engine.liveShareID == nil ? "Compartir" : "En vivo") {
                    railIcon(engine.liveShareID == nil ? "square.and.arrow.up" : "location.fill.viewfinder",
                             engine.liveShareID == nil ? Color(hex: "#1A5CFF") : Color(hex: "#FF3B30"))
                }
            }
            // Sonido de acceso rápido (como el altavoz de Waze): todo, solo alertas o silencio.
            Menu {
                Picker("Sonido", selection: $store.voiceMode) {
                    ForEach(VoiceMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.symbol).tag(mode)
                    }
                }
            } label: {
                MapButtonLabel(title: LocalizedStringKey(store.voiceMode.title)) {
                    railIcon(store.voiceMode.symbol, soundColor(store.voiceMode))
                }
            }
            .onChange(of: store.voiceMode) { _, _ in UISelectionFeedbackGenerator().selectionChanged() }
            .accessibilityLabel(Text("Sonido: \(store.voiceMode.title)"))
            // Mismo icono que «Gastos» en el inicio (tarjetas), para que sea idéntico en toda la app.
            MapLabeledButton(title: "Gastos") { sheet = .expenses } icon: { UtilityIcon(kind: .expenses, size: 34) }
            // Radio de conductores: desconectada, «Radio» la abre; conectada, botón para hablar y «Ver sala».
            if radio.isLive {
                RailTalkButton(radio: radio)
                MapLabeledButton(title: "Ver sala") { showRadio = true } icon: { railIcon("person.3.fill", RadioPalette.green) }
            } else {
                MapLabeledButton(title: "Radio") { showRadio = true } icon: { railIcon("dot.radiowaves.left.and.right", RadioPalette.green) }
                    .accessibilityHint(Text("Entra a la Radio de conductores"))
            }
            MapLabeledButton(title: "Más") { sheet = .more } icon: { railIcon("ellipsis", Color(hex: "#5B6475")) }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
    }

    private func soundColor(_ mode: VoiceMode) -> Color {
        switch mode {
        case .all: Color(hex: "#0A84FF")
        case .alerts: Color(hex: "#FF9F0A")
        case .off: Color(hex: "#8E8E93")
        }
    }

    /// Icono de la barra lateral: un solo estilo (círculo de color con símbolo blanco).
    private func railIcon(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 34, height: 34)
            .background(color.gradient, in: Circle())
    }

    /// Tipo de mapa y vista 2D/3D.
    private var mapTypeMenu: some View {
        Menu {
            Picker("Tipo de mapa", selection: $store.mapType) {
                ForEach(MapType.allCases) { type in Label(type.title, systemImage: type.symbol).tag(type) }
            }
            Divider()
            Button {
                store.map3D.toggle()
                following = true
                follow()
            } label: {
                Label(store.map3D ? "Cambiar a 2D" : "Cambiar a 3D", systemImage: store.map3D ? "square" : "cube")
            }
        } label: {
            MapButtonLabel(title: "Mapa") { sideSymbol("square.2.layers.3d.fill", Color(hex: "#0A84FF")) }
        }
        .accessibilityLabel(Text("Tipo de mapa"))
    }

    private var voiceNote: some View {
        VStack(spacing: 2) {
            VoiceNoteButton(recorder: recorder) { file in
                guard let file, let location = engine.location else { return }
                Task {
                    do {
                        try await cloud.publishAudio(file, at: location.coordinate)
                        show(String(localized: "Nota de voz publicada por 1 hora"))
                    } catch {
                        show(error.localizedDescription)
                    }
                }
            }
            .disabled(!store.acceptedRules || !cloud.isConfigured)
            Text("Mantener presionado")
                .font(.system(size: 9, weight: .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 60)
                .accessibilityHidden(true)
        }
    }

    private var bottomPanel: some View {
        Group {
            if engine.isNavigating || engine.isTripActive {
                TripBar(remaining: engine.remainingDistance.map { store.unit.short($0) },
                        eta: engine.eta,
                        distance: store.unit.short(engine.trip?.distanceMeters ?? 0),
                        started: engine.trip?.startedAt) {
                    Task { await engine.endTrip() }
                }
            } else {
                HStack(spacing: 10) {
                    // Búsqueda con micrófono, como Waze, Google Maps o Apple Maps: tocar el micrófono pregunta
                    // «¿A dónde vamos?», escucha, busca, lee las opciones y navega a la elegida.
                    ZStack(alignment: .trailing) {
                        Button { sheet = .places } label: {
                            Label("¿A dónde vamos?", systemImage: "magnifyingglass")
                                .font(.headline)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .foregroundStyle(Color.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .padding(.leading, 16)
                                .padding(.trailing, 56)
                                .frame(height: 50)
                                .liquidGlass(in: Capsule())
                        }
                        Button { assistant.listen() } label: {
                            Image(systemName: assistant.isActive ? "waveform" : "mic.fill")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .background(Color(hex: "#0A84FF").gradient, in: Circle())
                                .symbolEffect(.variableColor.iterative, isActive: assistant.isActive)
                        }
                        .padding(.trailing, 5)
                        .accessibilityLabel(Text("Buscar destino por voz"))
                    }
                    Button { sheet = .search } label: {
                        Image(systemName: "wrench.and.screwdriver.fill")
                            .font(.headline)
                            .foregroundStyle(Color.primary)
                            .frame(width: 50, height: 50)
                            .liquidGlass(in: Circle())
                    }
                    .accessibilityLabel(Text("Buscar servicios cerca"))
                    Button { Task { await engine.startTrip() } } label: {
                        Text("Iniciar")
                            .font(.headline)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 18)
                            .frame(height: 50, alignment: .center)
                            .background(Color(hex: "#F23D5C"), in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
            }
        }
    }

    private func requireRules(_ next: MapSheet) {
        guard cloud.isConfigured else {
            show(String(localized: "La comunidad de Let's Go Maps aún no está configurada."))
            return
        }
        sheet = store.acceptedRules ? next : .rules
    }

    /// Desde «Más» se abre otra hoja: se cierra la actual y se abre la nueva.
    private func switchSheet(to next: MapSheet) {
        sheet = nil
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            if case .report = next { requireRules(.report) } else { sheet = next }
        }
    }

    private func show(_ message: String) {
        withAnimation { toast = message }
        Task {
            try? await Task.sleep(for: .seconds(3))
            withAnimation { toast = nil }
        }
    }
}

// MARK: - Piezas del HUD

/// Tarjeta del asistente (efecto Siri) mientras habla o escucha.
struct AssistantCard: View {
    @ObservedObject var assistant: MapAssistant

    var body: some View {
        HStack(spacing: 12) {
            SiriOrb(voice: assistant.voice, isFinished: false, size: 38)
                .frame(width: 60, height: 60)
            VStack(alignment: .leading, spacing: 4) {
                Text(assistant.prompt).font(.subheadline.weight(.semibold)).lineLimit(3)
                TranscriptLine(voice: assistant.voice, language: GameLanguage.current)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button { assistant.cancel() } label: {
                Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
            }
            .accessibilityLabel(Text("Cancelar"))
        }
        .padding(14)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
    }
}

/// Resultados de búsqueda en una ventana: elegir para empezar el viaje o agregar una parada.
struct PlaceResultsSheet: View {
    let results: PlaceResults
    @ObservedObject private var store = MapStore.shared
    @ObservedObject private var engine = NavigationEngine.shared
    @ObservedObject private var assistant = MapAssistant.shared

    /// La lista del asistente se va completando con tiempo y distancia por carretera.
    private var items: [PlaceResult] { (assistant.results ?? results).items }

    var body: some View {
        NavigationStack {
            List {
                if assistant.isActive {
                    ChoiceListeningRow(voice: assistant.voice)
                }
                ForEach(Array(items.enumerated()), id: \.element.id) { index, result in
                    PlaceResultRow(number: index + 1, result: result, navigating: engine.routeTarget != nil)
                }
            }
            .navigationTitle(results.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { assistant.results = nil }
                }
            }
        }
    }
}

/// Aviso de que se puede elegir con la voz.
private struct ChoiceListeningRow: View {
    @ObservedObject var voice: VoiceEngine

    var body: some View {
        HStack(spacing: 12) {
            SiriOrb(voice: voice, isFinished: false, size: 26)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(voice.partialTranscript.isEmpty ? String(localized: "Elige con tu voz") : "“\(voice.partialTranscript)”")
                    .font(.headline)
                Text("Di «el primero», un número o el nombre del lugar")
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
        }
    }
}

private struct PlaceResultRow: View {
    let number: Int
    let result: PlaceResult
    let navigating: Bool
    @ObservedObject private var store = MapStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Text("\(number)")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Color(hex: "#F23D5C").gradient, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(result.item.name ?? "").font(.headline)
                    Text(result.item.placemark.title ?? "").font(.caption).foregroundStyle(Color.secondary).lineLimit(2)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    if let time = result.travelTime {
                        Text("\(max(1, Int(time / 60))) min").font(.headline).monospacedDigit()
                    }
                    if let distance = result.distance {
                        Text(store.unit.short(distance)).font(.caption).foregroundStyle(Color.secondary).monospacedDigit()
                    }
                }
                Button { store.addFavorite(result.place) } label: {
                    Image(systemName: store.isFavorite(result.item.placemark.coordinate) ? "star.fill" : "star")
                        .foregroundStyle(.yellow)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text("Guardar en favoritos"))
            }
            HStack(spacing: 10) {
                if navigating {
                    actionButton("Agregar parada", symbol: "plus.circle.fill", prominent: true, asStop: true)
                    actionButton("Nuevo destino", symbol: "flag.checkered", prominent: false, asStop: false)
                } else {
                    actionButton("Iniciar viaje", symbol: "car.fill", prominent: true, asStop: false)
                }
            }
        }
        .padding(.vertical, 4)
    }

    /// Botón de ancho completo con icono y texto centrados en una línea.
    private func actionButton(_ title: LocalizedStringKey, symbol: String, prominent: Bool, asStop: Bool) -> some View {
        Button { Task { await MapAssistant.shared.choose(result, asStop: asStop) } } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                Text(title).lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .center)
            .background(prominent ? Color(hex: "#F23D5C") : Color.secondary.opacity(0.18), in: Capsule())
        }
        .buttonStyle(.borderless)
    }
}

/// Cámara según el zoom: icono, punto o grupo.
struct RoadItemMarker: View {
    let item: CameraClusters.Item

    var body: some View {
        switch item.style {
        case .full:
            RoadFeatureMarker(feature: item.feature)
        case .dot:
            Circle()
                .fill(Color(hex: "#FF453A"))
                .frame(width: 11, height: 11)
                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                .shadow(radius: 1)
                .accessibilityLabel(Text("Cámara de velocidad"))
        case .cluster(let count):
            HStack(spacing: 3) {
                Image(systemName: "camera.fill").font(.system(size: 10, weight: .bold))
                Text("\(count)").font(.system(size: 13, weight: .heavy, design: .rounded)).monospacedDigit()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(Color(hex: "#FF453A").opacity(0.9), in: Capsule())
            .overlay(Capsule().strokeBorder(.white, lineWidth: 2))
            .accessibilityLabel(Text("\(count) cámaras de velocidad"))
        }
    }
}

struct RoadFeatureMarker: View {
    let feature: RoadFeatures.Feature

    var body: some View {
        switch feature.kind {
        case .speedCamera:
            VStack(spacing: 1) {
                Image(systemName: "camera.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Color(hex: "#FF453A"), in: Circle())
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                if let limit = feature.maxSpeed {
                    Text(limit)
                        .font(.system(size: 10, weight: .heavy))
                        .padding(.horizontal, 4)
                        .background(Circle().fill(.white).overlay(Circle().strokeBorder(Color(hex: "#FF453A"), lineWidth: 2)))
                }
            }
            .shadow(radius: 2)
        case .trafficLight:
            VStack(spacing: 2) {
                ForEach(["#FF453A", "#FFD60A", "#34C759"], id: \.self) { hex in
                    Circle().fill(Color(hex: hex)).frame(width: 5, height: 5)
                }
            }
            .padding(3)
            .background(Color.black.opacity(0.85), in: Capsule())
        }
    }
}

struct DriverAnnotation: View {
    let driver: NearbyDriver
    let cameraHeading: Double

    var body: some View {
        VehicleMarker(kind: driver.vehicle, colorHex: driver.colorHex, avatar: driver.avatar,
                      heading: driver.heading - cameraHeading, size: 44, name: driver.nickname)
    }
}

struct MapRoundButton: View {
    let symbol: String
    var tint: Color = .primary
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
    }
}

/// Velocímetro tipo Waze: la velocidad en un círculo y, al lado, la señal de límite de la vía.
/// Si se pasa del límite, el círculo se pone rojo y late.
struct Speedometer: View {
    let speed: Int
    let unit: String
    var limit: Int? = nil
    @State private var pulse = false

    private var over: Bool { (limit.map { speed > $0 + 3 }) ?? false }

    var body: some View {
        VStack(spacing: -2) {
            Text("\(speed)")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(over ? .white : .primary)
            Text(unit).font(.caption2.weight(.bold)).foregroundStyle(over ? .white.opacity(0.85) : .secondary)
        }
        .frame(width: 84, height: 84)
        .background {
            if over {
                Circle().fill(Color(hex: "#FF3B30"))
            } else {
                Circle().fill(.regularMaterial)
            }
        }
        .overlay(Circle().strokeBorder(over ? .white.opacity(0.8) : Color(hex: "#3FD0FF").opacity(0.6), lineWidth: 3))
        .scaleEffect(over && pulse ? 1.06 : 1)
        .overlay(alignment: .topTrailing) {
            if let limit {
                // Señal de límite: círculo blanco con borde rojo, como en la vía.
                Text("\(limit)")
                    .font(.system(size: 16, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.black)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(.white))
                    .overlay(Circle().strokeBorder(Color(hex: "#E0242F"), lineWidth: 4))
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 2)
                    .offset(x: 14, y: -10)
                    .transition(.scale.combined(with: .opacity))
                    .accessibilityLabel(Text("Límite \(limit)"))
            }
        }
        .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
        .animation(.snappy, value: speed)
        .animation(.spring(duration: 0.3), value: limit)
        .onChange(of: over, initial: true) { _, isOver in
            if isOver {
                withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) { pulse = true }
            } else {
                pulse = false
            }
        }
    }
}

struct WalletChip: View {
    let coins: Int
    let diamonds: Int

    var body: some View {
        HStack(spacing: 10) {
            Label("\(coins)", systemImage: "circle.circle.fill").foregroundStyle(Color(hex: "#FFC300"))
            Label("\(diamonds)", systemImage: "diamond.fill").foregroundStyle(Color(hex: "#3FD0FF"))
        }
        .font(.subheadline.weight(.heavy))
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 8)
        .contentTransition(.numericText())
    }
}

struct CommunityChip: View {
    let drivers: Int
    let live: Bool
    let sharing: Bool

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(live ? Color.green : Color.orange).frame(width: 8, height: 8)
            Image(systemName: sharing ? "eye.fill" : "eye.slash.fill")
            Text("\(drivers)")
        }
        .font(.caption.weight(.bold))
        .padding(.horizontal, 6)
        .accessibilityLabel(Text("Conductores cerca"))
    }
}

struct InstructionCard: View {
    let instruction: String
    let distance: String?

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 30, weight: .bold))
                .frame(width: 44)
            VStack(alignment: .leading, spacing: 2) {
                if let distance { Text(distance).font(.title2.weight(.heavy)).monospacedDigit() }
                Text(instruction).font(.headline).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .padding(14)
        .background(LinearGradient(colors: [Color(hex: "#1E6FD9"), Color(hex: "#3A2FB8")], startPoint: .leading, endPoint: .trailing),
                    in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var symbol: String {
        let text = GameText.normalize(instruction)
        if text.contains("izquierda") || text.contains("left") { return "arrow.turn.up.left" }
        if text.contains("derecha") || text.contains("right") { return "arrow.turn.up.right" }
        if text.contains("glorieta") || text.contains("rotonda") || text.contains("roundabout") { return "arrow.triangle.turn.up.right.circle" }
        if text.contains("destino") || text.contains("destination") || text.contains("llega") { return "flag.checkered" }
        return "arrow.up"
    }
}

struct BannerView: View {
    let text: String
    var symbol = "speaker.wave.2.fill"

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(Color(hex: "#F23D5C"))
            Text(text).font(.subheadline.weight(.semibold)).lineLimit(3)
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

struct TripBar: View {
    let remaining: String?
    let eta: Date?
    let distance: String
    let started: Date?
    let onEnd: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if let eta {
                metric(RouteOptions.duration(max(60, eta.timeIntervalSinceNow)), "Duración")
                divider
                metric(eta.formatted(date: .omitted, time: .shortened), "Llegada")
            } else if let started {
                VStack(alignment: .leading, spacing: 2) {
                    Text(started, style: .timer).font(.headline.weight(.heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    Text("En viaje").font(.caption2).foregroundStyle(Color.secondary)
                }
            }
            divider
            metric(remaining ?? distance, remaining == nil ? "Recorrido" : "Faltan")
            Spacer(minLength: 0)
            Button(action: onEnd) {
                Text("Terminar")
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 13)
                    .frame(height: 42)
                    .background(Color(hex: "#FF453A"), in: Capsule())
                    .foregroundStyle(.white)
            }
            .layoutPriority(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var divider: some View { Divider().frame(height: 30) }

    private func metric(_ value: String, _ title: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.headline.weight(.heavy)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(.caption2).foregroundStyle(Color.secondary).lineLimit(1)
        }
    }
}

struct CollectibleView: View {
    let kind: Collectible.Kind
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Con el reloj y no con una animación sin fin, que también movería la posición del marcador en el mapa.
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { context in
            icon(bounce: reduceMotion ? 0 : (1 - cos(.pi * context.date.timeIntervalSinceReferenceDate / 0.9)) / 2)
        }
    }

    private func icon(bounce: Double) -> some View {
        Image(systemName: kind == .diamond ? "diamond.fill" : "circle.circle.fill")
            .font(.system(size: kind == .diamond ? 26 : 22, weight: .bold))
            .foregroundStyle(kind == .diamond ? Color(hex: "#3FD0FF") : Color(hex: "#FFC300"))
            .shadow(color: (kind == .diamond ? Color(hex: "#3FD0FF") : Color(hex: "#FFC300")).opacity(0.8), radius: 8)
            .offset(y: -6 * bounce)
            .rotation3DEffect(.degrees(180 * bounce), axis: (x: 0, y: 1, z: 0))
    }
}

struct RewardBurst: View {
    let kind: Collectible.Kind
    @State private var appear = false

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: kind == .diamond ? "diamond.fill" : "circle.circle.fill")
                .font(.system(size: 72, weight: .bold))
                .foregroundStyle(kind == .diamond ? Color(hex: "#3FD0FF") : Color(hex: "#FFC300"))
                .shadow(color: .white.opacity(0.8), radius: 16)
            Text(kind == .diamond ? "+1 💎" : "+1 🪙").font(.title.weight(.heavy))
        }
        .scaleEffect(appear ? 1.1 : 0.3)
        .opacity(appear ? 1 : 0)
        .offset(y: appear ? -40 : 30)
        .onAppear { withAnimation(.spring(duration: 0.5, bounce: 0.5)) { appear = true } }
        .allowsHitTesting(false)
    }
}

struct PinMarker: View {
    let pin: MapPin

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle().fill(.white).frame(width: 42, height: 42)
                    .overlay(Circle().strokeBorder(color, lineWidth: 3))
                if pin.kind == .incident, let incident = pin.incident {
                    ReportIcon(kind: incident, subtype: pin.subtype, size: 30)
                } else {
                    Image(systemName: symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(color)
                }
            }
            .overlay(alignment: .topTrailing) {
                Text("\(pin.minutesLeft)′")
                    .font(.system(size: 9, weight: .heavy))
                    .padding(3)
                    .background(Circle().fill(.black.opacity(0.7)))
                    .foregroundStyle(.white)
                    .offset(x: 6, y: -6)
            }
            Image(systemName: "arrowtriangle.down.fill").font(.system(size: 10)).foregroundStyle(color).offset(y: -2)
        }
        .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
    }

    private var symbol: String {
        switch pin.kind {
        case .incident: pin.incident?.symbol ?? "exclamationmark.triangle.fill"
        case .chat: "text.bubble.fill"
        case .audio: "waveform"
        }
    }

    private var color: Color {
        switch pin.kind {
        case .incident: Color(hex: pin.incident?.colorHex ?? "#FF9F0A")
        case .chat: Color(hex: "#5E5CE6")
        case .audio: Color(hex: "#BF5AF2")
        }
    }
}

/// Mantén presionado para grabar una nota de voz (máx. 20 s); al soltar se publica.
struct VoiceNoteButton: View {
    @ObservedObject var recorder: AudioNoteRecorder
    /// Tamaño en reposo (al grabar crece).
    var size: CGFloat = 34
    let onFinish: (URL?) -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        ZStack {
            // Mismo estilo que la barra lateral: círculo de color con símbolo blanco; al grabar crece y se pone rojo.
            Circle()
                .fill(recorder.isRecording ? AnyShapeStyle(Color(hex: "#FF453A")) : AnyShapeStyle(Color(hex: "#BF5AF2").gradient))
                .contentShape(Circle())
                .frame(width: recorder.isRecording ? size + 26 : size, height: recorder.isRecording ? size + 26 : size)
            if recorder.isRecording {
                Circle()
                    .trim(from: 0, to: recorder.elapsed / AudioNoteRecorder.maxSeconds)
                    .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: size + 20, height: size + 20)
            }
            Image(systemName: "mic.fill")
                .font(.system(size: size * 0.5, weight: .bold))
                .foregroundStyle(.white)
        }
        .opacity(isEnabled ? 1 : 0.4)
        .gesture(
            LongPressGesture(minimumDuration: 0.2)
                .onEnded { _ in Task { _ = await recorder.start() } }
                .sequenced(before: DragGesture(minimumDistance: 0).onEnded { _ in onFinish(recorder.stop()) })
        )
        .animation(.spring(duration: 0.3), value: recorder.isRecording)
        .accessibilityLabel(Text("Mantén presionado para grabar una nota de voz"))
    }
}

/// Botón redondo del mapa (Centrar, Radio): círculo de 50 pt con símbolo blanco y etiqueta debajo.
struct MapRoundAction: View {
    let title: LocalizedStringKey
    let symbol: String
    let color: Color

    var body: some View {
        VStack(spacing: 2) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 50, height: 50)
                .background(color.gradient, in: Circle())
                .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .padding(.horizontal, 8).frame(height: 22)
                .liquidGlass(in: Capsule())
        }
        .frame(minWidth: 64)
    }
}

/// Hablar en la radio desde la barra lateral: mantener presionado; el texto se desplaza en una sola línea.
struct RailTalkButton: View {
    @ObservedObject var radio: WalkieTalkieStore

    var body: some View {
        VStack(spacing: 1) {
            PushToTalkButton(radio: radio, size: 34, compact: true)
                .frame(width: 64, height: 40)
            MarqueeText(text: hint, font: .system(size: 12, weight: .semibold), width: 60)
                .foregroundStyle(radio.ptt == .transmitting ? RadioPalette.red : Color.primary)
        }
        .frame(width: 64, height: 58)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Radio: mantén presionado para hablar"))
    }

    private var hint: String {
        switch radio.ptt {
        case .transmitting: String(localized: "Hablando… suelta")
        case .busy: radio.speaker.map { String(localized: "Habla \($0.alias)") } ?? String(localized: "Sala ocupada")
        case .queued: String(localized: "Turno pedido")
        case .connecting: String(localized: "Conectando…")
        case .error: String(localized: "Sin conexión")
        default: String(localized: "Mantén para hablar")
        }
    }
}

/// Texto en una sola línea: si no cabe, se desplaza de derecha a izquierda y de vuelta (no se parte en dos).
struct MarqueeText: View {
    let text: String
    var font: Font = .caption
    let width: CGFloat
    @State private var textWidth: CGFloat = 0
    @State private var phase = false

    private var overflow: CGFloat { max(0, textWidth - width) }

    var body: some View {
        Text(text)
            .font(font)
            .lineLimit(1)
            .fixedSize()
            .background(GeometryReader { proxy in
                Color.clear.preference(key: MarqueeWidthKey.self, value: proxy.size.width)
            })
            .onPreferenceChange(MarqueeWidthKey.self) { textWidth = $0 }
            .offset(x: overflow > 0 ? (phase ? -overflow / 2 : overflow / 2) : 0)
            .frame(width: width)
            .clipped()
            .task(id: "\(text)|\(Int(textWidth))") {
                phase = false
                guard overflow > 0 else { return }
                try? await Task.sleep(for: .milliseconds(600))
                withAnimation(.easeInOut(duration: max(1.2, Double(overflow) / 18)).repeatForever(autoreverses: true)) { phase = true }
            }
            .accessibilityLabel(Text(text))
    }
}

private struct MarqueeWidthKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Punto tocado en el mapa.
struct DroppedPin: Identifiable, Equatable {
    let id = UUID()
    let coordinate: CLLocationCoordinate2D
    var name: String
    var address: String

    static func == (a: DroppedPin, b: DroppedPin) -> Bool { a.id == b.id && a.name == b.name && a.address == b.address }
}

/// Tarjeta del punto tocado: nombre, dirección, distancia e «Ir aquí» (o agregar parada si ya hay ruta).
struct DroppedPinCard: View {
    let pin: DroppedPin
    let navigating: Bool
    let go: () -> Void
    let addStop: () -> Void
    let close: () -> Void
    @ObservedObject private var store = MapStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "mappin.circle.fill").font(.system(size: 34)).foregroundStyle(Color(hex: "#FF3B30"))
                VStack(alignment: .leading, spacing: 2) {
                    Text(pin.name).font(.headline).lineLimit(2)
                    if !pin.address.isEmpty { Text(pin.address).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
                    if let distance = NavigationEngine.shared.distance(to: pin.coordinate) {
                        Text(store.unit.short(distance)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Button(action: close) {
                    Image(systemName: "xmark.circle.fill").font(.title2).symbolRenderingMode(.hierarchical).foregroundStyle(.secondary)
                }
                .accessibilityLabel(Text("Cerrar"))
            }
            HStack(spacing: 10) {
                Button(action: go) {
                    Label("Ir aquí", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 46)
                }
                .buttonStyle(.accentProminent)
                if navigating {
                    Button(action: addStop) {
                        Label("Parada", systemImage: "plus.circle.fill").font(.headline).frame(minHeight: 46)
                    }
                    .buttonStyle(.bordered)
                }
                Button {
                    store.addFavorite(SavedPlace(name: pin.name, address: pin.address.isEmpty ? pin.name : pin.address, coordinate: pin.coordinate))
                } label: {
                    Image(systemName: store.isFavorite(pin.coordinate) ? "star.fill" : "star")
                        .font(.headline).frame(width: 46, height: 46)
                }
                .buttonStyle(.bordered)
                .tint(.yellow)
                .accessibilityLabel(Text("Guardar en favoritos"))
            }
        }
        .padding(16)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }
}
