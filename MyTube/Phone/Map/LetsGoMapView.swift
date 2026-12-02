import MapKit
import SwiftUI

/// Lets Go Map: mapa interactivo con el vehículo 3D del conductor, ruta con voz, recompensas,
/// avisos cercanos y la comunidad (reportes, mensajes, notas de voz y saludos fijados 1 hora).
struct LetsGoMapView: View {
    /// En CarPlay se muestra sin hojas ni botones táctiles (se controla con los botones del auto).
    var isCar = false

    @ObservedObject private var engine = NavigationEngine.shared
    @ObservedObject private var store = MapStore.shared
    @ObservedObject private var cloud = LetsGoCloud.shared
    @ObservedObject private var assistant = MapAssistant.shared
    @ObservedObject private var road = RoadFeatures.shared
    @StateObject private var recorder = AudioNoteRecorder()
    @Environment(\.dismiss) private var dismiss

    @State private var position: MapCameraPosition = .userLocation(followsHeading: true, fallback: .automatic)
    @State private var cameraHeading: Double = 0
    @State private var sheet: MapSheet?
    @State private var toast: String?

    enum MapSheet: Identifiable {
        case report, chat, search, places, garage, settings, rules
        case pin(MapPin), driver(NearbyDriver)
        var id: String {
            switch self {
            case .pin(let pin): "pin-\(pin.id)"
            case .driver(let driver): "driver-\(driver.id)"
            default: "\(self)"
            }
        }
    }

    var body: some View {
        ZStack {
            mapLayer
            overlays
        }
        .onAppear {
            engine.start()
            CommunityAnnouncer.shared.attach()
            cloud.start()
            RoadFeatures.shared.start()
            if store.shareLocation && !store.sharingNoticeShown {
                store.sharingNoticeShown = true
                engine.showBanner(String(localized: "Otros conductores te ven como \(store.profile.nickname). Puedes ocultarte en Ajustes del mapa."))
            }
            Task {
                try? await Task.sleep(for: .seconds(1))
                assistant.greet()
                assistant.startHandsFree()
            }
        }
        .onDisappear {
            // La ruta y el viaje siguen activos (y guardados) aunque se cierre el mapa.
            assistant.cancel()
            assistant.stopHandsFree()
            cloud.stop()
            RoadFeatures.shared.stop()
            engine.stopIfIdle()
        }
        .onChange(of: engine.restSuggestion) { _, value in
            if value != nil { assistant.offerRest() }
        }
        .sheet(item: $sheet) { sheet in
            MapSheetContent(sheet: sheet, recorder: recorder) { message in show(message) }
                .presentationDetents(detents(for: sheet))
                .presentationDragIndicator(.visible)
        }
    }

    private func detents(for sheet: MapSheet) -> Set<PresentationDetent> {
        switch sheet {
        case .pin, .driver, .chat: [.medium]
        case .garage, .places, .search, .settings: [.large]
        default: [.medium, .large]
        }
    }

    // MARK: - Mapa

    private var mapLayer: some View {
        Map(position: $position, interactionModes: .all) {
            routeContent
            roadContent
            collectiblesContent
            pinsContent
            driversContent
            selfContent
        }
        .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .including([.gasStation, .restaurant, .hotel, .police, .parking])))
        .mapControls {
            MapCompass()
            MapScaleView()
        }
        .onMapCameraChange(frequency: .continuous) { context in
            cameraHeading = context.camera.heading
        }
        .ignoresSafeArea()
    }

    @MapContentBuilder
    private var routeContent: some MapContent {
        if let route = engine.route {
            MapPolyline(route.polyline)
                .stroke(Color(hex: "#3FD0FF"), style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
        }
        if let destination = engine.destination {
            Marker(destination.name, systemImage: "flag.checkered", coordinate: destination.coordinate)
                .tint(Color(hex: "#F23D5C"))
        }
    }

    /// Cámaras de velocidad (siempre) y semáforos (solo los cercanos, para no llenar el mapa).
    @MapContentBuilder
    private var roadContent: some MapContent {
        ForEach(visibleRoadFeatures) { feature in
            Annotation("", coordinate: feature.coordinate, anchor: .center) {
                RoadFeatureMarker(feature: feature)
            }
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

    @MapContentBuilder
    private var collectiblesContent: some MapContent {
        ForEach(engine.collectibles) { item in
            Annotation("", coordinate: item.coordinate, anchor: .center) {
                CollectibleView(kind: item.kind)
            }
        }
    }

    @MapContentBuilder
    private var pinsContent: some MapContent {
        ForEach(cloud.pins) { pin in
            Annotation("", coordinate: pin.coordinate, anchor: .bottom) {
                PinMarker(pin: pin).onTapGesture { openPin(pin) }
            }
        }
    }

    @MapContentBuilder
    private var driversContent: some MapContent {
        ForEach(cloud.nearbyDrivers) { driver in
            Annotation("", coordinate: driver.coordinate, anchor: .center) {
                DriverAnnotation(driver: driver, cameraHeading: cameraHeading).onTapGesture { openDriver(driver) }
            }
        }
    }

    @MapContentBuilder
    private var selfContent: some MapContent {
        if let location = engine.location {
            Annotation("", coordinate: location.coordinate, anchor: .center) {
                VehicleMarker(kind: store.profile.vehicle, colorHex: store.profile.colorHex, avatar: store.profile.avatar,
                              heading: engine.heading - cameraHeading, size: isCar ? 70 : 78)
            }
        }
    }

    private func openPin(_ pin: MapPin) {
        if !isCar { sheet = .pin(pin) }
    }

    private func openDriver(_ driver: NearbyDriver) {
        if !isCar { sheet = .driver(driver) }
    }

    // MARK: - Capas encima del mapa

    private var overlays: some View {
        VStack(spacing: 10) {
            topBar
            if let instruction = engine.nextInstruction {
                InstructionCard(instruction: instruction, distance: engine.distanceToNextStep.map { store.unit.short($0) })
            }
            if let banner = engine.banner {
                BannerView(text: banner)
            }
            if let toast {
                BannerView(text: toast, symbol: "checkmark.circle.fill")
            }
            Spacer()
            HStack(alignment: .bottom) {
                Speedometer(speed: store.unit.speed(engine.speed), unit: store.unit.speedLabel)
                Spacer()
                if !isCar { sideButtons }
            }
            if !isCar { bottomPanel }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
        .overlay {
            if let reward = engine.lastReward {
                RewardBurst(kind: reward)
            }
        }
        .overlay(alignment: .bottom) {
            if assistant.isActive {
                AssistantCard(assistant: assistant)
                    .padding(.horizontal, 14)
                    .padding(.bottom, isCar ? 10 : 90)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay { SiriEdgeGlow(voice: assistant.voice) }
        .animation(.spring(duration: 0.4), value: assistant.isActive)
        .sheet(item: $assistant.results) { results in
            PlaceResultsSheet(results: results)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .animation(.spring(duration: 0.4), value: engine.banner)
        .animation(.spring(duration: 0.4), value: engine.nextInstruction)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            if !isCar {
                MapRoundButton(symbol: "xmark") { dismiss() }
            }
            WalletChip(coins: store.wallet.coins, diamonds: store.wallet.diamonds)
            Spacer()
            if assistant.isWaitingForWakeWord && !assistant.isActive {
                WakeWordChip()
            }
            if cloud.isConfigured {
                CommunityChip(drivers: cloud.nearbyDrivers.count, live: cloud.isLive, sharing: store.shareLocation)
            }
            if !isCar {
                MapRoundButton(symbol: "gearshape.fill") { sheet = .settings }
            }
        }
        .padding(.top, 6)
    }

    private var sideButtons: some View {
        VStack(spacing: 10) {
            MapRoundButton(symbol: "waveform", tint: Color(hex: "#F23D5C")) { assistant.listen() }
                .accessibilityLabel(Text("Asistente Lets Go"))
            MapRoundButton(symbol: "location.north.line.fill") {
                withAnimation { position = .userLocation(followsHeading: true, fallback: .automatic) }
            }
            MapRoundButton(symbol: "exclamationmark.bubble.fill", tint: Color(hex: "#FF9F0A")) { requireRules(.report) }
            MapRoundButton(symbol: "text.bubble.fill", tint: Color(hex: "#5E5CE6")) { requireRules(.chat) }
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
            MapRoundButton(symbol: "car.side.fill", tint: Color(hex: "#F23D5C")) { sheet = .garage }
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
                    Button { sheet = .places } label: {
                        Label("¿A dónde vamos?", systemImage: "magnifyingglass")
                            .font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .background(.regularMaterial, in: Capsule())
                    }
                    .foregroundStyle(.primary)
                    Button { sheet = .search } label: {
                        Image(systemName: "wrench.and.screwdriver.fill")
                            .font(.headline)
                            .frame(width: 50, height: 50)
                            .background(.regularMaterial, in: Circle())
                    }
                    .foregroundStyle(.primary)
                    .accessibilityLabel(Text("Buscar servicios cerca"))
                    Button { Task { await engine.startTrip() } } label: {
                        Text("Iniciar")
                            .font(.headline)
                            .padding(.horizontal, 18)
                            .frame(height: 50)
                            .background(Color(hex: "#F23D5C"), in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
            }
        }
    }

    private func requireRules(_ next: MapSheet) {
        guard cloud.isConfigured else {
            show(String(localized: "La comunidad de Lets Go Map aún no está configurada."))
            return
        }
        sheet = store.acceptedRules ? next : .rules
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

/// Indicador de manos libres: el asistente espera "Lets Go".
struct WakeWordChip: View {
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "mic.fill")
                .foregroundStyle(Color(hex: "#F23D5C"))
                .scaleEffect(pulse ? 1.15 : 0.9)
            Text("«Lets Go»").font(.caption.weight(.bold))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .onAppear { withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { pulse = true } }
        .accessibilityLabel(Text("Manos libres: di Lets Go y tu orden"))
    }
}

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

    var body: some View {
        NavigationStack {
            List(results.items) { result in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.item.name ?? "").font(.headline)
                            Text(result.item.placemark.title ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            if let time = result.travelTime {
                                Text("\(max(1, Int(time / 60))) min").font(.headline).monospacedDigit()
                            }
                            if let distance = result.distance {
                                Text(store.unit.short(distance)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                    HStack(spacing: 10) {
                        if engine.routeTarget != nil {
                            Button { Task { await MapAssistant.shared.choose(result, asStop: true) } } label: {
                                Label("Agregar parada", systemImage: "plus.circle.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            Button { Task { await MapAssistant.shared.choose(result, asStop: false) } } label: {
                                Label("Nuevo destino", systemImage: "flag.checkered")
                            }
                            .buttonStyle(.bordered)
                        } else {
                            Button { Task { await MapAssistant.shared.choose(result, asStop: false) } } label: {
                                Label("Iniciar viaje", systemImage: "car.fill")
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        Spacer()
                        Button { store.addFavorite(result.place) } label: {
                            Image(systemName: store.isFavorite(result.item.placemark.coordinate) ? "star.fill" : "star")
                        }
                        .buttonStyle(.borderless)
                    }
                    .controlSize(.small)
                }
                .padding(.vertical, 4)
            }
            .navigationTitle(results.title)
            .navigationBarTitleDisplayMode(.inline)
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
                .frame(width: 50, height: 50)
                .background(.regularMaterial, in: Circle())
                .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
        }
        .buttonStyle(PressableStyle())
    }
}

struct Speedometer: View {
    let speed: Int
    let unit: String

    var body: some View {
        VStack(spacing: -2) {
            Text("\(speed)")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(unit).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
        }
        .frame(width: 84, height: 84)
        .background(.regularMaterial, in: Circle())
        .overlay(Circle().strokeBorder(Color(hex: "#3FD0FF").opacity(0.6), lineWidth: 3))
        .shadow(color: .black.opacity(0.2), radius: 8, y: 4)
        .animation(.snappy, value: speed)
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
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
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
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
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
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                if let eta {
                    Text(eta, style: .time).font(.title3.weight(.heavy))
                    Text("Llegada").font(.caption).foregroundStyle(.secondary)
                } else if let started {
                    Text(started, style: .timer).font(.title3.weight(.heavy)).monospacedDigit()
                    Text("En viaje").font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider().frame(height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(remaining ?? distance).font(.title3.weight(.heavy)).monospacedDigit()
                Text(remaining == nil ? "Recorrido" : "Faltan").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: onEnd) {
                Text("Terminar")
                    .font(.headline)
                    .padding(.horizontal, 18)
                    .frame(height: 46)
                    .background(Color(hex: "#FF453A"), in: Capsule())
                    .foregroundStyle(.white)
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct CollectibleView: View {
    let kind: Collectible.Kind
    @State private var bounce = false

    var body: some View {
        Image(systemName: kind == .diamond ? "diamond.fill" : "circle.circle.fill")
            .font(.system(size: kind == .diamond ? 26 : 22, weight: .bold))
            .foregroundStyle(kind == .diamond ? Color(hex: "#3FD0FF") : Color(hex: "#FFC300"))
            .shadow(color: (kind == .diamond ? Color(hex: "#3FD0FF") : Color(hex: "#FFC300")).opacity(0.8), radius: 8)
            .offset(y: bounce ? -6 : 0)
            .rotation3DEffect(.degrees(bounce ? 180 : 0), axis: (x: 0, y: 1, z: 0))
            .onAppear {
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { bounce = true }
            }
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
                Circle().fill(color).frame(width: 40, height: 40)
                Image(systemName: symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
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
    let onFinish: (URL?) -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        ZStack {
            Circle()
                .fill(recorder.isRecording ? Color(hex: "#FF453A") : Color(.systemBackground).opacity(0.001))
                .background(.regularMaterial, in: Circle())
                .frame(width: recorder.isRecording ? 64 : 50, height: recorder.isRecording ? 64 : 50)
            if recorder.isRecording {
                Circle()
                    .trim(from: 0, to: recorder.elapsed / AudioNoteRecorder.maxSeconds)
                    .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 58, height: 58)
            }
            Image(systemName: "mic.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(recorder.isRecording ? .white : Color(hex: "#BF5AF2"))
        }
        .opacity(isEnabled ? 1 : 0.4)
        .shadow(color: .black.opacity(0.15), radius: 6, y: 3)
        .gesture(
            LongPressGesture(minimumDuration: 0.2)
                .onEnded { _ in Task { _ = await recorder.start() } }
                .sequenced(before: DragGesture(minimumDistance: 0).onEnded { _ in onFinish(recorder.stop()) })
        )
        .animation(.spring(duration: 0.3), value: recorder.isRecording)
        .accessibilityLabel(Text("Mantén presionado para grabar una nota de voz"))
    }
}
