import CarPlay
import Combine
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
        let grid = CPGridTemplate(title: "Lets Go MyCar", gridButtons: homeButtons())
        grid.trailingNavigationBarButtons = [CPBarButton(title: String(localized: "Lets Go")) { [weak self] _ in
            self?.startGame(.assistant)
        }]
        gridTemplate = grid
        return grid
    }

    private func homeButtons() -> [CPGridButton] {
        let scale = interfaceController?.carTraitCollection.displayScale ?? 2
        var buttons: [CPGridButton] = []
        if window != nil {
            for app in catalog.enabledApps.prefix(5) { // máx. 8 botones: 5 apps + Radio + Karaoke + Juegos
                let image = CarIconRenderer.icon(for: app, scale: scale)
                buttons.append(CPGridButton(titleVariants: [app.displayName], image: image) { [weak self] _ in
                    self?.open(app)
                })
                loadSiteIcon(for: app)
            }
        }
        let radioImage = CarIconRenderer.symbolIcon("dot.radiowaves.left.and.right",
                                                    colors: [UIColor(hexString: "#FF7A45"), UIColor(hexString: "#C2187A")],
                                                    scale: scale)
        buttons.append(CPGridButton(titleVariants: [String(localized: "Radio")], image: radioImage) { [weak self] _ in
            self?.showRadio()
        })
        if window != nil {
            let karaokeImage = GameIconView.image(for: .karaoke, size: 60, scale: scale)
            buttons.append(CPGridButton(titleVariants: [String(localized: "Karaoke")], image: karaokeImage) { [weak self] _ in
                self?.startGame(.karaoke)
            })
            let gamesImage = CarIconRenderer.symbolIcon("gamecontroller.fill",
                                                        colors: [UIColor(hexString: "#34C759"), UIColor(hexString: "#0F8A6B")],
                                                        scale: scale)
            buttons.append(CPGridButton(titleVariants: [String(localized: "Juegos")], image: gamesImage) { [weak self] _ in
                self?.showGames()
            })
        }
        return buttons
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
        let letsGo = CPBarButton(title: String(localized: "Lets Go")) { [weak self] _ in self?.startGame(.assistant) }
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
        }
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
            self.rootViewController.session?.scroll(by: delta)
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
            self.rootViewController.session?.scroll(by: delta)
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
        let alert = CPAlertTemplate(titleVariants: [String(localized: "Función Premium. Desbloquéala en Lets Go MyCar en tu iPhone.")],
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
