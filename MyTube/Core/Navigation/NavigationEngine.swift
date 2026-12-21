import AVFoundation
import CoreLocation
import MapKit

/// Tramo de la ruta hasta una parada o el destino.
struct RouteLeg: Identifiable {
    let id = UUID()
    let place: SavedPlace
    let route: MKRoute
    let colorHex: String

    /// Colores fuertes, distintos de los del tráfico (verde, amarillo, naranja y rojo).
    static let colors = ["#1A3DFF", "#A100E0", "#00808A", "#E0007A", "#5B2BE0", "#7A4A1E", "#0A5C9E", "#3A3A4A"]
}

/// Motor de Let's Go Maps: GPS (velocidad y rumbo), ruta con instrucciones por voz, recálculo,
/// monedas y diamantes en el camino, paradas, peajes y registro de cada viaje.
@MainActor
final class NavigationEngine: NSObject, ObservableObject {
    static let shared = NavigationEngine()

    @Published private(set) var location: CLLocation?
    @Published private(set) var heading: CLLocationDirection = 0
    @Published private(set) var speed: CLLocationSpeed = 0
    @Published private(set) var route: MKRoute?
    @Published private(set) var destination: SavedPlace? { didSet { persist() } }
    /// Paradas antes del destino, en orden.
    @Published private(set) var stops: [SavedPlace] = [] { didSet { persist() } }
    /// Tramos de la ruta (uno por parada y el último al destino), cada uno con su color.
    @Published private(set) var legs: [RouteLeg] = []
    /// Peajes de toda la ruta, en orden de paso.
    @Published private(set) var tolls: [RouteToll] = []
    /// Apple indica peajes pero no están en nuestra lista (por ejemplo, fuera de Colombia).
    @Published private(set) var hasUnknownTolls = false
    @Published private(set) var nextInstruction: String?
    @Published private(set) var distanceToNextStep: CLLocationDistance?
    @Published private(set) var remainingDistance: CLLocationDistance?
    @Published private(set) var eta: Date?
    @Published private(set) var collectibles: [Collectible] = []
    @Published private(set) var trip: TripRecord? { didSet { persistTripThrottled() } }
    /// Última recompensa recogida (para la animación en pantalla).
    @Published private(set) var lastReward: Collectible.Kind?
    /// Último aviso hablado (se muestra también como tarjeta).
    @Published private(set) var banner: String?
    @Published private(set) var isCalculating = false
    /// Alternativas hacia el próximo punto de la ruta.
    @Published private(set) var routeOptions: [RouteOption] = []
    @Published private(set) var selectedOption: UUID?
    /// Se están comparando rutas en pantalla.
    @Published var showsOptions = false
    /// Bicicleta o transporte público: tiempo estimado; la ruta se abre en Apple Maps.
    @Published private(set) var externalETA: TimeInterval?
    @Published var authorizationDenied = false

    private let manager = CLLocationManager()
    private let store = MapStore.shared
    private let speech = AVSpeechSynthesizer()
    private var stepIndex = 0
    private var announcedStep: (index: Int, stage: Int) = (-1, -1)
    private var offRouteCount = 0
    /// Distancia a la ruta en la lectura anterior: si crece lectura tras lectura, el conductor se está alejando.
    private var lastOffRoute: CLLocationDistance = 0
    private var distanceSinceReward: CLLocationDistance = 0
    private var rewardCount = 0
    private var bannerTask: Task<Void, Never>?
    private var restored = false
    /// Evita repetir avisos: al llegar, al recalcular y frases idénticas seguidas.
    private var arriving = false
    private var lastReroute = Date.distantPast
    /// Ya estuvo sobre la ruta. Al iniciar lejos de la vía (parqueadero, edificio) la ruta empieza en la calle
    /// más cercana: sin esto se recalculaba sin fin.
    private var joinedRoute = false
    private var lastSpoken: (text: String, at: Date)?

    /// Viaje en vivo: enlace activo y cuándo se envió la última posición.
    @Published private(set) var liveShareID: UUID? = UserDefaults.standard.string(forKey: "letsgo.liveShare").flatMap(UUID.init) {
        didSet { UserDefaults.standard.set(liveShareID?.uuidString, forKey: "letsgo.liveShare") }
    }
    private var lastSharePush = Date.distantPast
    private var shareRouteDirty = true
    private var sharePushing = false
    var liveShareURL: URL? { liveShareID.map(LetsGoCloud.liveShareURL) }
    /// Solo la ubicación (sin viaje): sigue hasta que el conductor la detenga o venza el enlace (12 h).
    @Published private(set) var sharesLocationOnly = UserDefaults.standard.bool(forKey: "letsgo.liveShareLocation") {
        didSet { UserDefaults.standard.set(sharesLocationOnly, forKey: "letsgo.liveShareLocation") }
    }
    private var lastPersist = Date.distantPast
    private var legColors: [UUID: Int] = [:]
    /// Descarta cálculos de ruta que quedaron viejos.
    private var routeRequest = 0
    private var avoidsTolls = false
    /// Tiempo real con tráfico ÷ tiempo previsto al calcular la ruta.
    private var trafficFactor = 1.0
    private var lastTrafficCheck = Date.distantPast
    private var checkingTraffic = false
    static let trafficInterval: TimeInterval = 180

    var language: GameLanguage { GameLanguage.current }
    var isNavigating: Bool { route != nil }
    /// El asistente está hablando (el modo manos libres no escucha mientras tanto).
    var isSpeaking: Bool { speech.isSpeaking }
    /// A dónde lleva la ruta ahora: la parada si hay una, si no el destino.
    var routeTarget: SavedPlace? { stops.first ?? destination }
    var isTripActive: Bool { trip != nil }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        // Sin filtro de distancia: una lectura por segundo a ritmo constante, para animar el vehículo sin saltos.
        manager.distanceFilter = kCLDistanceFilterNone
        manager.headingFilter = 3
    }

    // MARK: - Ubicación

    func start() {
        restoreIfNeeded()
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            authorizationDenied = true
        default:
            break
        }
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
    }

    func stopIfIdle() {
        guard !needsBackgroundLocation else { return }
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
    }

    // MARK: - Segundo plano

    /// La pantalla del mapa está abierta (aunque la app pase a segundo plano).
    var mapInUse = false { didSet { refreshBackgroundMode() } }

    /// Qué mantiene viva la ubicación con la app en segundo plano: un viaje, el viaje compartido en vivo,
    /// un SOS activo, la Radio de conductores encendida, el mapa abierto mientras el conductor se deja ver,
    /// o ser miembro de una sala privada con el seguimiento de flota activado.
    var needsBackgroundLocation: Bool {
        let rooms = RadioRoomsStore.shared
        // El mapa abierto también: como Waze o Apple Maps, sigue ubicando aunque se cambie de app.
        return isTripActive || liveShareID != nil || LetsGoCloud.shared.sosActive
            || WalkieTalkieStore.shared.started || mapInUse
            || (rooms.isInPrivateRoom && rooms.backgroundTracking)
    }

    /// Única regla para la ubicación en segundo plano: se llama cada vez que cambia una de esas razones.
    /// No detiene la ubicación en primer plano; solo decide si sigue al salir de la app.
    func refreshBackgroundMode() {
        let needs = needsBackgroundLocation
        if needs { start() }
        manager.allowsBackgroundLocationUpdates = needs
        manager.showsBackgroundLocationIndicator = needs
        // Sin esto iOS pausa la ubicación en segundo plano cuando cree que el carro está quieto (semáforo,
        // trancón) y no la reanuda hasta volver a la app: el mapa y el SOS dejaban de moverse.
        manager.pausesLocationUpdatesAutomatically = !needs
    }

    // MARK: - Viajes

    /// Empieza un viaje libre (sin destino) o con destino.
    func startTrip(to place: SavedPlace? = nil) async {
        start()
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.pausesLocationUpdatesAutomatically = false
        let origin = location
        trip = TripRecord(startedAt: Date(), startName: await placeName(origin) ?? String(localized: "Mi ubicación"),
                          startLatitude: origin?.coordinate.latitude ?? 0, startLongitude: origin?.coordinate.longitude ?? 0,
                          vehicle: store.profile.vehicle)
        distanceSinceReward = 0
        rewardCount = 0
        // Volvió a la vía: su solicitud de ayuda se retira del mapa.
        if LetsGoCloud.shared.closeMyHelp() {
            showBanner(language.t("Retiré tu solicitud de ayuda del mapa.", "Your help request was removed from the map."))
        }
        remindPicoYPlaca()
        if let place {
            await navigate(to: place)
        } else {
            say(language.t("Viaje iniciado. ¡Buen camino!", "Trip started. Have a good drive!"), .info)
        }
    }

    func endTrip(arrived: Bool = false) async {
        guard var current = trip else { return }
        current.endedAt = Date()
        current.arrived = arrived
        if let last = location {
            current.endLatitude = last.coordinate.latitude
            current.endLongitude = last.coordinate.longitude
            let geocoded = await placeName(last)
            // El destino real solo si llegó; si no, donde terminó (el destino buscado queda aparte).
            current.endName = arrived ? (destination?.name ?? geocoded) : (geocoded ?? destination?.name)
        }
        store.saveTrip(current)
        store.saveActive(nil)
        let minutes = Int(current.duration / 60)
        let distance = store.unit.spoken(current.distanceMeters, language: language)
        var summary = language.t("Viaje terminado: \(distance) en \(minutes) minutos.", "Trip finished: \(distance) in \(minutes) minutes.")
        if RemoteConfigStore.shared.config.rewards.enabled {
            summary += language.t(" Ganaste \(current.coins) monedas y \(current.diamonds) diamantes.", " You earned \(current.coins) coins and \(current.diamonds) diamonds.")
        }
        say(summary, .info)
        if !sharesLocationOnly { stopLiveShare(arrived ? "arrived" : "ended") }
        trip = nil
        clearRoute()
        refreshBackgroundMode()
        // Si registró gastos, el asistente pregunta si quiere oírlos.
        MapAssistant.shared.offerExpenses(of: current.id)
    }

    // MARK: - Ruta

    func navigate(to place: SavedPlace) async {
        destination = place
        guard store.travelMode.routesInApp else {
            clearGuidance()
            let mode = store.travelMode
            if let origin = location { externalETA = await RouteOptions.estimate(from: origin.coordinate, to: place, mode: mode) }
            return
        }
        externalETA = nil
        if trip != nil { rememberPlanned(place) }
        avoidsTolls = false
        clearOptions()
        if trip == nil {
            await startTrip(to: nil)
        }
        rememberPlanned(place)
        await calculateRoute(announce: true)
        Task { await self.loadOptions() }
    }

    /// Solo si hoy aplica a la placa del conductor en la ciudad donde está.
    private func remindPicoYPlaca() {
        guard let plate = store.profile.plate, !plate.isEmpty, let location,
              let city = PicoYPlaca.city(near: location.coordinate),
              let result = PicoYPlaca.check(plate: plate, city: city), !result.finished else { return }
        say(PicoYPlaca.reminder(result, language), .alert)
    }

    private func rememberPlanned(_ place: SavedPlace) {
        guard var current = trip else { return }
        current.plannedName = place.name
        current.plannedLatitude = place.latitude
        current.plannedLongitude = place.longitude
        trip = current
    }

    /// Quitar la ruta sin haber arrancado: si casi no se movió, el viaje no se guarda.
    func cancelRoute() async {
        clearRoute()
        guard let current = trip else { return }
        if current.distanceMeters < 300 {
            trip = nil
            store.saveActive(nil)
            refreshBackgroundMode()
            stopIfIdle()
            say(language.t("Ruta cancelada.", "Route canceled."), .info)
        } else {
            say(language.t("Ruta quitada. Sigues en viaje libre.", "Route removed. You're on a free drive."), .info)
        }
    }

    private func clearOptions() {
        routeOptions = []
        selectedOption = nil
        showsOptions = false
    }

    /// Zonas poco seguras vigentes que reportó la comunidad.
    private var unsafeAreas: [UnsafeArea] {
        LetsGoCloud.shared.unsafeZones.map { UnsafeArea(latitude: $0.latitude, longitude: $0.longitude, radius: $0.zoneRadius) }
    }

    /// Busca otras rutas hacia el próximo punto; se sigue navegando por la actual hasta que se elija otra.
    func loadOptions() async {
        guard let target = routeTarget, let origin = location, let current = route else { return }
        let request = routeRequest
        let options = await RouteOptions.load(from: origin.coordinate, to: target, vehicle: vehicleForTolls, mode: store.travelMode,
                                              areas: unsafeAreas)
        guard request == routeRequest, options.count > 1 else { return }
        routeOptions = options
        selectedOption = options.first {
            RouteOptions.isSame(time: $0.time, distance: $0.distance, as: current.expectedTravelTime, distance: current.distance)
        }?.id
        showsOptions = true
        say(language.t("Hay \(options.count) rutas. Di, por ejemplo, ruta dos o sin peajes.", "There are \(options.count) routes. Say, for example, route two or without tolls."), .info)
    }

    func selectOption(_ id: UUID, announce: Bool = false) {
        guard let option = routeOptions.first(where: { $0.id == id }), let first = legs.first else { return }
        selectedOption = id
        avoidsTolls = option.avoidsTolls
        legs = [RouteLeg(place: first.place, route: option.route, colorHex: first.colorHex)] + legs.dropFirst()
        start(route: option.route)
        if announce {
            let time = max(1, Int(option.time / 60))
            say(language.t("Tomamos esa ruta: unos \(time) minutos. ", "Taking that route: about \(time) minutes. ") + (option.isTollFree ? language.t("Sin peajes.", "No tolls.") : TollBook.spoken(tolls, unknown: hasUnknownTolls, language)))
        }
    }

    func dismissBanner() {
        bannerTask?.cancel()
        banner = nil
        speech.stopSpeaking(at: .word)
    }

    /// Empieza a guiar por esta ruta (tramo actual).
    private func start(route newRoute: MKRoute) {
        route = newRoute
        trafficFactor = 1
        lastTrafficCheck = Date()
        stepIndex = newRoute.steps.firstIndex { !$0.instructions.isEmpty } ?? 0
        announcedStep = (-1, -1)
        offRouteCount = 0
        lastOffRoute = 0
        arriving = false
        joinedRoute = false
        shareRouteDirty = true
        updateTolls()
        placeCollectibles(along: newRoute)
        updateProgress()
    }

    /// Quita la guía en pantalla pero conserva el destino.
    private func clearGuidance() {
        routeRequest += 1
        clearOptions()
        route = nil
        legs = []
        tolls = []
        hasUnknownTolls = false
        nextInstruction = nil
        distanceToNextStep = nil
        remainingDistance = nil
        eta = nil
        collectibles = []
    }

    func clearRoute() {
        arriving = false
        shareRouteDirty = true
        externalETA = nil
        clearOptions()
        avoidsTolls = false
        route = nil
        destination = nil
        routeRequest += 1
        stops = []
        legs = []
        legColors = [:]
        tolls = []
        hasUnknownTolls = false
        nextInstruction = nil
        distanceToNextStep = nil
        remainingDistance = nil
        eta = nil
        collectibles = []
        stepIndex = 0
    }

    /// Agrega una parada antes del destino y dice a cuánto queda.
    func addStop(_ place: SavedPlace) async {
        guard destination != nil else {
            await navigate(to: place)
            return
        }
        stops.append(place)
        if let estimate = await estimate(to: place) {
            say(language.t("Nueva parada: \(place.name), a \(store.unit.spoken(estimate.distance, language: language)), unos \(max(1, Int(estimate.time / 60))) minutos. Después seguimos hacia \(destination?.name ?? "")." ,
                           "New stop: \(place.name), \(store.unit.spoken(estimate.distance, language: language)) away, about \(max(1, Int(estimate.time / 60))) minutes. Then we continue to \(destination?.name ?? "")."))
        }
        await calculateRoute(announce: false)
    }

    func removeStop(_ id: UUID) async {
        guard stops.contains(where: { $0.id == id }) else { return }
        stops.removeAll { $0.id == id }
        await calculateRoute(announce: false)
    }

    /// "¿Cómo está el tráfico?": consulta el tiempo actual hasta el próximo punto de la ruta.
    func announceTraffic() {
        guard let target = routeTarget, let route else {
            say(language.t("Inicia una ruta y te digo cómo está el tráfico.", "Start a route and I'll tell you about traffic."))
            return
        }
        let averageSpeed = route.distance / max(route.expectedTravelTime, 1)
        Task { [weak self] in
            guard let self else { return }
            guard let fresh = await self.estimate(to: target) else {
                self.say(self.language.t("No pude consultar el tráfico ahora.", "I couldn't check traffic right now."))
                return
            }
            let minutes = max(1, Int(fresh.time / 60))
            let extra = Int((fresh.time - fresh.distance / max(averageSpeed, 1)) / 60)
            let state = extra >= 5 ? self.language.t("Hay demoras de unos \(extra) minutos.", "There are delays of about \(extra) minutes.")
                                   : self.language.t("Sin demoras nuevas.", "No new delays.")
            self.say(self.language.t("Faltan unos \(minutes) minutos a \(target.name) con el tráfico actual. \(state)",
                                     "About \(minutes) minutes to \(target.name) in current traffic. \(state)"))
        }
    }

    /// "¿Cuántos peajes hay?"
    func announceTolls() {
        say(TollBook.spoken(tolls, unknown: hasUnknownTolls, language))
    }

    /// Distancia y tiempo estimados en auto hasta un lugar.
    func estimate(to place: SavedPlace) async -> (distance: CLLocationDistance, time: TimeInterval)? {
        guard let origin = location else { return nil }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin.coordinate))
        request.destination = place.mapItem
        request.transportType = .automobile
        guard let response = try? await MKDirections(request: request).calculateETA() else { return nil }
        return (response.distance, response.expectedTravelTime)
    }

    /// Calcula todos los tramos. `onlyCurrentLeg`: al salirse de la ruta se rehace solo el tramo actual.
    private func calculateRoute(announce: Bool, onlyCurrentLeg: Bool = false) async {
        guard let finalPlace = destination, let origin = location else { return }
        routeRequest += 1
        let request = routeRequest
        isCalculating = true
        defer { if request == routeRequest { isCalculating = false } }

        let places = stops + [finalPlace]
        var from = origin.coordinate
        var fresh: [RouteLeg] = []
        var crossesZone = false
        let reuseLater = onlyCurrentLeg && legs.count == places.count
        for (index, place) in places.enumerated() {
            if reuseLater, index > 0 {
                fresh.append(legs[index])
                continue
            }
            let found = await Self.directions(from: from, to: place, avoidTolls: avoidsTolls, mode: store.travelMode, areas: unsafeAreas)
            guard request == routeRequest else { return }
            guard let found else {
                say(language.t("No encontré una ruta hacia \(place.name).", "I couldn't find a route to \(place.name)."), .navigation)
                if index == 0 { return }
                break
            }
            fresh.append(RouteLeg(place: place, route: found.route, colorHex: color(for: place)))
            if found.crossesUnsafeZone { crossesZone = true }
            from = place.coordinate
        }
        guard let current = fresh.first?.route else { return }
        legs = fresh
        // Las alternativas se calcularon desde otro punto.
        clearOptions()
        start(route: current)
        if announce {
            let distance = fresh.reduce(0) { $0 + $1.route.distance }
            let minutes = Int(fresh.reduce(0) { $0 + $1.route.expectedTravelTime } / 60)
            var text = language.t("Vamos a \(finalPlace.name): \(store.unit.spoken(distance, language: language)), unos \(minutes) minutos.",
                                  "Heading to \(finalPlace.name): \(store.unit.spoken(distance, language: language)), about \(minutes) minutes.")
            if !tolls.isEmpty || hasUnknownTolls { text += " " + TollBook.spoken(tolls, unknown: hasUnknownTolls, language) }
            say(text, .navigation)
        }
        // No hubo ruta que evitara todas las zonas reportadas: se avisa al iniciar (no en cada recálculo).
        if crossesZone, announce {
            say(language.t("Atención: no encontré una ruta que evite todas las zonas reportadas como poco seguras.",
                           "Heads up: I couldn't find a route that avoids every area reported as unsafe."), .navigation)
        }
    }

    /// Ruta hacia el lugar. Si hay zonas poco seguras, pide alternativas a Apple y elige la más rápida
    /// que no pase por ninguna; si todas pasan, devuelve la más rápida y lo indica.
    private static func directions(from origin: CLLocationCoordinate2D, to place: SavedPlace, avoidTolls: Bool, mode: TravelMode,
                                   areas: [UnsafeArea]) async -> (route: MKRoute, crossesUnsafeZone: Bool)? {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = place.mapItem
        request.transportType = mode == .walk ? .walking : .automobile
        if avoidTolls { request.tollPreference = .avoid }
        // Solo se piden alternativas cuando hay zonas que evitar: así el recálculo normal sigue siendo rápido.
        request.requestsAlternateRoutes = !areas.isEmpty
        guard let routes = try? await MKDirections(request: request).calculate().routes, let fastest = routes.first else { return nil }
        guard !areas.isEmpty else { return (fastest, false) }
        if let safe = routes.sorted(by: { $0.expectedTravelTime < $1.expectedTravelTime })
            .first(where: { !RouteOptions.crosses($0.polyline, areas: areas) }) {
            return (safe, false)
        }
        return (fastest, true)
    }

    /// A pie no hay peajes; en moto se paga la tarifa de moto (exenta en Colombia).
    private var vehicleForTolls: VehicleKind {
        switch store.travelMode {
        case .moto, .walk: .motorcycle
        default: store.profile.vehicle
        }
    }

    /// Cambió el tipo de transporte: se recalcula la ruta.
    func travelModeChanged() async {
        guard let place = destination else { return }
        await navigate(to: place)
    }

    /// Cada parada conserva su color aunque se agreguen o quiten otras.
    private func color(for place: SavedPlace) -> String {
        if legColors[place.id] == nil {
            let used = Set(legColors.values)
            legColors[place.id] = RouteLeg.colors.indices.first { !used.contains($0) } ?? legColors.count
        }
        return RouteLeg.colors[(legColors[place.id] ?? 0) % RouteLeg.colors.count]
    }

    private func updateTolls() {
        let book = KnowledgeBase.tolls
        var points: [MKMapPoint] = []
        for leg in legs { points += TollBook.points(of: leg.route.polyline) }
        let vehicle = vehicleForTolls
        tolls = TollBook.tolls(along: points, in: book).map { RouteToll(toll: $0, price: $0.price(for: vehicle)) }
        hasUnknownTolls = tolls.isEmpty && legs.contains { $0.route.hasTolls }
    }

    /// Monedas y diamantes sobre la ruta según la configuración del portal.
    private func placeCollectibles(along route: MKRoute) {
        let rewards = RemoteConfigStore.shared.config.rewards
        guard rewards.enabled else {
            collectibles = []
            return
        }
        let spacing = rewards.spacing
        guard route.polyline.pointCount > 1 else {
            collectibles = []
            return
        }
        let points = route.polyline.points()
        var items: [Collectible] = []
        var accumulated: CLLocationDistance = 0
        var count = 0
        for i in 1..<route.polyline.pointCount {
            let a = points[i - 1], b = points[i]
            accumulated += a.distance(to: b)
            if accumulated >= spacing {
                accumulated = 0
                count += 1
                items.append(Collectible(kind: count % rewards.diamondEvery == 0 ? .diamond : .coin, coordinate: b.coordinate))
            }
        }
        collectibles = items
    }

    // MARK: - Actualizaciones de posición

    fileprivate func handle(_ newLocation: CLLocation) {
        guard newLocation.horizontalAccuracy >= 0, newLocation.horizontalAccuracy < 80 else { return }
        let previous = location
        location = newLocation
        speed = max(0, newLocation.speed)
        if newLocation.course >= 0, newLocation.speed > 2 { heading = newLocation.course }

        if var current = trip, let previous {
            let moved = newLocation.distance(from: previous)
            // Detenido, el GPS tiembla unos metros: eso no es recorrido.
            if moved < 200, newLocation.speed > 0.5 || moved > newLocation.horizontalAccuracy {
                current.distanceMeters += moved
                current.maxSpeed = max(current.maxSpeed, speed)
                trip = current
                rewardByDistance(moved)
            }
        }
        collectNearby(newLocation)
        warnUnsafeZones(newLocation)
        pushLiveShare()
        if isNavigating {
            updateProgress()
            checkTraffic()
        } else if routeTarget != nil, !isCalculating, restored {
            // Ruta guardada: se recalcula al tener la primera posición.
            restored = false
            Task { await calculateRoute(announce: true) }
        }
    }

    /// Sin ruta, las recompensas llegan por distancia recorrida.
    private func rewardByDistance(_ moved: CLLocationDistance) {
        let rewards = RemoteConfigStore.shared.config.rewards
        guard !isNavigating, rewards.enabled else { return }
        distanceSinceReward += moved
        if distanceSinceReward >= rewards.spacing {
            distanceSinceReward = 0
            rewardCount += 1
            award(rewardCount % rewards.diamondEvery == 0 ? .diamond : .coin)
        }
    }

    /// Zonas poco seguras ya avisadas (una vez por zona).
    private var warnedZones: Set<UUID> = []

    /// Aviso de voz al acercarse a una zona reportada como poco segura (a 300 m de su borde).
    private func warnUnsafeZones(_ location: CLLocation) {
        guard speed > 3 else { return }
        for zone in LetsGoCloud.shared.unsafeZones where !warnedZones.contains(zone.id) {
            let distance = CLLocation(latitude: zone.latitude, longitude: zone.longitude).distance(from: location)
            guard distance < zone.zoneRadius + 300 else { continue }
            warnedZones.insert(zone.id)
            say(language.t("Atención: te acercas a una zona reportada como poco segura.",
                           "Heads up: you're approaching an area reported as unsafe."), .alert)
            return
        }
    }

    private func collectNearby(_ location: CLLocation) {
        let reach: CLLocationDistance = max(35, speed * 2)
        let caught = collectibles.filter {
            CLLocation(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude).distance(from: location) < reach
        }
        guard !caught.isEmpty else { return }
        collectibles.removeAll { item in caught.contains(item) }
        for item in caught { award(item.kind) }
    }

    private func award(_ kind: Collectible.Kind) {
        store.collect(kind)
        if var current = trip {
            if kind == .coin { current.coins += 1 } else { current.diamonds += 1 }
            trip = current
        }
        lastReward = kind
        Task { await SoundFX.shared.play(kind == .diamond ? .fanfare : .correct) }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            self?.lastReward = nil
        }
    }

    private func updateProgress() {
        guard let route, let location else { return }
        let steps = route.steps
        // Avanza al siguiente paso cuando se pasa por su inicio.
        while stepIndex < steps.count - 1 {
            let step = steps[stepIndex]
            let start = Self.start(of: step)
            if CLLocation(latitude: start.latitude, longitude: start.longitude).distance(from: location) < 25 || step.instructions.isEmpty {
                stepIndex += 1
            } else {
                break
            }
        }
        let step = steps[min(stepIndex, steps.count - 1)]
        let target = Self.start(of: step)
        let distance = CLLocation(latitude: target.latitude, longitude: target.longitude).distance(from: location)
        nextInstruction = step.instructions.isEmpty ? nil : step.instructions
        distanceToNextStep = distance

        // Distancia restante: lo que falta del paso actual + los siguientes.
        let rest = steps.dropFirst(stepIndex + 1).reduce(0) { $0 + $1.distance }
        let laterLegs = legs.dropFirst()
        remainingDistance = distance + rest + laterLegs.reduce(0) { $0 + $1.route.distance }
        let averageSpeed = route.distance / max(route.expectedTravelTime, 1)
        eta = Date().addingTimeInterval((distance + rest) / max(averageSpeed, 1) * trafficFactor + laterLegs.reduce(0) { $0 + $1.route.expectedTravelTime })

        announceStep(index: stepIndex, instruction: step.instructions, distance: distance)

        // Llegada a la parada: se sigue hacia la próxima o el destino.
        guard !arriving else { return }
        if let stop = stops.first, CLLocation(latitude: stop.latitude, longitude: stop.longitude).distance(from: location) < 50 {
            arriving = true
            let next = stops.dropFirst().first?.name ?? destination?.name ?? ""
            say(language.t("Llegaste a \(stop.name). Cuando sigas, te llevo a \(next).", "You've arrived at \(stop.name). When you continue, I'll take you to \(next)."), .navigation)
            stops.removeFirst()
            if !legs.isEmpty { legs.removeFirst() }
            self.route = nil
            Task {
                try? await Task.sleep(for: .seconds(4))
                await calculateRoute(announce: true)
            }
            return
        }
        // Llegada al destino
        if stops.isEmpty, let destination,
           CLLocation(latitude: destination.latitude, longitude: destination.longitude).distance(from: location) < 40 {
            arriving = true
            say(language.t("Llegaste a \(destination.name).", "You've arrived at \(destination.name)."), .navigation)
            Task { await endTrip(arrived: true) }
            return
        }

        // Fuera de la ruta: se recalcula rápido si el conductor se desvía o se pasa un cruce.
        let offRoute = distanceFromRoute(location, route)
        let tolerance = max(45, location.horizontalAccuracy * 1.3)
        // Pasarse un cruce: ya lejos de la línea y alejándose más en cada lectura, en movimiento.
        let movingAway = offRoute > 30 && offRoute > lastOffRoute + 3 && speed > 3
        lastOffRoute = offRoute
        if offRoute < 35 { joinedRoute = true }
        if joinedRoute, offRoute > tolerance || movingAway {
            offRouteCount += 1
            // Muy lejos basta una lectura; si no, dos seguidas (filtra un salto aislado del GPS).
            let needed = offRoute > 120 ? 1 : 2
            if offRouteCount >= needed, !isCalculating, Date().timeIntervalSince(lastReroute) > 8 {
                offRouteCount = 0
                lastReroute = Date()
                say(language.t("Recalculando la ruta.", "Recalculating."), .navigation)
                Task { await calculateRoute(announce: false, onlyCurrentLeg: true) }
            }
        } else {
            offRouteCount = 0
        }
    }

    // MARK: - Tráfico

    /// Cada 3 minutos pide a Apple el tiempo actual con tráfico del tramo. Si se demora bastante más,
    /// avisa y vuelve a calcular la ruta por si hay una mejor.
    private func checkTraffic() {
        guard store.showTraffic, !checkingTraffic, !isCalculating, let target = routeTarget, let route, let remaining = remainingDistance,
              Date().timeIntervalSince(lastTrafficCheck) > Self.trafficInterval else { return }
        lastTrafficCheck = Date()
        let laterDistance = legs.dropFirst().reduce(0) { $0 + $1.route.distance }
        let legDistance = max(0, remaining - laterDistance)
        let planned = legDistance / max(route.distance / max(route.expectedTravelTime, 1), 1)
        guard planned > 120 else { return }
        let request = routeRequest
        let previous = trafficFactor
        checkingTraffic = true
        Task { [weak self] in
            let fresh = await self?.estimate(to: target)
            guard let self else { return }
            self.checkingTraffic = false
            guard let fresh, request == self.routeRequest else { return }
            self.trafficFactor = Self.trafficFactor(planned: planned, current: fresh.time)
            let extra = planned * (self.trafficFactor - previous)
            guard extra >= 300 else { return }
            let minutes = Int((extra / 60).rounded())
            self.say(self.language.t("Hay más tráfico: unos \(minutes) minutos más. Busco la mejor ruta.",
                                     "Traffic is heavier: about \(minutes) more minutes. Looking for the best route."), .alert)
            await self.calculateRoute(announce: false, onlyCurrentLeg: true)
        }
    }

    /// Entre 0,5 y 5, para que un dato raro no descuadre la llegada.
    nonisolated static func trafficFactor(planned: TimeInterval, current: TimeInterval) -> Double {
        guard planned > 0, current > 0 else { return 1 }
        return min(5, max(0.5, current / planned))
    }

    /// Avisos a 500 m, 150 m y al llegar al giro.
    private func announceStep(index: Int, instruction: String, distance: CLLocationDistance) {
        guard !instruction.isEmpty else { return }
        let stage = distance < 40 ? 3 : (distance < 160 ? 2 : (distance < 520 ? 1 : 0))
        guard stage > 0, (index, stage) != announcedStep else { return }
        if announcedStep.index == index, announcedStep.stage >= stage { return }
        announcedStep = (index, stage)
        if stage == 3 {
            say(instruction, .navigation)
        } else {
            say(language.t("En \(store.unit.spoken(distance, language: language)), ", "In \(store.unit.spoken(distance, language: language)), ") + instruction, .navigation)
        }
    }

    /// Primer punto del tramo (donde está el giro).
    static func start(of step: MKRoute.Step) -> CLLocationCoordinate2D {
        step.polyline.pointCount > 0 ? step.polyline.points()[0].coordinate : step.polyline.coordinate
    }

    private func distanceFromRoute(_ location: CLLocation, _ route: MKRoute) -> CLLocationDistance {
        let point = MKMapPoint(location.coordinate)
        guard route.polyline.pointCount > 1 else { return 0 }
        let points = route.polyline.points()
        var best = CLLocationDistance.greatestFiniteMagnitude
        for i in 1..<route.polyline.pointCount {
            best = min(best, Self.distance(from: point, toSegment: points[i - 1], points[i]))
        }
        return best
    }

    nonisolated static func distance(from p: MKMapPoint, toSegment a: MKMapPoint, _ b: MKMapPoint) -> CLLocationDistance {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return p.distance(to: a) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return p.distance(to: MKMapPoint(x: a.x + t * dx, y: a.y + t * dy))
    }

    // MARK: - Viaje guardado

    private func persist() {
        guard let trip else { return }
        store.saveActive(.init(trip: trip, destination: destination, stop: nil, stops: stops))
    }

    /// La distancia y las monedas cambian a menudo: se guardan como máximo cada 20 s.
    private func persistTripThrottled() {
        guard trip != nil else { return }
        guard Date().timeIntervalSince(lastPersist) > 20 else { return }
        lastPersist = Date()
        persist()
    }

    /// Al abrir de nuevo, retoma el viaje y la ruta que quedaron en curso.
    private func restoreIfNeeded() {
        guard trip == nil, !restored, let active = store.activeTrip else { return }
        trip = active.trip
        destination = active.destination
        stops = active.stops ?? [active.stop].compactMap { $0 }
        restored = true
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.pausesLocationUpdatesAutomatically = false
    }

    static func bearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    // MARK: - Viaje en vivo

    /// Crea (o reutiliza) el enlace para que otros vean el recorrido en tiempo real. Inicia el viaje si no hay uno.
    /// `locationOnly`: compartir solo dónde estoy, sin iniciar un viaje.
    func startLiveShare(locationOnly: Bool = false) async throws -> URL {
        if let url = liveShareURL { return url }
        if locationOnly {
            start()
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
            manager.pausesLocationUpdatesAutomatically = false
        } else if trip == nil {
            await startTrip(to: nil)
        }
        sharesLocationOnly = locationOnly
        var fields = shareFields(includeRoute: true)
        fields["name"] = String(store.profile.nickname.prefix(40))
        fields["avatar"] = String(store.profile.avatar.prefix(40))
        let id = try await LetsGoCloud.shared.createLiveShare(fields)
        liveShareID = id
        lastSharePush = Date()
        shareRouteDirty = false
        return LetsGoCloud.liveShareURL(id)
    }

    /// Deja de compartir: la página muestra «llegó» o «terminó» una hora y luego el enlace vence.
    func stopLiveShare(_ status: String = "ended") {
        guard let id = liveShareID else { return }
        liveShareID = nil
        if sharesLocationOnly, trip == nil {
            refreshBackgroundMode()
            stopIfIdle()
        }
        sharesLocationOnly = false
        var fields = shareFields(includeRoute: false)
        fields["status"] = status
        Task { try? await LetsGoCloud.shared.updateLiveShare(id, fields) }
    }

    /// Cada 5 s como máximo; la ruta solo cuando cambia.
    private func pushLiveShare() {
        guard let id = liveShareID, !sharePushing, Date().timeIntervalSince(lastSharePush) >= 5 else { return }
        lastSharePush = Date()
        sharePushing = true
        let includeRoute = shareRouteDirty
        shareRouteDirty = false
        let fields = shareFields(includeRoute: includeRoute)
        Task { [weak self] in
            do {
                try await LetsGoCloud.shared.updateLiveShare(id, fields)
            } catch {
                if includeRoute { self?.shareRouteDirty = true }
            }
            self?.sharePushing = false
        }
    }

    private func shareFields(includeRoute: Bool) -> [String: Any] {
        var fields: [String: Any] = [:]
        if let location {
            fields["lat"] = (location.coordinate.latitude * 1e5).rounded() / 1e5
            fields["lng"] = (location.coordinate.longitude * 1e5).rounded() / 1e5
            fields["speed"] = max(0, location.speed)
        }
        fields["heading"] = heading
        let target = destination
        fields["dest_name"] = target.map { String($0.name.prefix(120)) } ?? NSNull()
        fields["dest_lat"] = target?.latitude ?? NSNull()
        fields["dest_lng"] = target?.longitude ?? NSNull()
        fields["eta"] = eta.map { ISO8601DateFormatter().string(from: $0) } ?? NSNull()
        fields["remaining_m"] = remainingDistance ?? NSNull()
        if includeRoute { fields["route"] = Self.sharedRoute(legs.map(\.route)) }
        return fields
    }

    /// Ruta simplificada para la web: como máximo ~800 puntos con 5 decimales.
    static func sharedRoute(_ routes: [MKRoute]) -> [[Double]] {
        var points: [[Double]] = []
        let total = routes.reduce(0) { $0 + $1.polyline.pointCount }
        guard total > 0 else { return [] }
        let step = max(1, total / 800)
        var index = 0
        for route in routes {
            let raw = route.polyline.points()
            for i in 0..<route.polyline.pointCount {
                defer { index += 1 }
                guard index % step == 0 || i == route.polyline.pointCount - 1 else { continue }
                let c = raw[i].coordinate
                points.append([(c.latitude * 1e5).rounded() / 1e5, (c.longitude * 1e5).rounded() / 1e5])
            }
        }
        return points
    }

    // MARK: - Voz y avisos

    /// `kind`: el modo de voz decide si se dice (el aviso escrito siempre aparece).
    func say(_ text: String, _ kind: SpeechKind = .requested) {
        showBanner(text)
        guard store.voiceMode.allows(kind) else { return }
        // La misma frase automática no se repite en 30 s (lo que pide el conductor sí).
        if kind != .requested, let last = lastSpoken, last.text == text, Date().timeIntervalSince(last.at) < 30 { return }
        lastSpoken = (text, Date())
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = VoiceCatalog.voice(for: language)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(AppSettings.shared.voiceRate)
        speech.speak(utterance)
    }

    func showBanner(_ text: String) {
        banner = text
        bannerTask?.cancel()
        bannerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.banner = nil
        }
    }

    func placeName(_ location: CLLocation?) async -> String? {
        guard let location else { return nil }
        let placemarks = try? await CLGeocoder().reverseGeocodeLocation(location)
        guard let first = placemarks?.first else { return nil }
        return [first.thoroughfare, first.locality].compactMap { $0 }.joined(separator: ", ")
    }

    // MARK: - Búsqueda de servicios

    func search(_ service: ServiceKind) async -> [MKMapItem] {
        await search(text: service.query(language), category: service.poiCategory, radius: service.searchRadiusMeters)
    }

    func search(text: String, category: MKPointOfInterestCategory? = nil, radius: CLLocationDistance = 15_000) async -> [MKMapItem] {
        guard let location else { return [] }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.region = MKCoordinateRegion(center: location.coordinate, latitudinalMeters: radius, longitudinalMeters: radius)
        if let category { request.pointOfInterestFilter = MKPointOfInterestFilter(including: [category]) }
        let items = (try? await MKLocalSearch(request: request).start())?.mapItems ?? []
        return items.sorted {
            CLLocation(latitude: $0.placemark.coordinate.latitude, longitude: $0.placemark.coordinate.longitude).distance(from: location)
                < CLLocation(latitude: $1.placemark.coordinate.latitude, longitude: $1.placemark.coordinate.longitude).distance(from: location)
        }
    }

    func distance(to coordinate: CLLocationCoordinate2D) -> CLLocationDistance? {
        location.map { CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude).distance(from: $0) }
    }
}

extension NavigationEngine: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        Task { @MainActor in self.handle(last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let value = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        Task { @MainActor in
            if self.speed < 2 { self.heading = value }
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationDenied = status == .denied || status == .restricted
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.manager.startUpdatingLocation()
                self.manager.startUpdatingHeading()
            }
        }
    }
}
