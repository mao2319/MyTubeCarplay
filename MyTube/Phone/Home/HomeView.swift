import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @EnvironmentObject private var catalog: AppCatalogStore
    @EnvironmentObject private var radio: RadioPlayer
    @EnvironmentObject private var directory: RadioDirectory
    @ObservedObject private var games = GameCenter.shared
    @ObservedObject private var router = LaunchRouter.shared
    @ObservedObject private var store = PurchaseStore.shared
    @ObservedObject private var remote = RemoteConfigStore.shared
    @ObservedObject private var assistant = HomeAssistant.shared
    @State private var showRadio = false
    @State private var showMap = false
    @State private var showRadioPhone = false
    @State private var showPrayers = false
    /// Oración pedida por voz para abrir de una vez ("reza el padre nuestro").
    @State private var pendingPrayerKey: String?
    @State private var showCelebrations = false
    /// Celebración pedida por voz ("pon villancicos", "las mañanitas").
    @State private var pendingCelebrationID: String?
    @State private var showOnThisDay = false
    @State private var showRace = false
    /// Hoja de SOS desde el Home (pedir ayuda sin abrir el mapa).
    @State private var showSOS = false
    /// Ventana flotante de Juegos (agrupa todos los juegos fuera del scroll principal).
    @State private var showGames = false
    /// Juego elegido en la ventana: se arranca al cerrarla.
    @State private var pendingGamePick: GameKind?
    @State private var passengerGame: GameKind?
    @State private var showOnboarding = false
    @State private var pendingService: ServiceKind?
    @State private var showPaywall = false
    @State private var playingGame: GameSession?
    @State private var karaoke: KaraokePick?
    @State private var utility: UtilityKind?
    @ObservedObject private var web = WebPlayback.shared
    /// App web que vuelve de la barra a pantalla completa.
    @State private var resumed: WebPlayback.Item?

    @State private var openedApp: LinkedApp?
    @State private var showSettings = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var editingApp: LinkedApp?
    @State private var creatingApp = false
    @State private var showAdmin = false
    @State private var confirmDelete: LinkedApp?
    /// Lista de apps ocultas: solo tras Face ID (los nombres no se ven sin desbloquear).
    @State private var showHiddenApps = false
    /// Orden temporal mientras el usuario arrastra un icono (nil = orden guardado).
    @State private var dragOrder: [LinkedApp]?
    @State private var draggingID: UUID?
    // Organizar el inicio (secciones, utilidades y navegación), como la pantalla de inicio del iPhone.
    @ObservedObject private var layout = HomeLayout.shared
    @State private var sectionOrder: [HomeSectionID]?
    @State private var draggingSection: HomeSectionID?
    @State private var utilityOrder: [UtilityKind]?
    @State private var draggingUtility: UtilityKind?
    @State private var navOrder: [NavItemID]?
    @State private var draggingNav: NavItemID?

    private let auth = AdminAuth.shared

    private let columns = [GridItem(.adaptive(minimum: 84, maximum: 110), spacing: 18, alignment: .top)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    if layout.editing { organizeBanner }
                    // Orden elegido por el conductor (por defecto: lo que se usa manejando primero; Fe y celebraciones
                    // al final). Los juegos van en el botón flotante.
                    ForEach(sectionOrder ?? layout.sections) { id in
                        if isVisible(id) { sectionContainer(id) }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            // Botón flotante de Juegos: abre la ventana dedicada por encima del contenido.
            .overlay(alignment: .bottomTrailing) {
                VStack(alignment: .trailing, spacing: 12) {
                    // Ayuda por WhatsApp (número administrable en el portal), encima de Juegos.
                    HelpFloatingButton(url: remote.config.support.chatURL)
                        .padding(.trailing, remote.config.sections.games ? 26 : 20)
                        .padding(.bottom, remote.config.sections.games ? 0 : 16)
                    if remote.config.sections.games {
                        GamesFloatingButton { showGames = true }
                    }
                }
            }
            // Soltar fuera de la cuadrícula también termina el arrastre.
            .onDrop(of: [.text], isTargeted: nil) { _ in
                commitDrag(); commitSections(); commitUtilities(); commitNavigation()
                return true
            }
            .navigationTitle("Let's Go MyCar")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { assistant.activate() } label: {
                        Label("Let's Go", systemImage: "waveform")
                            .labelStyle(.titleAndIcon)
                            .font(.subheadline.weight(.semibold))
                    }
                    .accessibilityLabel(Text("Asistente Let's Go"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if layout.editing {
                        Button("Listo") { finishOrganizing() }.bold()
                    } else {
                        manageMenu
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel(Text("Configuración"))
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    WebMiniBar { item in resumed = item }
                    if radio.current != nil {
                        MiniPlayerBar()
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
            }
            .animation(.spring(duration: 0.35), value: web.minimized)
            .animation(.spring(duration: 0.35), value: radio.current?.id)
            .navigationDestination(isPresented: $showAdmin) { AdminGate { AdminAppsView() } }
            .navigationDestination(isPresented: $showRadio) { RadioView() }
            .fullScreenCover(item: $playingGame, onDismiss: afterGame) { session in GamePlayView(session: session) }
            .fullScreenCover(item: $karaoke) { pick in
                WebPlayerView(app: pick.app, startURL: pick.videoURL, appleMusicURL: pick.appleMusicURL)
            }
            .onChange(of: games.karaokeToPlay) { _, pick in
                // Canción elegida en el iPhone: se cierra el asistente y se abre el reproductor.
                guard let pick, pick.origin == .phone else { return }
                if playingGame != nil { playingGame = nil } else { playPendingKaraoke() }
            }
            .onChange(of: router.pendingPhone) { _, target in
                // Pedido por el asistente o Siri: si hay un juego abierto, primero se cierra.
                guard target != nil else { return }
                // Si el mapa o el Radioteléfono están abiertos, se cierran primero (el destino se abre al cerrarse).
                if playingGame != nil { playingGame = nil } else if !showMap && !showRadioPhone && !showPrayers && !showCelebrations && !showOnThisDay && !showRace && !showGames { openPending() }
            }
            .onAppear {
                openPending()
                offerTrialOnce()
            }
            .overlay { HomeAssistantOverlay(assistant: assistant) }
            .sheet(item: $assistant.places) { places in NearbyPlacesSheet(places: places, assistant: assistant) }
            // El mapa, los juegos y las apps tienen su propio audio y asistente.
            .onChange(of: scenePhase, initial: true) { _, phase in
                assistant.setForeground(phase == .active)
            }
            .onChange(of: isCovered) { _, covered in
                if covered { assistant.suspend() } else { assistant.resume() }
            }
        }
        .fullScreenCover(item: $utility) { kind in UtilityScreen(kind: kind) }
        // Radio de conductores y SOS: también por voz, aunque la sección Navegación esté oculta.
        .fullScreenCover(isPresented: $showRadioPhone, onDismiss: openPendingSoon) { WalkieTalkieView() }
        .sheet(isPresented: $showSOS, onDismiss: openPendingSoon) {
            SOSSheet { _ in }
                .presentationDetents([.large, .medium])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showHiddenApps) { HiddenAppsSheet() }
        .sheet(item: $editingApp) { app in AppEditorView(app: app) }
        .sheet(isPresented: $creatingApp) { AppEditorView(app: nil) }
        .confirmationDialog("¿Eliminar app?", isPresented: Binding(
            get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }
        ), titleVisibility: .visible, presenting: confirmDelete) { app in
            Button("Eliminar \(app.displayName)", role: .destructive) {
                auth.perform { withAnimation { catalog.delete(id: app.id) } }
            }
        } message: { _ in
            Text("Se quitará de Let's Go MyCar en el iPhone y en CarPlay.")
        }
        .fullScreenCover(item: $resumed) { item in
            WebPlayerView(app: item.app, startURL: item.startURL, appleMusicURL: item.appleMusicURL)
        }
        .fullScreenCover(item: $openedApp) { app in WebPlayerView(app: app) }
        // Oraciones: ventana deslizante (hoja) igual que Juegos.
        .sheet(isPresented: $showPrayers, onDismiss: { pendingPrayerKey = nil; openPendingSoon() }) {
            PrayersView(startKey: pendingPrayerKey)
                .presentationDetents([.large, .medium])
                .presentationDragIndicator(.visible)
                .presentationContentInteraction(.scrolls)
        }
        .fullScreenCover(isPresented: $showCelebrations, onDismiss: { pendingCelebrationID = nil; openPendingSoon() }) {
            CelebrationsView(startID: pendingCelebrationID)
        }
        .fullScreenCover(isPresented: $showOnThisDay, onDismiss: openPendingSoon) {
            OnThisDayView()
        }
        .fullScreenCover(isPresented: $showRace, onDismiss: openPendingSoon) {
            RaceView()
        }
        // Ventana de Juegos: hoja que sube desde abajo, arrastrable (medio → completo) y con scroll.
        .sheet(isPresented: $showGames, onDismiss: {
            if let kind = pendingGamePick { pendingGamePick = nil; start(kind) } else { openPendingSoon() }
        }) {
            GamesView { kind in pendingGamePick = kind; showGames = false }
                .presentationDetents([.large, .medium])
                .presentationDragIndicator(.visible)
                .presentationContentInteraction(.scrolls)
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView { UserDefaults.standard.set(true, forKey: "onboarding.done") }
        }
        .confirmationDialog("¿Vas de pasajero?", isPresented: Binding(get: { passengerGame != nil }, set: { if !$0 { passengerGame = nil } }),
                            titleVisibility: .visible, presenting: passengerGame) { kind in
            Button("Sí, no voy conduciendo") {
                DrivingState.shared.confirmPassenger()
                start(kind)
            }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("El carro está en movimiento. Los juegos con pantalla son para pasajeros; quien maneja puede jugar solo con la voz desde el asistente «Go».")
        }
        .fullScreenCover(isPresented: $showMap, onDismiss: { pendingService = nil; openPendingSoon() }) {
            LetsGoMapView()
                .task {
                    // Búsqueda pedida por voz ("busca un montallantas").
                    guard let service = pendingService else { return }
                    try? await Task.sleep(for: .seconds(2))
                    let results = await NavigationEngine.shared.search(service)
                    let lang = GameLanguage.current
                    if let first = results.first, let distance = NavigationEngine.shared.distance(to: first.placemark.coordinate) {
                        NavigationEngine.shared.say(lang.t("\(service.title) más cercano: \(first.name ?? ""), a \(MapStore.shared.unit.spoken(distance, language: lang)). Te llevo.",
                                                           "Nearest \(service.title): \(first.name ?? ""), \(MapStore.shared.unit.spoken(distance, language: lang)) away. Taking you there."))
                        await NavigationEngine.shared.navigate(to: SavedPlace(item: first))
                    }
                }
        }
        .onAppear { OrientationController.lock(.portrait) }
    }

    /// Algo ocupa la pantalla completa encima del inicio.
    private var isCovered: Bool {
        showMap || showSettings || utility != nil || showPaywall || playingGame != nil || openedApp != nil || resumed != nil || karaoke != nil || showPrayers || showCelebrations || showOnThisDay || showRace || showSOS
    }

    // MARK: - Organizar el inicio

    private func isVisible(_ id: HomeSectionID) -> Bool {
        let sections = remote.config.sections
        switch id {
        case .navigation: return sections.map
        case .radio: return sections.radio
        case .apps: return sections.apps
        case .utilities: return sections.utilities
        case .karaoke: return sections.karaoke
        case .onThisDay: return sections.onThisDay
        case .race: return sections.race
        case .faith: return sections.prayers || sections.celebrations
        }
    }

    @ViewBuilder
    private func section(_ id: HomeSectionID) -> some View {
        switch id {
        case .navigation: mapSection
        case .radio: radioSection
        case .apps: appsSection
        case .utilities: utilitiesSection
        case .karaoke: karaokeSection
        case .onThisDay: onThisDaySection
        case .race: raceSection
        case .faith: faithAndCelebrationsSection
        }
    }

    /// Una sección: en modo organizar tiembla y se arrastra entera a otro lugar.
    private func sectionContainer(_ id: HomeSectionID) -> some View {
        section(id)
            .padding(layout.editing ? 10 : 0)
            .background {
                if layout.editing {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                }
            }
            .opacity(draggingSection == id ? 0.4 : 1)
            .reorderable(layout.editing, id: id.rawValue) {
                draggingSection = id
                sectionOrder = layout.sections
            } preview: {
                SectionDragPreview(id: id)
            } delegate: {
                ReorderDropDelegate(target: id, order: $sectionOrder, dragging: $draggingSection) { commitSections() }
            }
            .animation(.spring(duration: 0.3), value: layout.editing)
    }

    private var organizeBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.draw.fill").font(.title3).foregroundStyle(Color.accentColor)
            Text("Arrastra secciones, utilidades y accesos de navegación para ordenarlos.")
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Listo") { finishOrganizing() }
                .buttonStyle(.borderedProminent)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private func startOrganizing() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.spring(duration: 0.35)) { layout.editing = true }
    }

    private func finishOrganizing() {
        commitSections(); commitUtilities(); commitNavigation()
        withAnimation(.spring(duration: 0.35)) { layout.editing = false }
    }

    private func commitSections() {
        if let order = sectionOrder { layout.setSections(order) }
        withAnimation(.spring(duration: 0.3)) { sectionOrder = nil; draggingSection = nil }
    }

    private func commitUtilities() {
        if let order = utilityOrder { layout.setUtilities(order) }
        withAnimation(.spring(duration: 0.3)) { utilityOrder = nil; draggingUtility = nil }
    }

    private func commitNavigation() {
        if let order = navOrder { layout.setNavigation(order) }
        withAnimation(.spring(duration: 0.3)) { navOrder = nil; draggingNav = nil }
    }

    private func openNav(_ item: NavItemID) {
        switch item {
        case .map: showMap = true
        case .radioPhone: showRadioPhone = true
        case .sos: showSOS = true
        }
    }

    @ViewBuilder
    private func navCard(_ item: NavItemID) -> some View {
        switch item {
        case .map: MapCard()
        case .radioPhone: WalkieTalkieCard()
        case .sos: SOSCard()
        }
    }

    private var appsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Apps", systemImage: "square.grid.2x2.fill")
            if catalog.visibleApps.isEmpty {
                ContentUnavailableView {
                    Label("Sin apps", systemImage: "square.dashed")
                } description: {
                    Text("Agrega una app o muestra una oculta.")
                } actions: {
                    Button("Agregar app") { auth.perform { creatingApp = true } }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            } else {
                LazyVGrid(columns: columns, spacing: 22) {
                    ForEach(dragOrder ?? catalog.visibleApps) { app in
                        Button { if store.canUse(app: app) { openedApp = app } else { showPaywall = true } } label: { AppTile(app: app) }
                            .buttonStyle(PressableStyle())
                            .jiggle(layout.editing)
                            .opacity(draggingID == app.id ? 0.35 : 1)
                            .contextMenu { tileMenu(for: app) } preview: {
                                AppTile(app: app).padding(20).frame(width: 140)
                            }
                            .onDrag {
                                draggingID = app.id
                                dragOrder = catalog.visibleApps
                                return NSItemProvider(object: app.id.uuidString as NSString)
                            } preview: {
                                AppIconView(app: app, size: HomeIcon.size)
                            }
                            .onDrop(of: [.text], delegate: TileDropDelegate(
                                target: app, order: $dragOrder, draggingID: $draggingID, commit: commitDrag))
                    }
                }
                .onDrop(of: [.text], isTargeted: nil) { _ in commitDrag(); return true }
                .animation(.spring(duration: 0.3), value: (dragOrder ?? catalog.visibleApps).map(\.id))
            }
        }
    }

    /// Guarda el orden arrastrado (pide Face ID si la administración está bloqueada; si falla, se revierte).
    private func commitDrag() {
        guard let order = dragOrder else { return }
        draggingID = nil
        let ids = order.map(\.id)
        guard ids != catalog.visibleApps.map(\.id) else { dragOrder = nil; return }
        Task {
            if (try? await auth.authenticate()) == true { catalog.reorderVisible(ids) }
            withAnimation(.spring(duration: 0.3)) { dragOrder = nil }
        }
    }

    /// Menú "+" del Home: agregar, volver a mostrar apps ocultas o ir a la administración completa.
    private var manageMenu: some View {
        Menu {
            Button { auth.perform { creatingApp = true } } label: {
                Label("Agregar app", systemImage: "plus.app")
            }
            Button { startOrganizing() } label: {
                Label("Organizar inicio", systemImage: "square.grid.3x3.topleft.filled")
            }
            if layout.isCustomized {
                Button { withAnimation(.spring(duration: 0.35)) { layout.reset() } } label: {
                    Label("Restaurar orden", systemImage: "arrow.counterclockwise")
                }
            }
            if !catalog.hiddenApps.isEmpty {
                Button {
                    auth.perform(always: true, reason: String(localized: "Ver las apps ocultas")) { showHiddenApps = true }
                } label: {
                    Label("Apps ocultas", systemImage: "eye.slash")
                }
            }
            Divider()
            ShareLink(item: Self.shareURL, subject: Text("Let's Go MyCar"),
                      message: Text("Te comparto Let's Go MyCar, la app para el carro con mapas, radio y más.")) {
                Label("Compartir app", systemImage: "square.and.arrow.up")
            }
            Button { showAdmin = true } label: {
                Label("Administrar apps", systemImage: "square.grid.2x2")
            }
        } label: {
            Image(systemName: "plus")
        }
        .accessibilityLabel(Text("Administrar apps"))
    }

    /// Enlace que se comparte desde el inicio (la web de la app).
    static let shareURL = URL(string: "https://capitalgamescolombia.com")!

    /// Menú contextual (mantener presionado) de cada app del Home.
    @ViewBuilder
    private func tileMenu(for app: LinkedApp) -> some View {
        Button { if store.canUse(app: app) { openedApp = app } else { showPaywall = true } } label: { Label("Abrir", systemImage: "play.fill") }
        Button { auth.perform { editingApp = app } } label: { Label("Editar", systemImage: "pencil") }
        if catalog.canMove(id: app.id, .earlier) || catalog.canMove(id: app.id, .later) {
            Section {
                if catalog.canMove(id: app.id, .earlier) {
                    Button { auth.perform { catalog.move(id: app.id, .earlier) } } label: {
                        Label("Mover antes", systemImage: "arrow.backward")
                    }
                }
                if catalog.canMove(id: app.id, .later) {
                    Button { auth.perform { catalog.move(id: app.id, .later) } } label: {
                        Label("Mover después", systemImage: "arrow.forward")
                    }
                }
            }
        }
        Section {
            Button { auth.perform { withAnimation { catalog.setEnabled(false, for: app.id) } } } label: {
                Label("Ocultar del inicio", systemImage: "eye.slash")
            }
            Button(role: .destructive) { confirmDelete = app } label: {
                Label("Eliminar", systemImage: "trash")
            }
        }
    }

    private func playPendingKaraoke() {
        guard let pick = games.karaokeToPlay, pick.origin == .phone else { return }
        games.karaokeToPlay = nil
        karaoke = pick
    }

    private var karaokeSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Karaoke", systemImage: "music.mic")
            Button { start(.karaoke) } label: {
                HStack(spacing: 14) {
                    SectionIcon(section: .karaoke)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("¿Qué quieres cantar?")
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text("Dila en voz alta: busca en Apple Music y pone la versión karaoke")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer()
                    Image(systemName: "mic.fill")
                        .font(.title3)
                        .foregroundStyle(.tint)
                }
                .padding(14)
                .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            }
            .buttonStyle(PressableStyle())
        }
    }

    /// Al cerrar un juego: abre lo que haya quedado pendiente (karaoke o destino pedido por voz).
    private func afterGame() {
        playPendingKaraoke()
        openPending()
    }

    /// Tras cerrar una pantalla completa: SwiftUI necesita un momento antes de presentar otra.
    private func openPendingSoon() {
        guard router.pendingPhone != nil else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            openPending()
        }
    }

    /// Abre un destino pedido por el asistente "Let's Go", Siri o Atajos.
    private func openPending() {
        guard let target = router.pendingPhone else { return }
        router.pendingPhone = nil
        switch target {
        case .app(let id):
            if let app = catalog.apps.first(where: { $0.id == id }) {
                if store.canUse(app: app) { openedApp = app } else { showPaywall = true }
            }
        case .radio:
            showRadio = true
        case .map:
            showMap = true
        case .radioPhone:
            showRadioPhone = true
        case .prayers(let id):
            pendingPrayerKey = id
            showPrayers = true
        case .celebrations(let id):
            pendingCelebrationID = id
            showCelebrations = true
        case .onThisDay:
            showOnThisDay = true
        case .race:
            showRace = true
        case .service(let service):
            pendingService = service
            showMap = true
        case .utility(let kind):
            utility = kind
        case .sos:
            showSOS = true
        case .karaoke:
            start(.karaoke)
        case .game(let kind):
            start(kind)
        }
    }

    /// La primera vez se ofrece la prueba de 30 días (no aplica a compilaciones de desarrollo).
    /// Primero la presentación; la prueba gratis se ofrece en una visita posterior, no al abrir por primera vez.
    private func offerTrialOnce() {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: "onboarding.done") else {
            showOnboarding = true
            return
        }
        let launches = defaults.integer(forKey: "onboarding.launchesAfter") + 1
        defaults.set(launches, forKey: "onboarding.launchesAfter")
        guard launches >= 2 else { return }
        let key = "onboarding.trialOffered"
        guard !defaults.bool(forKey: key) else { return }
        Task {
            await store.refresh()
            guard store.access == .free, !store.trialUsed else { return }
            UserDefaults.standard.set(true, forKey: key)
            showPaywall = true
        }
    }

    /// Inicia un juego si el plan lo permite; si no, muestra el plan de pago.
    private func start(_ kind: GameKind) {
        guard store.canPlay(kind) else {
            showPaywall = true
            return
        }
        // Modo pasajero: con el carro en movimiento, los juegos en pantalla piden confirmar que no conduce.
        if DrivingState.shared.restrictsTouch {
            passengerGame = kind
            return
        }
        openedApp = nil
        playingGame = games.start(kind)
    }

    private var utilitiesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Utilidades", systemImage: "wrench.and.screwdriver.fill")
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(utilityOrder ?? layout.utilities) { kind in
                    Button { if !layout.editing { utility = kind } } label: { UtilityTile(kind: kind) }
                        .buttonStyle(PressableStyle())
                        .jiggle(layout.editing)
                        .opacity(draggingUtility == kind ? 0.35 : 1)
                        .reorderable(layout.editing, id: kind.rawValue) {
                            draggingUtility = kind
                            utilityOrder = layout.utilities
                        } preview: {
                            UtilityIcon(kind: kind)
                        } delegate: {
                            ReorderDropDelegate(target: kind, order: $utilityOrder, dragging: $draggingUtility) { commitUtilities() }
                        }
                }
            }
            .animation(.spring(duration: 0.3), value: utilityOrder ?? layout.utilities)
            .padding(14)
            .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .task { await WeatherStore.shared.load(ask: false) }
    }

    private var mapSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Navegación", systemImage: "map.fill")
            ForEach(navOrder ?? layout.navigation) { item in
                Button { if !layout.editing { openNav(item) } } label: { navCard(item) }
                    .buttonStyle(PressableStyle())
                    .jiggle(layout.editing)
                    .opacity(draggingNav == item ? 0.35 : 1)
                    .reorderable(layout.editing, id: item.rawValue) {
                        draggingNav = item
                        navOrder = layout.navigation
                    } preview: {
                        navCard(item).frame(width: 300)
                    } delegate: {
                        ReorderDropDelegate(target: item, order: $navOrder, dragging: $draggingNav) { commitNavigation() }
                    }
            }
            .animation(.spring(duration: 0.3), value: navOrder ?? layout.navigation)
        }
    }

    /// Oraciones y Celebraciones en una sola sección: se desliza de lado para cambiar de opción.
    private var faithAndCelebrationsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Fe y celebraciones", systemImage: "sparkles")
            TabView {
                if remote.config.sections.prayers {
                    Button { pendingPrayerKey = nil; showPrayers = true } label: { PrayersCard() }
                        .buttonStyle(PressableStyle())
                        .padding(.bottom, 30)
                }
                if remote.config.sections.celebrations {
                    Button { pendingCelebrationID = nil; showCelebrations = true } label: { CelebrationsCard() }
                        .buttonStyle(PressableStyle())
                        .padding(.bottom, 30)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .frame(height: 150)
        }
    }

    private var raceSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Carreras", systemImage: "flag.checkered")
            Button { showRace = true } label: { RaceCard() }
                .buttonStyle(PressableStyle())
        }
    }

    private var onThisDaySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Un día como hoy", systemImage: "calendar")
            Button { showOnThisDay = true } label: { OnThisDayCard() }
                .buttonStyle(PressableStyle())
        }
    }

    private var radioSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Emisoras", systemImage: "dot.radiowaves.left.and.right")
            NavigationLink {
                RadioView()
            } label: {
                RadioCard(place: directory.place)
            }
            .buttonStyle(PressableStyle())
        }
    }
}

/// Reordena en vivo: al pasar el icono arrastrado sobre otro, ocupa su lugar.
private struct TileDropDelegate: DropDelegate {
    let target: LinkedApp
    @Binding var order: [LinkedApp]?
    @Binding var draggingID: UUID?
    let commit: () -> Void

    func dropEntered(info: DropInfo) {
        guard let draggingID, draggingID != target.id, var current = order,
              let from = current.firstIndex(where: { $0.id == draggingID }),
              let to = current.firstIndex(where: { $0.id == target.id }) else { return }
        current.move(fromOffsets: IndexSet(integer: from), toOffset: to > from ? to + 1 : to)
        withAnimation(.spring(duration: 0.3)) { order = current }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        commit()
        return true
    }
}

/// Tarjeta de Let's Go Maps en el inicio.
struct MapCard: View {
    @ObservedObject private var remote = RemoteConfigStore.shared
    @ObservedObject private var store = MapStore.shared

    var body: some View {
        HStack(spacing: 14) {
            SectionIcon(section: .map)
            VStack(alignment: .leading, spacing: 3) {
                Text("Let's Go Maps").font(.headline).foregroundStyle(.primary)
                Text("Rutas con voz, tráfico y reportes en la vía").font(.subheadline).foregroundStyle(.secondary)
                if remote.config.rewards.enabled { HStack(spacing: 10) {
                    Label("\(store.wallet.coins)", systemImage: "circle.circle.fill").foregroundStyle(Color(hex: "#FFC300"))
                    Label("\(store.wallet.diamonds)", systemImage: "diamond.fill").foregroundStyle(Color(hex: "#3FD0FF"))
                }
                .font(.caption.weight(.heavy)) }
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct GameCard: View {
    let kind: GameKind
    var locked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                GameIconView(kind: kind, size: HomeIcon.size)
                Spacer()
                if locked {
                    Image(systemName: "lock.fill")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .padding(6)
                        .background(Color.secondary.opacity(0.15), in: Circle())
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(kind.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct SectionHeader: View {
    let title: LocalizedStringKey
    let systemImage: String
    @ObservedObject private var layout = HomeLayout.shared

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage)
                .font(.title3.weight(.semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.primary)
            Spacer(minLength: 0)
            if layout.editing {
                Image(systemName: "line.3.horizontal")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        // Como en el iPhone: mantener presionado entra a organizar el inicio.
        .onLongPressGesture(minimumDuration: 0.5) {
            guard !layout.editing else { return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            withAnimation(.spring(duration: 0.35)) { layout.editing = true }
        }
        .accessibilityAction(named: Text("Organizar inicio")) { layout.editing = true }
    }
}

/// Lo que se ve bajo el dedo al arrastrar una sección.
struct SectionDragPreview: View {
    let id: HomeSectionID

    private var info: (LocalizedStringKey, String) {
        switch id {
        case .navigation: ("Navegación", "map.fill")
        case .radio: ("Emisoras", "dot.radiowaves.left.and.right")
        case .apps: ("Apps", "square.grid.2x2.fill")
        case .utilities: ("Utilidades", "wrench.and.screwdriver.fill")
        case .karaoke: ("Karaoke", "music.mic")
        case .onThisDay: ("Un día como hoy", "calendar")
        case .race: ("Carreras", "flag.checkered")
        case .faith: ("Fe y celebraciones", "sparkles")
        }
    }

    var body: some View {
        Label(info.0, systemImage: info.1)
            .font(.headline)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(.regularMaterial, in: Capsule())
    }
}

extension View {
    /// Arrastrar y soltar solo en modo organizar (fuera de él, los toques abren como siempre).
    @ViewBuilder
    func reorderable<Preview: View, Delegate: DropDelegate>(_ enabled: Bool, id: String,
                                                            began: @escaping () -> Void,
                                                            @ViewBuilder preview: @escaping () -> Preview,
                                                            delegate: () -> Delegate) -> some View {
        if enabled {
            self
                .onDrag {
                    began()
                    return NSItemProvider(object: id as NSString)
                } preview: { preview() }
                .onDrop(of: [.text], delegate: delegate())
        } else {
            self
        }
    }
}

struct AppTile: View {
    let app: LinkedApp

    var body: some View {
        VStack(spacing: 8) {
            AppIconView(app: app, size: HomeIcon.size)
            Text(app.displayName)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Icono con forma squircle de iOS: icono del sitio si está disponible, si no un SF Symbol sobre el color de la app.
struct AppIconView: View {
    let app: LinkedApp
    var size: CGFloat = 60

    @State private var siteIcon: UIImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        ZStack {
            if let siteIcon, siteIcon.size.width * siteIcon.scale >= 256 {
                // Icono oficial del App Store: ocupa todo el squircle.
                Image(uiImage: siteIcon)
                    .resizable()
                    .scaledToFill()
            } else if let siteIcon {
                // Favicon pequeño: centrado sobre blanco.
                Color.white
                Image(uiImage: siteIcon)
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.14)
            } else {
                LinearGradient(colors: [app.tint.opacity(0.85), app.tint],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: app.symbolName)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
        .task(id: app.host) {
            siteIcon = IconProvider.shared.cachedSiteIcon(for: app)
            if siteIcon == nil { siteIcon = await IconProvider.shared.siteIcon(for: app) }
        }
    }
}

struct RadioCard: View {
    let place: RadioPlace?

    var body: some View {
        HStack(spacing: 14) {
            SectionIcon(section: .radio)

            VStack(alignment: .leading, spacing: 3) {
                Text("Emisoras en vivo")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Label {
                    Text(place?.title ?? String(localized: "Estaciones cerca de ti"))
                } icon: {
                    Image(systemName: "location.fill")
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .labelStyle(.titleAndIcon)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}


/// Tamaño único de los iconos del inicio (apps, navegación, radio, karaoke y juegos).
enum HomeIcon {
    static let size: CGFloat = 64
}

/// Icono de una sección del inicio: el que se suba en el portal o el de la app.
struct SectionIcon: View {
    let section: HomeSection
    var size: CGFloat = HomeIcon.size
    @ObservedObject private var remote = RemoteConfigStore.shared
    @State private var custom: UIImage?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        Group {
            if let image = custom ?? remote.sectionIconURL(section).flatMap({ IconProvider.shared.cachedImage(for: $0) }) {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                switch section {
                case .map: MapAppIcon(size: size)
                case .karaoke: GameIconView(kind: .karaoke, size: size)
                case .radio:
                    ZStack {
                        LinearGradient(colors: [Color(hex: "#FF7A45"), Color(hex: "#C2187A")], startPoint: .topLeading, endPoint: .bottomTrailing)
                        Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: size * 0.42, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
        .task(id: remote.sectionIconURL(section)) {
            if let url = remote.sectionIconURL(section) { custom = await IconProvider.shared.image(from: url) } else { custom = nil }
        }
    }
}
