import AVFoundation
import CoreLocation
import MapKit

/// Motor de Lets Go Map: GPS (velocidad y rumbo), ruta con instrucciones por voz, recálculo,
/// monedas y diamantes en el camino, avisos de lugares cercanos y registro de cada viaje.
@MainActor
final class NavigationEngine: NSObject, ObservableObject {
    static let shared = NavigationEngine()

    @Published private(set) var location: CLLocation?
    @Published private(set) var heading: CLLocationDirection = 0
    @Published private(set) var speed: CLLocationSpeed = 0
    @Published private(set) var route: MKRoute?
    @Published private(set) var destination: SavedPlace? { didSet { persist() } }
    /// Parada intermedia (restaurante, baño…) antes del destino.
    @Published private(set) var stop: SavedPlace? { didSet { persist() } }
    /// Se activa cuando el conductor lleva más de 2 horas manejando (el asistente ofrece un descanso).
    @Published private(set) var restSuggestion: Date?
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
    @Published var authorizationDenied = false

    private let manager = CLLocationManager()
    private let store = MapStore.shared
    private let speech = AVSpeechSynthesizer()
    private var stepIndex = 0
    private var announcedStep: (index: Int, stage: Int) = (-1, -1)
    private var offRouteCount = 0
    private var distanceSinceReward: CLLocationDistance = 0
    private var rewardCount = 0
    private var lastAlertCheck: (Date, CLLocation)?
    private var announcedPlaces: [String: Date] = [:]
    private var bannerTask: Task<Void, Never>?
    private var restored = false
    private var lastPersist = Date.distantPast
    private var stoppedSince: Date?
    private var drivingSince: Date?
    private var lastRestOffer: Date?
    static let restAfter: TimeInterval = 2 * 3600

    var language: GameLanguage { GameLanguage.current }
    var isNavigating: Bool { route != nil }
    /// El asistente está hablando (el modo manos libres no escucha mientras tanto).
    var isSpeaking: Bool { speech.isSpeaking }
    /// A dónde lleva la ruta ahora: la parada si hay una, si no el destino.
    var routeTarget: SavedPlace? { stop ?? destination }
    var isTripActive: Bool { trip != nil }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.distanceFilter = 5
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
        guard !isTripActive else { return }
        manager.stopUpdatingLocation()
        manager.stopUpdatingHeading()
    }

    // MARK: - Viajes

    /// Empieza un viaje libre (sin destino) o con destino.
    func startTrip(to place: SavedPlace? = nil) async {
        start()
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        let origin = location
        trip = TripRecord(startedAt: Date(), startName: await placeName(origin) ?? String(localized: "Mi ubicación"),
                          startLatitude: origin?.coordinate.latitude ?? 0, startLongitude: origin?.coordinate.longitude ?? 0,
                          vehicle: store.profile.vehicle)
        distanceSinceReward = 0
        rewardCount = 0
        drivingSince = Date()
        lastRestOffer = nil
        if let place {
            await navigate(to: place)
        } else {
            say(language.t("Viaje iniciado. ¡Buen camino!", "Trip started. Have a good drive!"))
        }
    }

    func endTrip() async {
        guard var current = trip else { return }
        current.endedAt = Date()
        if let last = location {
            current.endLatitude = last.coordinate.latitude
            current.endLongitude = last.coordinate.longitude
            let geocoded = await placeName(last)
            current.endName = destination?.name ?? geocoded
        }
        store.saveTrip(current)
        store.saveActive(nil)
        let minutes = Int(current.duration / 60)
        say(language.t("Viaje terminado: \(store.unit.spoken(current.distanceMeters, language: language)) en \(minutes) minutos. Ganaste \(current.coins) monedas y \(current.diamonds) diamantes.",
                       "Trip finished: \(store.unit.spoken(current.distanceMeters, language: language)) in \(minutes) minutes. You earned \(current.coins) coins and \(current.diamonds) diamonds."))
        trip = nil
        clearRoute()
        manager.allowsBackgroundLocationUpdates = false
    }

    // MARK: - Ruta

    func navigate(to place: SavedPlace) async {
        destination = place
        if trip == nil {
            await startTrip(to: nil)
        }
        await calculateRoute(announce: true)
    }

    func clearRoute() {
        route = nil
        destination = nil
        stop = nil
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
        stop = place
        if let estimate = await estimate(to: place) {
            say(language.t("Nueva parada: \(place.name), a \(store.unit.spoken(estimate.distance, language: language)), unos \(max(1, Int(estimate.time / 60))) minutos. Después seguimos hacia \(destination?.name ?? "")." ,
                           "New stop: \(place.name), \(store.unit.spoken(estimate.distance, language: language)) away, about \(max(1, Int(estimate.time / 60))) minutes. Then we continue to \(destination?.name ?? "")."))
        }
        await calculateRoute(announce: false)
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

    private func calculateRoute(announce: Bool) async {
        guard let destination = routeTarget, let origin = location else { return }
        isCalculating = true
        defer { isCalculating = false }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin.coordinate))
        request.destination = destination.mapItem
        request.transportType = .automobile
        guard let response = try? await MKDirections(request: request).calculate(), let best = response.routes.first else {
            say(language.t("No encontré una ruta hacia \(destination.name).", "I couldn't find a route to \(destination.name)."))
            return
        }
        route = best
        stepIndex = best.steps.firstIndex { !$0.instructions.isEmpty } ?? 0
        announcedStep = (-1, -1)
        offRouteCount = 0
        placeCollectibles(along: best)
        updateProgress()
        if announce {
            let minutes = Int(best.expectedTravelTime / 60)
            say(language.t("Vamos a \(destination.name): \(store.unit.spoken(best.distance, language: language)), unos \(minutes) minutos.",
                           "Heading to \(destination.name): \(store.unit.spoken(best.distance, language: language)), about \(minutes) minutes."))
        }
    }

    /// Monedas cada X metros sobre la ruta; cada quinta es un diamante.
    private func placeCollectibles(along route: MKRoute) {
        let spacing = max(100, store.rewardSpacing)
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
                items.append(Collectible(kind: count % 5 == 0 ? .diamond : .coin, coordinate: b.coordinate))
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
            if moved < 200 {
                current.distanceMeters += moved
                current.maxSpeed = max(current.maxSpeed, speed)
                trip = current
                rewardByDistance(moved)
            }
        }
        collectNearby(newLocation)
        trackDrivingTime()
        if isNavigating {
            updateProgress()
        } else if routeTarget != nil, !isCalculating, restored {
            // Ruta guardada: se recalcula al tener la primera posición.
            restored = false
            Task { await calculateRoute(announce: true) }
        }
        Task { await checkNearbyPlaces(newLocation) }
    }

    /// Sin ruta, las recompensas llegan por distancia recorrida.
    private func rewardByDistance(_ moved: CLLocationDistance) {
        guard !isNavigating else { return }
        distanceSinceReward += moved
        if distanceSinceReward >= max(100, store.rewardSpacing) {
            distanceSinceReward = 0
            rewardCount += 1
            award(rewardCount % 5 == 0 ? .diamond : .coin)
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
        remainingDistance = distance + rest
        let averageSpeed = route.distance / max(route.expectedTravelTime, 1)
        eta = Date().addingTimeInterval((distance + rest) / max(averageSpeed, 1))

        announceStep(index: stepIndex, instruction: step.instructions, distance: distance)

        // Llegada a la parada: se sigue hacia el destino.
        if let stop, CLLocation(latitude: stop.latitude, longitude: stop.longitude).distance(from: location) < 50 {
            let next = destination?.name ?? ""
            say(language.t("Llegaste a \(stop.name). Cuando sigas, te llevo a \(next).", "You've arrived at \(stop.name). When you continue, I'll take you to \(next)."))
            self.stop = nil
            self.route = nil
            Task {
                try? await Task.sleep(for: .seconds(4))
                await calculateRoute(announce: true)
            }
            return
        }
        // Llegada al destino
        if let destination,
           CLLocation(latitude: destination.latitude, longitude: destination.longitude).distance(from: location) < 40 {
            say(language.t("Llegaste a \(destination.name).", "You've arrived at \(destination.name)."))
            Task { await endTrip() }
            return
        }

        // Fuera de la ruta: recalcular tras 3 lecturas lejos de la línea.
        if distanceFromRoute(location, route) > 80 {
            offRouteCount += 1
            if offRouteCount >= 3 {
                offRouteCount = 0
                say(language.t("Recalculando la ruta.", "Recalculating."))
                Task { await calculateRoute(announce: false) }
            }
        } else {
            offRouteCount = 0
        }
    }

    /// Avisos a 500 m, 150 m y al llegar al giro.
    private func announceStep(index: Int, instruction: String, distance: CLLocationDistance) {
        guard !instruction.isEmpty else { return }
        let stage = distance < 40 ? 3 : (distance < 160 ? 2 : (distance < 520 ? 1 : 0))
        guard stage > 0, (index, stage) != announcedStep else { return }
        if announcedStep.index == index, announcedStep.stage >= stage { return }
        announcedStep = (index, stage)
        if stage == 3 {
            say(instruction)
        } else {
            say(language.t("En \(store.unit.spoken(distance, language: language)), ", "In \(store.unit.spoken(distance, language: language)), ") + instruction)
        }
    }

    /// Primer punto del tramo (donde está el giro).
    static func start(of step: MKRoute.Step) -> CLLocationCoordinate2D {
        step.polyline.pointCount > 0 ? step.polyline.points()[0].coordinate : step.polyline.coordinate
    }

    private func distanceFromRoute(_ location: CLLocation, _ route: MKRoute) -> CLLocationDistance {
        let point = MKMapPoint(location.coordinate)
        let points = route.polyline.points()
        var best = CLLocationDistance.greatestFiniteMagnitude
        for i in 1..<route.polyline.pointCount {
            best = min(best, Self.distance(from: point, toSegment: points[i - 1], points[i]))
        }
        return best
    }

    static func distance(from p: MKMapPoint, toSegment a: MKMapPoint, _ b: MKMapPoint) -> CLLocationDistance {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return p.distance(to: a) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return p.distance(to: MKMapPoint(x: a.x + t * dx, y: a.y + t * dy))
    }

    // MARK: - Descanso (más de 2 horas manejando)

    private func trackDrivingTime() {
        guard isTripActive else { return }
        if speed < 1 {
            if stoppedSince == nil { stoppedSince = Date() }
            // Una pausa de 15 minutos cuenta como descanso.
            if let stoppedSince, Date().timeIntervalSince(stoppedSince) > 15 * 60 { drivingSince = Date() }
            return
        }
        stoppedSince = nil
        if drivingSince == nil { drivingSince = trip?.startedAt ?? Date() }
        guard let drivingSince, Date().timeIntervalSince(drivingSince) > Self.restAfter else { return }
        if let lastRestOffer, Date().timeIntervalSince(lastRestOffer) < 45 * 60 { return }
        lastRestOffer = Date()
        restSuggestion = Date()
    }

    // MARK: - Viaje guardado

    private func persist() {
        guard let trip else { return }
        store.saveActive(.init(trip: trip, destination: destination, stop: stop))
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
        stop = active.stop
        drivingSince = active.trip.startedAt
        restored = true
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
    }

    // MARK: - Lugares cercanos (gasolinera, restaurante, hotel, policía)

    private func checkNearbyPlaces(_ location: CLLocation) async {
        guard store.nearbyAlerts else { return }
        if let check = lastAlertCheck, Date().timeIntervalSince(check.0) < 45, location.distance(from: check.1) < 400 { return }
        lastAlertCheck = (Date(), location)

        let request = MKLocalPointsOfInterestRequest(center: location.coordinate, radius: max(300, store.alertRadius))
        request.pointOfInterestFilter = MKPointOfInterestFilter(including: [.gasStation, .restaurant, .hotel, .police])
        guard let response = try? await MKLocalSearch(request: request).start() else { return }

        let now = Date()
        announcedPlaces = announcedPlaces.filter { now.timeIntervalSince($0.value) < 20 * 60 }
        for category in [MKPointOfInterestCategory.police, .gasStation, .hotel, .restaurant] {
            let candidates = response.mapItems
                .filter { $0.pointOfInterestCategory == category }
                .map { (item: $0, distance: CLLocation(latitude: $0.placemark.coordinate.latitude, longitude: $0.placemark.coordinate.longitude).distance(from: location)) }
                .filter { isAhead($0.item.placemark.coordinate, from: location) }
                .sorted { $0.distance < $1.distance }
            guard let nearest = candidates.first, nearest.distance <= store.alertRadius else { continue }
            let key = "\(nearest.item.name ?? "")-\(category.rawValue)"
            guard announcedPlaces[key] == nil else { continue }
            announcedPlaces[key] = now
            say(Self.placeAlert(category, name: nearest.item.name, distance: store.unit.spoken(nearest.distance, language: language), language: language))
            break // un aviso por vez
        }
    }

    /// Solo lugares delante (±70° del rumbo) cuando el auto se mueve.
    private func isAhead(_ coordinate: CLLocationCoordinate2D, from location: CLLocation) -> Bool {
        guard speed > 3 else { return true }
        let bearing = Self.bearing(from: location.coordinate, to: coordinate)
        let diff = abs(((bearing - heading) + 540).truncatingRemainder(dividingBy: 360) - 180)
        return diff < 70
    }

    static func bearing(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let dLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(dLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }

    static func placeAlert(_ category: MKPointOfInterestCategory, name: String?, distance: String, language: GameLanguage) -> String {
        let place: String
        switch category {
        case .gasStation: place = language.t("una gasolinera", "a gas station")
        case .restaurant: place = language.t("un restaurante", "a restaurant")
        case .hotel: place = language.t("un hotel", "a hotel")
        default: place = language.t("policía", "police")
        }
        let named = name.map { " (\($0))" } ?? ""
        return language.t("Hay \(place)\(named) a \(distance).", "There's \(place)\(named) \(distance) away.")
    }

    // MARK: - Voz y avisos

    func say(_ text: String) {
        showBanner(text)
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
        await search(text: service.query(language), category: service.poiCategory)
    }

    func search(text: String, category: MKPointOfInterestCategory? = nil) async -> [MKMapItem] {
        guard let location else { return [] }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.region = MKCoordinateRegion(center: location.coordinate, latitudinalMeters: 15_000, longitudinalMeters: 15_000)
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
