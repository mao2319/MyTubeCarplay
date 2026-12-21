import CarPlay
import Combine
import CoreLocation
import UIKit

/// Orquesta la experiencia CarPlay:
/// - Home: CPGridTemplate con las apps activas + Radio.
/// - Al elegir una app: se vuelve a la plantilla raíz (CPMapTemplate) y la CPWindow muestra el WebView
///   a pantalla completa en horizontal, con el botón "Salir" para volver al Home.
@MainActor
final class CarPlayCoordinator: NSObject, ObservableObject, CPMapTemplateDelegate {
    static let shared = CarPlayCoordinator()

    @Published private(set) var isConnected = false

    private var interfaceController: CPInterfaceController?
    private var window: CPWindow?
    private let mapTemplate = CPMapTemplate()
    private var gridTemplate: CPGridTemplate?
    private var radioTemplate: CPListTemplate?
    private let rootViewController = CarRootViewController()
    private var cancellables = Set<AnyCancellable>()
    private var lastPanTranslation: CGPoint = .zero

    private var catalog: AppCatalogStore { .shared }

    // MARK: - Conexión

    func connect(_ interfaceController: CPInterfaceController, window: CPWindow?) {
        self.interfaceController = interfaceController
        self.window = window
        isConnected = true
        // Asistente con efecto Siri en el iPhone apenas se conecta al carro.
        HomeAssistant.shared.carConnected()

        if let window {
            window.rootViewController = rootViewController
            mapTemplate.mapDelegate = self
            mapTemplate.automaticallyHidesNavigationBar = true
            mapTemplate.hidesButtonsWithNavigationBar = true
            configureIdleButtons()
            interfaceController.setRootTemplate(mapTemplate, animated: false) { [weak self] _, _ in
                Task { @MainActor in self?.showHome(animated: false) }
            }
        } else {
            let grid = makeHomeTemplate()
            interfaceController.setRootTemplate(grid, animated: false, completion: nil)
        }

        catalog.$apps
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshHome() }
            .store(in: &cancellables)

        RemoteConfigStore.shared.$config
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshHome() }
            .store(in: &cancellables)

        RadioPlayer.shared.$current
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshRadioList() }
            .store(in: &cancellables)

        // Karaoke elegido en el auto: la versión karaoke se abre en la pantalla del auto.
        GameCenter.shared.$karaokeToPlay
            .compactMap { $0 }
            .filter { $0.origin == .car }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] pick in
                GameCenter.shared.karaokeToPlay = nil
                self?.open(pick.app, url: pick.videoURL, karaoke: true)
            }
            .store(in: &cancellables)

        DrivingMonitor.shared.$isDriving
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] driving in
                self?.rootViewController.setDrivingLock(driving && AppSettings.shared.pauseWhileDriving)
            }
            .store(in: &cancellables)
        DrivingMonitor.shared.start()
    }

    func disconnect() {
        GameCenter.shared.stop()
        rootViewController.stopGame()
        rootViewController.stopWeb()
        DrivingMonitor.shared.stop()
        cancellables.removeAll()
        interfaceController = nil
        window = nil
        gridTemplate = nil
        radioTemplate = nil
        isConnected = false
        HomeAssistant.shared.carDisconnected()
    }

    // MARK: - Home

    func showHome(animated: Bool) {
        guard let interfaceController else { return }
        let grid = makeHomeTemplate()
        if window != nil {
            interfaceController.pushTemplate(grid, animated: animated, completion: nil)
        } else {
            interfaceController.setRootTemplate(grid, animated: animated, completion: nil)
        }
    }

    private func makeHomeTemplate() -> CPGridTemplate {
        let grid = CPGridTemplate(title: "Let's Go MyCar", gridButtons: homeButtons())
        grid.trailingNavigationBarButtons = [CPBarButton(title: String(localized: "Let's Go")) { [weak self] _ in
            self?.startGame(.assistant)
        }]
        gridTemplate = grid
        return grid
    }

    private func homeButtons() -> [CPGridButton] {
        let scale = interfaceController?.carTraitCollection.displayScale ?? 2
        let sections = RemoteConfigStore.shared.config.sections
        let remote = RemoteConfigStore.shared
        var buttons: [CPGridButton] = []
        // Máx. 8 botones: apps (hasta 4) + Mapa + Radio + Karaoke + Juegos; si el portal apaga secciones, caben más apps.
        if window != nil, sections.apps {
            let extraSlots = [sections.map, sections.radio, sections.karaoke, sections.games].filter { !$0 }.count
            for app in catalog.visibleApps.prefix(4 + extraSlots) {
                let image = CarIconRenderer.icon(for: app, scale: scale)
                buttons.append(CPGridButton(titleVariants: [app.displayName], image: image) { [weak self] _ in
                    self?.open(app)
                })
                loadSiteIcon(for: app)
            }
        }
        if window != nil, sections.map {
            let mapImage = remote.sectionIconURL(.map).flatMap { IconProvider.shared.cachedImage(for: $0) }
                ?? MapAppIcon.image(size: 60, scale: scale)
            buttons.append(CPGridButton(titleVariants: [String(localized: "Mapa")], image: mapImage) { [weak self] _ in
                self?.openMap()
            })
        }
        if sections.radio {
            let radioImage = remote.sectionIconURL(.radio).flatMap { IconProvider.shared.cachedImage(for: $0) }
                ?? CarIconRenderer.symbolIcon("dot.radiowaves.left.and.right",
                                              colors: [UIColor(hexString: "#FF7A45"), UIColor(hexString: "#C2187A")], scale: scale)
            buttons.append(CPGridButton(titleVariants: [String(localized: "Radio")], image: radioImage) { [weak self] _ in
                self?.showRadio()
            })
        }
        if window != nil, sections.karaoke {
            let karaokeImage = remote.sectionIconURL(.karaoke).flatMap { IconProvider.shared.cachedImage(for: $0) }
                ?? GameIconView.image(for: .karaoke, size: 60, scale: scale)
            buttons.append(CPGridButton(titleVariants: [String(localized: "Karaoke")], image: karaokeImage) { [weak self] _ in
                self?.startGame(.karaoke)
            })
        }
        if window != nil, sections.games {
            let gamesImage = CarIconRenderer.symbolIcon("gamecontroller.fill",
                                                        colors: [UIColor(hexString: "#34C759"), UIColor(hexString: "#0F8A6B")],
                                                        scale: scale)
            buttons.append(CPGridButton(titleVariants: [String(localized: "Juegos")], image: gamesImage) { [weak self] _ in
                self?.showGames()
            })
        }
        return Array(buttons.prefix(8))
    }


    private func refreshHome() {
        gridTemplate?.updateGridButtons(homeButtons())
    }

    private func loadSiteIcon(for app: LinkedApp) {
        guard IconProvider.shared.cachedSiteIcon(for: app) == nil else { return }
        Task {
            if await IconProvider.shared.siteIcon(for: app) != nil { refreshHome() }
        }
    }

    // MARK: - Web a pantalla completa

    func open(_ app: LinkedApp, url: URL? = nil, karaoke: Bool = false) {
        guard let interfaceController, window != nil else { return }
        guard karaoke || PurchaseStore.shared.canUse(app: app) else {
            showPremiumAlert()
            return
        }
        RadioPlayer.shared.pause()
        GameCenter.shared.stop()
        rootViewController.stopGame()
        rootViewController.showWeb(app: app, url: url, audioOnlyWhileDriving: karaoke)
        configureWebButtons()
        interfaceController.popToRootTemplate(animated: true, completion: nil)
    }

    func exitFullScreen() {
        rootViewController.stopWeb()
        configureIdleButtons()
        showHome(animated: true)
    }

    private func configureWebButtons() {
        let exit = CPBarButton(title: String(localized: "Salir")) { [weak self] _ in self?.exitFullScreen() }
        let back = CPBarButton(image: UIImage(systemName: "chevron.backward")!) { [weak self] _ in
            self?.rootViewController.session?.goBack()
        }
        let reload = CPBarButton(image: UIImage(systemName: "arrow.clockwise")!) { [weak self] _ in
            self?.rootViewController.session?.reload()
        }
        mapTemplate.leadingNavigationBarButtons = [exit]
        mapTemplate.trailingNavigationBarButtons = [back, reload]

        let select = CPMapButton { [weak self] _ in self?.rootViewController.clickCenter() }
        select.image = UIImage(systemName: "hand.tap.fill")
        let playPause = CPMapButton { [weak self] _ in self?.rootViewController.session?.togglePlayback() }
        playPause.image = UIImage(systemName: "playpause.fill")
        let pan = CPMapButton { [weak self] _ in self?.mapTemplate.showPanningInterface(animated: true) }
        pan.image = UIImage(systemName: "arrow.up.and.down.and.arrow.left.and.right")
        mapTemplate.mapButtons = [select, playPause, pan]
    }

    private func configureIdleButtons() {
        let apps = CPBarButton(title: String(localized: "Apps")) { [weak self] _ in self?.showHome(animated: true) }
        let letsGo = CPBarButton(title: String(localized: "Let's Go")) { [weak self] _ in self?.startGame(.assistant) }
        mapTemplate.leadingNavigationBarButtons = [apps]
        mapTemplate.trailingNavigationBarButtons = [letsGo]
        let mic = CPMapButton { [weak self] _ in self?.startGame(.assistant) }
        mic.image = UIImage(systemName: "waveform")
        mapTemplate.mapButtons = [mic]
    }

    /// Abre un destino pedido por voz, Siri o Atajos en la pantalla del auto.
    func launch(_ target: LaunchTarget) {
        switch target {
        case .app(let id):
            guard let app = catalog.apps.first(where: { $0.id == id }) else { return }
            open(app)
        case .radio:
            GameCenter.shared.stop()
            rootViewController.stopGame()
            configureIdleButtons()
            showHome(animated: false)
            showRadio()
        case .karaoke:
            startGame(.karaoke)
        case .game(let kind):
            startGame(kind)
        case .map:
            openMap()
        case .radioPhone:
            LaunchRouter.shared.pendingPhone = target
        case .prayers(let id):
            if let id, let prayer = PrayerLibrary.prayer(key: id) {
                PrayerSpeaker.shared.play(prayer)
            } else {
                showPrayers()
            }
        case .celebrations(let id):
            let items = CelebrationLibrary.items(from: RemoteConfigStore.shared.config)
            if let id, let item = items.first(where: { $0.id == id }) {
                playCelebration(item)
            } else {
                showCelebrations(tab: id)
            }
        case .onThisDay:
            showOnThisDay()
        case .race:
            // Las carreras se corren en el iPhone (no en la pantalla del auto).
            LaunchRouter.shared.pendingPhone = .race
        case .service(let service):
            openMap()
            Task { await self.goToNearest(service) }
        case .sos:
            // El SOS se confirma en el iPhone (evita activarlo por error desde la pantalla del auto).
            LaunchRouter.shared.pendingPhone = target
        case .utility(let kind):
            // En el auto el tiempo se responde con la voz; las demás se abren en el iPhone.
            if kind == .weather {
                HomeAssistant.shared.tellWeather()
            } else {
                LaunchRouter.shared.pendingPhone = target
            }
        }
    }

    // MARK: - Let's Go Maps en el auto

    /// Muestra el mapa en la pantalla del auto con botones para reportar, destinos y terminar el viaje.
    func openMap() {
        guard let interfaceController, window != nil else {
            LaunchRouter.shared.pendingPhone = .map
            return
        }
        GameCenter.shared.stop()
        rootViewController.stopGame()
        rootViewController.stopWeb()
        rootViewController.showMap()
        configureMapButtons()
        interfaceController.popToRootTemplate(animated: true, completion: nil)
    }

    func closeMap() {
        rootViewController.stopMap()
        configureIdleButtons()
        showHome(animated: true)
    }

    /// Botones nativos del mapa: todos se alcanzan con la perilla, el touchpad o los botones del volante
    /// (autos sin pantalla táctil). Mover y zoom son obligatorios para manejar el mapa sin tocarlo.
    private func configureMapButtons() {
        let exit = CPBarButton(title: String(localized: "Salir")) { [weak self] _ in self?.closeMap() }
        let voice = CPBarButton(title: String(localized: "Asistente")) { [weak self] _ in self?.startGame(.assistant) }
        let destinations = CPBarButton(title: String(localized: "Destinos")) { [weak self] _ in self?.showDestinations() }
        let end = CPBarButton(title: String(localized: "Terminar")) { _ in Task { await NavigationEngine.shared.endTrip() } }
        mapTemplate.leadingNavigationBarButtons = [exit, voice]
        mapTemplate.trailingNavigationBarButtons = [destinations, end]

        // Mover: el modo de desplazamiento de CarPlay (flechas con la perilla); al salir vuelve a seguir el carro.
        let pan = CPMapButton { [weak self] _ in self?.mapTemplate.showPanningInterface(animated: true) }
        pan.image = UIImage(systemName: "arrow.up.and.down.and.arrow.left.and.right")
        let zoomIn = CPMapButton { _ in CarMapControl.shared.send(.zoomIn) }
        zoomIn.image = UIImage(systemName: "plus.magnifyingglass")
        let zoomOut = CPMapButton { _ in CarMapControl.shared.send(.zoomOut) }
        zoomOut.image = UIImage(systemName: "minus.magnifyingglass")
        // Reportar: una lista que se recorre con la perilla (en vez de tres botones fijos).
        let report = CPMapButton { [weak self] _ in self?.showQuickReports() }
        report.image = UIImage(systemName: "exclamationmark.bubble.fill")
        mapTemplate.mapButtons = [pan, zoomIn, zoomOut, report]
    }

    /// Reportes rápidos desde el auto: lista con foco (perilla/touchpad) y un toque para enviar.
    private func showQuickReports() {
        guard let interfaceController else { return }
        let options: [(IncidentKind, String, String, String)] = [
            (.police, "visible", String(localized: "Policía"), "shield.lefthalf.filled"),
            (.hazard, "pothole", String(localized: "Peligro en la vía"), "exclamationmark.triangle.fill"),
            (.traffic, "heavy", String(localized: "Tráfico pesado"), "car.2.fill"),
            (.accident, "minor", String(localized: "Accidente"), "car.side.rear.and.collision.and.car.side.front"),
            (.closure, "works", String(localized: "Vía cerrada"), "xmark.octagon.fill"),
        ]
        let items: [CPListItem] = options.map { kind, subtype, title, symbol in
            let item = CPListItem(text: title, detailText: nil, image: UIImage(systemName: symbol))
            item.handler = { [weak self] _, completion in
                Task { await Self.quickReport(kind, subtype) }
                self?.interfaceController?.popTemplate(animated: true, completion: nil)
                completion()
            }
            return item
        }
        let list = CPListTemplate(title: String(localized: "Reportar"), sections: [CPListSection(items: items)])
        interfaceController.pushTemplate(list, animated: true, completion: nil)
    }

    /// Reporte rápido desde el auto (un toque, sin escribir).
    static func quickReport(_ kind: IncidentKind, _ subtype: String) async {
        guard let location = NavigationEngine.shared.location else { return }
        let lang = GameLanguage.current
        do {
            try await LetsGoCloud.shared.publishIncident(kind, subtype: subtype, at: location.coordinate)
            NavigationEngine.shared.say(lang.t("Gracias, reportaste \(kind.title.lowercased()).", "Thanks, you reported \(kind.title.lowercased())."))
        } catch {
            NavigationEngine.shared.say(lang.t("No se pudo enviar el reporte.", "The report couldn't be sent."))
        }
    }

    /// Hogar, favoritos, viajes recientes y servicios cercanos.
    private func showDestinations() {
        guard let interfaceController else { return }
        let store = MapStore.shared
        var places: [CPListItem] = []
        if let home = store.home {
            places.append(destinationItem(title: String(localized: "Hogar"), detail: home.address, symbol: "house.fill", place: home))
        }
        for place in store.favorites.prefix(8) {
            places.append(destinationItem(title: place.name, detail: place.address, symbol: "star.fill", place: place))
        }
        for trip in store.trips.prefix(5) {
            guard let lat = trip.endLatitude, let lng = trip.endLongitude, let name = trip.endName else { continue }
            let place = SavedPlace(name: name, address: name, coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng))
            places.append(destinationItem(title: name, detail: String(localized: "Viaje reciente"), symbol: "clock.arrow.circlepath", place: place))
        }
        let services: [CPListItem] = [ServiceKind.gasStation, .evCharger, .restroom, .tireRepair, .mechanic, .pharmacy, .hotel, .motel, .restaurant, .parking].map { service in
            let item = CPListItem(text: service.title, detailText: nil, image: UIImage(systemName: service.symbol))
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    await self?.goToNearest(service)
                    self?.interfaceController?.popToRootTemplate(animated: true, completion: nil)
                    completion()
                }
            }
            return item
        }
        // Primero, buscar por voz (como Waze o Apple Maps): pregunta «¿A dónde vamos?» y navega a lo elegido.
        let voiceSearch = CPListItem(text: String(localized: "Buscar por voz"), detailText: String(localized: "Di el destino"),
                                     image: UIImage(systemName: "mic.fill"))
        voiceSearch.handler = { [weak self] _, completion in
            Task { @MainActor in
                self?.interfaceController?.popToRootTemplate(animated: true, completion: nil)
                MapAssistant.shared.listen()
                completion()
            }
        }
        let list = CPListTemplate(title: String(localized: "Destinos"), sections: [
            CPListSection(items: [voiceSearch]),
            CPListSection(items: places, header: String(localized: "Lugares"), sectionIndexTitle: nil),
            CPListSection(items: services, header: String(localized: "Servicios cerca"), sectionIndexTitle: nil),
        ])
        interfaceController.pushTemplate(list, animated: true, completion: nil)
    }

    private func destinationItem(title: String, detail: String, symbol: String, place: SavedPlace) -> CPListItem {
        let item = CPListItem(text: title, detailText: detail, image: UIImage(systemName: symbol))
        item.handler = { [weak self] _, completion in
            Task { @MainActor in
                await NavigationEngine.shared.navigate(to: place)
                self?.interfaceController?.popToRootTemplate(animated: true, completion: nil)
                completion()
            }
        }
        return item
    }

    func goToNearest(_ service: ServiceKind) async {
        let engine = NavigationEngine.shared
        let lang = GameLanguage.current
        let results = await engine.search(service)
        guard let first = results.first, let distance = engine.distance(to: first.placemark.coordinate) else {
            engine.say(lang.t("No encontré \(service.title.lowercased()) cerca.", "I couldn't find a \(service.title.lowercased()) nearby."))
            return
        }
        engine.say(lang.t("\(service.title) más cercano: \(first.name ?? ""), a \(MapStore.shared.unit.spoken(distance, language: lang)).",
                          "Nearest \(service.title): \(first.name ?? ""), \(MapStore.shared.unit.spoken(distance, language: lang)) away."))
        await engine.navigate(to: SavedPlace(item: first))
    }

    // MARK: - CPMapTemplateDelegate (desplazar la página con gestos/perilla)

    nonisolated func mapTemplateDidBeginPanGesture(_ mapTemplate: CPMapTemplate) {
        Task { @MainActor in self.lastPanTranslation = .zero }
    }

    nonisolated func mapTemplate(_ mapTemplate: CPMapTemplate,
                                 didUpdatePanGestureWithTranslation translation: CGPoint,
                                 velocity: CGPoint) {
        Task { @MainActor in
            let delta = CGPoint(x: self.lastPanTranslation.x - translation.x,
                                y: self.lastPanTranslation.y - translation.y)
            self.lastPanTranslation = translation
            if self.rootViewController.isShowingMap {
                CarMapControl.shared.send(.pan(dx: delta.x / 600, dy: delta.y / 600))
            } else {
                self.rootViewController.session?.scroll(by: delta)
            }
        }
    }

    nonisolated func mapTemplate(_ mapTemplate: CPMapTemplate, panWith direction: CPMapTemplate.PanDirection) {
        Task { @MainActor in
            let step: CGFloat = 160
            var delta = CGPoint.zero
            if direction.contains(.up) { delta.y -= step }
            if direction.contains(.down) { delta.y += step }
            if direction.contains(.left) { delta.x -= step }
            if direction.contains(.right) { delta.x += step }
            // Con el mapa en pantalla la perilla mueve el mapa; si no, la página web.
            if self.rootViewController.isShowingMap {
                CarMapControl.shared.send(.pan(dx: delta.x / step, dy: delta.y / step))
            } else {
                self.rootViewController.session?.scroll(by: delta)
            }
        }
    }

    /// Al salir del modo de desplazamiento, el mapa vuelve a seguir el vehículo.
    nonisolated func mapTemplateDidDismissPanningInterface(_ mapTemplate: CPMapTemplate) {
        Task { @MainActor in
            if self.rootViewController.isShowingMap { CarMapControl.shared.send(.recenter) }
        }
    }

    // MARK: - Juegos de voz

    private func showGames() {
        guard let interfaceController else { return }
        let scale = interfaceController.carTraitCollection.displayScale
        let store = PurchaseStore.shared
        let items: [CPListItem] = GameKind.games.map { kind in
            let image = GameIconView.image(for: kind, size: 60, scale: scale)
            let locked = !store.canPlay(kind)
            let item = CPListItem(text: kind.title, detailText: locked ? String(localized: "Premium · Desbloquéalo en el iPhone") : kind.subtitle,
                                  image: image, accessoryImage: locked ? UIImage(systemName: "lock.fill") : nil, accessoryType: .none)
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    self?.startGame(kind)
                    completion()
                }
            }
            return item
        }
        let list = CPListTemplate(title: String(localized: "Juegos"),
                                  sections: [CPListSection(items: items, header: String(localized: "Se juegan con la voz"),
                                                           sectionIndexTitle: nil)])
        interfaceController.pushTemplate(list, animated: true, completion: nil)
    }

    /// Lista de oraciones en el auto: al tocar una, se reza por los parlantes (solo audio, sin mirar).
    private func showPrayers() {
        guard let interfaceController else {
            LaunchRouter.shared.pendingPhone = .prayers(id: nil)
            return
        }
        let items: [CPListItem] = PrayerLibrary.all.map { prayer in
            let item = CPListItem(text: "\(prayer.letter).  \(prayer.title)", detailText: prayer.subtitle,
                                  image: UIImage(systemName: prayer.symbol))
            item.handler = { _, completion in
                Task { @MainActor in
                    PrayerSpeaker.shared.play(prayer)
                    completion()
                }
            }
            return item
        }
        let list = CPListTemplate(title: String(localized: "Oraciones"),
                                  sections: [CPListSection(items: items,
                                                           header: String(localized: "Toca una para rezar en voz alta"),
                                                           sectionIndexTitle: nil)])
        interfaceController.pushTemplate(list, animated: true, completion: nil)
    }

    /// Lista de celebraciones en el auto (villancicos y cumpleaños). Al tocar una, suena por los parlantes.
    private func showCelebrations(tab: String?) {
        guard let interfaceController else {
            LaunchRouter.shared.pendingPhone = .celebrations(id: tab)
            return
        }
        let config = RemoteConfigStore.shared.config
        let villancicos = CelebrationLibrary.villancicos(from: config)
        let birthdays = CelebrationLibrary.birthdays(from: config)
        func item(_ c: Celebration) -> CPListItem {
            let detail = c.kind == .villancico ? String(localized: "Villancico") : [c.flag, c.country].compactMap { $0 }.joined(separator: " ")
            let listItem = CPListItem(text: c.title, detailText: detail, image: UIImage(systemName: c.kind == .villancico ? "music.note" : "birthday.cake.fill"))
            listItem.handler = { [weak self] _, completion in
                Task { @MainActor in self?.playCelebration(c); completion() }
            }
            return listItem
        }
        let list = CPListTemplate(title: String(localized: "Celebraciones"), sections: [
            CPListSection(items: villancicos.map(item), header: String(localized: "Villancicos"), sectionIndexTitle: nil),
            CPListSection(items: birthdays.map(item), header: String(localized: "Cumpleaños del mundo"), sectionIndexTitle: nil),
        ])
        interfaceController.pushTemplate(list, animated: true, completion: nil)
    }

    private func playCelebration(_ celebration: Celebration) {
        let app = catalog.visibleApps.first(where: { $0.host.contains("youtube") })
            ?? LinkedApp(url: URL(string: "https://m.youtube.com")!, names: ["es": "YouTube", "en": "YouTube"],
                         symbolName: "play.rectangle.fill", tintHex: "#F23D5C")
        Task { @MainActor in
            let url: URL
            if let direct = celebration.url {
                url = direct
            } else if let id = await KaraokeVideoFinder.firstVideoID(query: celebration.searchQuery) {
                url = URL(string: "https://m.youtube.com/watch?v=\(id)")!
            } else {
                url = KaraokeVideoFinder.resultsURL(query: celebration.searchQuery)
            }
            self.open(app, url: url, karaoke: true)
        }
    }

    /// "Un día como hoy" en el auto: lista de efemérides del día.
    private func showOnThisDay() {
        guard let interfaceController else {
            LaunchRouter.shared.pendingPhone = .onThisDay
            return
        }
        let items = EphemeridesLibrary.items(config: RemoteConfigStore.shared.config)
        let listItems: [CPListItem] = items.map { item in
            CPListItem(text: item.title, detailText: [item.year.map(String.init), item.country].compactMap { $0 }.joined(separator: " · "))
        }
        let section = CPListSection(items: listItems.isEmpty
                                    ? [CPListItem(text: String(localized: "Sin efemérides para hoy"), detailText: nil)]
                                    : listItems)
        let list = CPListTemplate(title: String(localized: "Un día como hoy"), sections: [section])
        interfaceController.pushTemplate(list, animated: true, completion: nil)
    }

    /// Abre un juego en la pantalla del auto (también lo usa Siri).
    func startGame(_ kind: GameKind) {
        guard let interfaceController, window != nil else {
            LaunchRouter.shared.pendingPhone = kind == .karaoke ? .karaoke : .game(kind)
            return
        }
        guard PurchaseStore.shared.canPlay(kind) else {
            showPremiumAlert()
            return
        }
        rootViewController.stopWeb()
        let session = GameCenter.shared.start(kind, origin: .car)
        rootViewController.showGame(session)
        configureGameButtons()
        interfaceController.popToRootTemplate(animated: true, completion: nil)
    }

    func exitGame() {
        GameCenter.shared.stop()
        rootViewController.stopGame()
        configureIdleButtons()
        showHome(animated: true)
    }

    private func configureGameButtons() {
        let exit = CPBarButton(title: String(localized: "Salir")) { [weak self] _ in self?.exitGame() }
        let again = CPBarButton(title: String(localized: "Repetir")) { _ in GameCenter.shared.active?.repeatPrompt() }
        mapTemplate.leadingNavigationBarButtons = [exit]
        mapTemplate.trailingNavigationBarButtons = [again]
        mapTemplate.mapButtons = []
    }

    /// Aviso de función Premium (las compras se hacen en el iPhone, no en el auto).
    private func showPremiumAlert() {
        let ok = CPAlertAction(title: String(localized: "Entendido"), style: .default) { [weak self] _ in
            self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
        }
        let alert = CPAlertTemplate(titleVariants: [String(localized: "Función Premium. Desbloquéala en Let's Go MyCar en tu iPhone.")],
                                    actions: [ok])
        interfaceController?.presentTemplate(alert, animated: true, completion: nil)
    }

    // MARK: - Radio

    private func showRadio() {
        guard let interfaceController else { return }
        let list = CPListTemplate(title: String(localized: "Radio"), sections: [])
        list.emptyViewTitleVariants = [String(localized: "Buscando estaciones cerca de ti…")]
        radioTemplate = list
        interfaceController.pushTemplate(list, animated: true, completion: nil)
        Task {
            await RadioDirectory.shared.loadIfNeeded()
            refreshRadioList()
        }
    }

    private func refreshRadioList() {
        guard let list = radioTemplate else { return }
        let directory = RadioDirectory.shared
        let player = RadioPlayer.shared
        let max = min(CPListTemplate.maximumItemCount, 80)
        let items: [CPListItem] = directory.stations.prefix(max).map { ranked in
            let station = ranked.station
            let item = CPListItem(text: station.name, detailText: station.subtitle,
                                  image: UIImage(systemName: "radio.fill"))
            item.isPlaying = player.current?.id == station.id
            item.handler = { [weak self] _, completion in
                Task { @MainActor in
                    RadioPlayer.shared.play(station)
                    self?.interfaceController?.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
                    completion()
                }
            }
            Task {
                if let image = await IconProvider.shared.image(from: station.faviconURL) { item.setImage(image) }
            }
            return item
        }
        let header = directory.place?.title
        list.updateSections([CPListSection(items: items, header: header, sectionIndexTitle: nil)])
    }
}
