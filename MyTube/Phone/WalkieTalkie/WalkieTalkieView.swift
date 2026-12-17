import MapKit
import SwiftUI

/// Radioteléfono / Walkie-Talkie de Let's Go MyCar.
/// FASE 2: interfaz navegable con datos simulados (ver docs/RADIOTELEFONO.md).
struct WalkieTalkieView: View {
    /// false cuando se abre desde Let's Go Maps: cerrar la radio vuelve al mapa.
    var allowsMaps = true
    @ObservedObject private var radio = WalkieTalkieStore.shared
    @ObservedObject private var rooms = RadioRoomsStore.shared
    @State private var showMembers = false
    @Environment(\.dismiss) private var dismiss

    @State private var expanded = false
    @State private var dragOffset: CGFloat = 0
    @State private var position: MapCameraPosition = .automatic
    @State private var selectedReport: VoiceReport?
    @State private var sheet: Sheet?
    @State private var showMaps = false
    @State private var toast: String?

    enum Sheet: String, Identifiable {
        case drivers, city, privacy, chat
        var id: String { rawValue }
    }

    var body: some View {
        GeometryReader { proxy in
            let height = proxy.size.height
            ZStack {
                RadioPalette.graphite.ignoresSafeArea()
                VStack(spacing: 12) {
                    CityHeader(radio: radio, close: { dismiss() }, openMaps: allowsMaps ? { showMaps = true } : nil,
                               openCity: { sheet = .city }, openPrivacy: { sheet = .privacy })
                    SpeakerIndicator(radio: radio)
                    if radio.micDenied {
                        Label("Activa el micrófono en Ajustes para hablar en la radio.", systemImage: "mic.slash.fill")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(RadioPalette.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    HStack(spacing: 8) {
                        participants
                        chatButton
                    }
                    compactMap(height: max(190, height * 0.32))
                    RecentReportsList(radio: radio) { selectedReport = $0 }
                        .frame(maxHeight: .infinity)
                    PushToTalkButton(radio: radio, size: height < 760 ? 118 : 148)
                        .padding(.bottom, 4)
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .overlay(alignment: .bottom) { categoryPicker.padding(.bottom, height < 760 ? 200 : 236) }

                if expanded {
                    ExpandedRadioMap(radio: radio, position: $position, selected: $selectedReport, collapse: collapse)
                        .offset(y: max(0, dragOffset))
                        .transition(.move(edge: .bottom))
                        .zIndex(1)
                }
                if let toast {
                    Text(toast)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(RadioPalette.green, in: Capsule())
                        .frame(maxHeight: .infinity, alignment: .top)
                        .padding(.top, 8)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .zIndex(2)
                }
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .onAppear {
            // Desde el mapa («Entrar a la radio») siempre conecta; desde el inicio respeta el interruptor.
            if !allowsMaps || !UserDefaults.standard.bool(forKey: "radio.switchedOff") { radio.start() }
            centerOnRoom(animated: false)
            if rooms.pendingInvite != nil { sheet = .city }
        }
        .onChange(of: radio.city) { _, _ in centerOnRoom(animated: true) }
        .onChange(of: radio.room?.id) { _, _ in centerOnRoom(animated: true) }
        // Invitación recibida por enlace: se abre «Salas» con el código.
        .onChange(of: rooms.pendingInvite) { _, code in if code != nil { sheet = .city } }
        // Sala privada abierta: miembros y su ubicación cada 15 s.
        .task(id: radio.room?.id) {
            guard let room = radio.room else { return }
            var first = true
            while !Task.isCancelled {
                await rooms.refreshMembers(of: room)
                if first { first = false; centerOnRoom(animated: true) }
                try? await Task.sleep(for: .seconds(15))
            }
        }
        // Chat de la sala: lo nuevo llega al instante por la radio; esta recarga cubre lo que pasó sin conexión.
        .task(id: radio.chatChannel) {
            while !Task.isCancelled {
                await radio.loadChat()
                try? await Task.sleep(for: .seconds(20))
            }
        }
        .sheet(isPresented: $showMembers) {
            if let room = radio.room {
                RoomMembersList(room: room) { member in
                    Task {
                        try? await Task.sleep(for: .milliseconds(350))
                        rooms.selectedMember = member
                    }
                }
            }
        }
        .sheet(item: $rooms.selectedMember) { member in
            if let room = radio.room {
                RoomMemberSheet(room: room, member: member) { goToMember($0) }
            }
        }
        .onChange(of: radio.turnGranted) { _, value in if value != nil { show(String(localized: "Tu turno: mantén presionado para hablar")) } }
        .sheet(item: $selectedReport) { report in
            ReportBottomSheet(radio: radio, reportId: report.id) { go(to: $0) }
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .drivers: RadioDriversList(radio: radio)
            case .city: RadioRoomsHome(radio: radio)
            case .privacy: RadioPrivacySheet(radio: radio)
            case .chat: RadioChatSheet(radio: radio)
            }
        }
        // La sesión de radio sigue viva: Let's Go Maps se abre encima sin cerrarla.
        .fullScreenCover(isPresented: $showMaps) { LetsGoMapView() }
    }

    // MARK: - Conductores

    @ViewBuilder
    private var participants: some View {
        if let room = radio.room { roomParticipants(room) } else { cityParticipants }
    }

    /// Sala privada: miembros en línea y quién pidió ayuda.
    private func roomParticipants(_ room: RadioRoom) -> some View {
        let list = rooms.members[room.id] ?? []
        let helping = list.filter { $0.needsHelp && $0.driverId != LetsGoCloud.shared.userId }
        return Button { showMembers = true } label: {
            HStack(spacing: 10) {
                HStack(spacing: -10) {
                    ForEach(list.prefix(6)) { member in
                        DriverAvatarView(avatar: member.avatar ?? "🙂", size: 26)
                            .frame(width: 34, height: 34)
                            .background(RadioPalette.card, in: Circle())
                            .overlay(Circle().strokeBorder(member.needsHelp ? RadioPalette.red : member.isLive ? RadioPalette.green : RadioPalette.graphite,
                                                           lineWidth: 2.5))
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(list.count) miembros · \(list.filter(\.isLive).count) en línea").font(.subheadline.weight(.bold))
                    if let first = helping.first {
                        Text("\(first.name) pidió ayuda").font(.caption.weight(.bold)).foregroundStyle(RadioPalette.red)
                    } else if room.isExpiringSoon {
                        // Que el equipo no pierda el canal: el administrador la renueva desde Salas.
                        Text(room.daysLeft == 0 ? String(localized: "Vence hoy · renuévala en Salas")
                                                : String(localized: "Vence en \(room.daysLeft) días · renuévala en Salas"))
                            .font(.caption.weight(.bold)).foregroundStyle(RadioPalette.orange)
                    } else if list.count <= 1 {
                        Text("Solo estás tú · invita a tu equipo").font(.caption.weight(.semibold)).foregroundStyle(RadioPalette.orange)
                    } else {
                        Text("Sala privada · \(room.code)").font(.caption).foregroundStyle(RadioPalette.muted)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(RadioPalette.muted)
            }
            .padding(10)
            .background(helping.isEmpty ? RadioPalette.slate : RadioPalette.red.opacity(0.22),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint(Text("Abre la lista de miembros de la sala"))
    }

    private var cityParticipants: some View {
        Button { sheet = .drivers } label: {
            HStack(spacing: 10) {
                HStack(spacing: -10) {
                    ForEach(radio.visibleDrivers.prefix(6)) { driver in
                        DriverAvatarView(avatar: driver.avatar, size: 26)
                            .frame(width: 34, height: 34)
                            .background(RadioPalette.card, in: Circle())
                            .overlay(Circle().strokeBorder(radio.speakerId == driver.id ? RadioPalette.green : RadioPalette.graphite, lineWidth: 2.5))
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(radio.visibleDrivers.count) conductores conectados").font(.subheadline.weight(.bold))
                    Text("\(radio.visibleDrivers.filter(\.sharesLocation).count) comparten ubicación")
                        .font(.caption).foregroundStyle(RadioPalette.muted)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(RadioPalette.muted)
            }
            .padding(10)
            .background(RadioPalette.slate, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .accessibilityHint(Text("Abre la lista de conductores"))
    }

    /// Chat de texto de la sala, con lo que hay sin leer.
    private var chatButton: some View {
        Button { sheet = .chat } label: {
            Image(systemName: "bubble.left.and.bubble.right.fill")
                .font(.system(size: 20, weight: .bold))
                .frame(width: 56, height: 56)
                .background(RadioPalette.slate, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if radio.unreadChat > 0 {
                        Text(radio.unreadChat > 9 ? "9+" : "\(radio.unreadChat)")
                            .font(.caption2.weight(.heavy))
                            .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 20)
                            .background(RadioPalette.red, in: Capsule())
                            .offset(x: 6, y: -6)
                    }
                }
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text("Chat de la sala"))
        .accessibilityValue(Text(radio.unreadChat > 0 ? String(localized: "\(radio.unreadChat) sin leer") : ""))
    }

    // MARK: - Mapa compacto

    private func compactMap(height: CGFloat) -> some View {
        RadioMap(radio: radio, expanded: false, selected: $selectedReport, position: $position)
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 1))
            .overlay(alignment: .top) {
                Capsule().fill(.white.opacity(0.7)).frame(width: 40, height: 5).padding(.top, 8)
            }
            .overlay(alignment: .bottomTrailing) {
                Button(action: expand) {
                    Label("Ver mapa", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(RadioPalette.graphite.opacity(0.88), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.15), lineWidth: 1))
                }
                .padding(10)
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 20).onEnded { value in
                    if value.translation.height < -40 { expand() }
                }
            )
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Mapa de la sala. Desliza hacia arriba para ampliarlo."))
    }

    // MARK: - Categoría tras hablar

    @ViewBuilder
    private var categoryPicker: some View {
        if let id = radio.pendingCategoryReport {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("¿Qué reportaste?").font(.subheadline.weight(.bold))
                    Spacer()
                    if let url = radio.reports.first(where: { $0.id == id })?.localAudio {
                        SelfMessageButton(url: url)
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(VoiceReportCategory.allCases) { category in
                            Button { radio.setCategory(category, for: id) } label: {
                                HStack(spacing: 6) {
                                    Image(category.imageName).resizable().scaledToFit().frame(width: 22, height: 22)
                                    Text(category.title).font(.subheadline.weight(.semibold))
                                }
                                .padding(.horizontal, 12).frame(height: 40)
                                .background(category.color.opacity(0.3), in: Capsule())
                                .overlay(Capsule().strokeBorder(category.color, lineWidth: 1.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(14)
            .background(RadioPalette.slate.opacity(0.97), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .shadow(color: .black.opacity(0.4), radius: 16, y: 8)
            .padding(.horizontal, 16)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: - Acciones

    private func expand() {
        withAnimation(.spring(duration: 0.45, bounce: 0.15)) { expanded = true }
    }

    private func collapse() {
        withAnimation(.spring(duration: 0.45, bounce: 0.15)) { expanded = false }
    }

    /// Ir hasta un miembro de la sala (por ejemplo, si pidió ayuda): la ruta queda en el mapa.
    private func goToMember(_ member: RoomMember) {
        guard let coordinate = member.coordinate else { return }
        let place = SavedPlace(name: member.name, address: radio.channelName, coordinate: coordinate)
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            if allowsMaps { showMaps = true } else { dismiss() }
            await NavigationEngine.shared.navigate(to: place)
        }
    }

    private func centerOnRoom(animated: Bool) {
        // Sala privada: se encuadra toda la flota (y yo), esté donde esté en el país.
        if radio.room != nil {
            var points = rooms.others(in: radio.room).compactMap(\.coordinate)
            if let here = NavigationEngine.shared.location?.coordinate { points.append(here) }
            if let region = RadioRoomsStore.region(fitting: points) {
                if animated { withAnimation(.easeInOut(duration: 0.6)) { position = .region(region) } } else { position = .region(region) }
                return
            }
        }
        let center = NavigationEngine.shared.location.map(\.coordinate).flatMap { here in
            RadioCity.containing(here) == radio.city ? here : nil
        } ?? radio.city.coordinate
        let region = MKCoordinateRegion(center: center, span: .init(latitudeDelta: 0.12, longitudeDelta: 0.12))
        if animated { withAnimation(.easeInOut(duration: 0.6)) { position = .region(region) } } else { position = .region(region) }
    }

    private func go(to report: VoiceReport) {
        guard let coordinate = report.coordinate else { return }
        selectedReport = nil
        let place = SavedPlace(name: report.category.title, address: report.city, coordinate: coordinate)
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            // Desde el mapa: se cierra la radio y la ruta queda en el mapa que ya estaba abierto.
            if allowsMaps { showMaps = true } else { dismiss() }
            await NavigationEngine.shared.navigate(to: place)
        }
    }

    private func show(_ text: String) {
        withAnimation { toast = text }
        Task {
            try? await Task.sleep(for: .seconds(3))
            withAnimation { if toast == text { toast = nil } }
        }
    }
}

// MARK: - Encabezado

struct CityHeader: View {
    @ObservedObject var radio: WalkieTalkieStore
    let close: () -> Void
    let openMaps: (() -> Void)?
    let openCity: () -> Void
    let openPrivacy: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image("radio-walkie").resizable().scaledToFit()
                    .padding(4)
                    .frame(width: 44, height: 44)
                    .background(RadioPalette.green.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 0) {
                    Text("Radio de conductores").font(.title3.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.8)
                    Text("Let's Go MyCar · Walkie-Talkie").font(.caption.weight(.semibold)).foregroundStyle(RadioPalette.muted)
                }
                Spacer(minLength: 4)
                roundButton("lock.shield", label: "Privacidad", action: openPrivacy)

                if let openMaps {
                    Button(action: openMaps) {
                        MapAppIcon(size: 38)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(Text("Abrir Let's Go Maps"))
                }
                // Cerrar siempre arriba a la derecha, como en el resto de la app.
                roundButton("xmark", label: "Cerrar", action: close)
            }
            HStack(spacing: 8) {
                // Abre «Salas de radio»: salas privadas, crear o unirse, y salas por ciudad.
                Button(action: openCity) {
                    HStack(spacing: 6) {
                        Image(systemName: radio.room == nil ? "building.2.fill" : "lock.fill").foregroundStyle(RadioPalette.green)
                        Text(radio.channelName).font(.headline).lineLimit(1)
                        Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(RadioPalette.muted)
                    }
                    .padding(.horizontal, 12).frame(height: 36)
                    .background(RadioPalette.slate, in: Capsule())
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(Text("Sala: \(radio.channelName). Cambiar de sala"))
                if radio.room == nil {
                    pill(radio.automaticCity ? "location.fill" : "hand.point.up.left.fill",
                         radio.automaticCity ? String(localized: "GPS automático") : String(localized: "Manual"),
                         radio.automaticCity ? Color(hex: "#3D8BFF") : RadioPalette.orange)
                } else {
                    pill("lock.fill", String(localized: "Privada"), RadioPalette.green)
                }
                if radio.isDemo && radio.connection == .connected {
                    pill("theatermasks.fill", String(localized: "Demo"), RadioPalette.muted)
                        .accessibilityLabel(Text("Modo demostración: conductores simulados"))
                }
                Spacer(minLength: 0)
                // Conectado / desconectado de la sala (reemplaza «Salir»).
                Toggle(isOn: Binding(get: { radio.started }, set: { on in if on { radio.start() } else { radio.leave() } })) {
                    HStack(spacing: 6) {
                        Circle().fill(radio.started ? radio.connection.color : RadioPalette.muted).frame(width: 9, height: 9)
                        Text(radio.started ? radio.connection.title : String(localized: "Desconectado"))
                            .font(.caption.weight(.bold)).lineLimit(1).fixedSize()
                    }
                }
                .toggleStyle(.switch)
                .tint(RadioPalette.green)
                .fixedSize()
                .accessibilityLabel(Text(radio.started ? "Radio conectada" : "Radio desconectada"))
            }
        }
    }

    private func roundButton(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .bold))
                .frame(width: 38, height: 38)
                .background(RadioPalette.slate, in: Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text(label))
    }

    private func pill(_ symbol: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.caption.weight(.bold))
            Text(text).font(.caption.weight(.bold)).lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 10).frame(height: 30)
        .background(color.opacity(0.16), in: Capsule())
    }
}

// MARK: - Quién habla

struct SpeakerIndicator: View {
    @ObservedObject var radio: WalkieTalkieStore
    @State private var wave = false

    var body: some View {
        let me = radio.ptt == .transmitting
        let speaker = me ? radio.drivers.first(where: \.isMe) : radio.speaker
        HStack(spacing: 12) {
            if let speaker {
                DriverAvatarView(avatar: speaker.avatar, size: 30)
                    .frame(width: 38, height: 38)
                    .background(RadioPalette.card, in: Circle())
                    .overlay(Circle().strokeBorder(me ? RadioPalette.red : RadioPalette.green, lineWidth: 2.5))
                Text(me ? String(localized: "Estás transmitiendo") : String(localized: "\(speaker.alias) está hablando"))
                    .font(.headline).lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 3) {
                    ForEach(0..<5, id: \.self) { i in
                        Capsule().fill(me ? RadioPalette.red : RadioPalette.green)
                            .frame(width: 4, height: wave ? CGFloat([18, 26, 12, 22, 16][i]) : 6)
                            .animation(.easeInOut(duration: 0.4).repeatForever().delay(Double(i) * 0.08), value: wave)
                    }
                }
                .frame(height: 26)
            } else {
                Image(systemName: "dot.radiowaves.left.and.right").foregroundStyle(RadioPalette.muted)
                Text("Sala libre · nadie está hablando").font(.subheadline.weight(.semibold)).foregroundStyle(RadioPalette.muted)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 52)
        .background((speaker == nil ? RadioPalette.slate : (me ? RadioPalette.red : RadioPalette.green).opacity(0.18)),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .onAppear { wave = true }
        .accessibilityElement(children: .combine)
        .animation(.easeInOut(duration: 0.25), value: radio.speakerId)
    }
}

// MARK: - Reportes recientes

struct RecentReportsList: View {
    @ObservedObject var radio: WalkieTalkieStore
    let open: (VoiceReport) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Reportes recientes").font(.headline)
                Spacer()
                Text(radio.city.name).font(.caption.weight(.semibold)).foregroundStyle(RadioPalette.muted)
            }
            if radio.visibleReports.isEmpty {
                Text("Aún no hay reportes en esta sala.").font(.subheadline).foregroundStyle(RadioPalette.muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(RadioPalette.slate, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 8) {
                        ForEach(radio.visibleReports) { report in
                            Button { open(report) } label: { row(report) }
                                .buttonStyle(PressableStyle())
                        }
                    }
                }
            }
        }
    }

    private func row(_ report: VoiceReport) -> some View {
        HStack(spacing: 12) {
            Image(report.category.imageName).resizable().scaledToFit().frame(width: 36, height: 36)
                .frame(width: 46, height: 46)
                .background(report.category.color.opacity(0.18), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(report.category.title).font(.subheadline.weight(.bold))
                    if report.verification != .unverified {
                        Image(systemName: "checkmark.seal.fill").font(.caption).foregroundStyle(RadioPalette.green)
                    }
                }
                Text(report.transcript ?? String(localized: "Mensaje de voz de \(Int(report.duration)) s"))
                    .font(.caption).foregroundStyle(RadioPalette.muted).lineLimit(1)
                Text(meta(report)).font(.caption2.weight(.semibold)).foregroundStyle(RadioPalette.muted)
            }
            Spacer(minLength: 0)
            if report.localAudio != nil {
                Image(systemName: "play.circle.fill").foregroundStyle(RadioPalette.green)
                    .accessibilityLabel(Text("Puedes escuchar tu mensaje"))
            }
            Image(systemName: report.coordinate == nil ? "location.slash" : "mappin.circle.fill")
                .foregroundStyle(report.coordinate == nil ? RadioPalette.muted : report.category.color)
        }
        .padding(10)
        .background(RadioPalette.slate, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .foregroundStyle(.white)
    }

    private func meta(_ report: VoiceReport) -> String {
        var parts = [report.alias, report.date.radioAgo]
        if let c = report.coordinate, let meters = NavigationEngine.shared.distance(to: c) {
            parts.append(MapStore.shared.unit.short(meters))
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Mapa expandido

struct ExpandedRadioMap: View {
    @ObservedObject var radio: WalkieTalkieStore
    @Binding var position: MapCameraPosition
    @Binding var selected: VoiceReport?
    let collapse: () -> Void
    @State private var drag: CGFloat = 0

    var body: some View {
        ZStack(alignment: .top) {
            RadioMap(radio: radio, expanded: true, selected: $selected, position: $position)
                .ignoresSafeArea()
            VStack(spacing: 10) {
                Capsule().fill(.white.opacity(0.75)).frame(width: 44, height: 5).padding(.top, 6)
                HStack(spacing: 10) {
                    Button(action: collapse) {
                        Label("Volver a radio", systemImage: "chevron.down")
                            .font(.subheadline.weight(.bold))
                            .padding(.horizontal, 14).frame(height: 40)
                            .background(RadioPalette.graphite.opacity(0.92), in: Capsule())
                    }
                    .buttonStyle(PressableStyle())
                    Spacer()
                    Label(radio.channelName, systemImage: radio.room == nil ? "building.2.fill" : "lock.fill")
                        .font(.headline).lineLimit(1)
                        .padding(.horizontal, 14).frame(height: 40)
                        .background(RadioPalette.graphite.opacity(0.92), in: Capsule())
                }
                .padding(.horizontal, 16)
                MapFilters(radio: radio)
            }
            .padding(.bottom, 12)
            .background(LinearGradient(colors: [RadioPalette.graphite.opacity(0.85), .clear], startPoint: .top, endPoint: .bottom))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 15).onEnded { value in
                if value.translation.height > 50 { collapse() }
            })

            VStack {
                Spacer()
                HStack(alignment: .bottom) {
                    Button(action: centerOnMe) {
                        Image(systemName: "location.fill")
                            .font(.system(size: 18, weight: .bold))
                            .frame(width: 52, height: 52)
                            .background(RadioPalette.graphite.opacity(0.92), in: Circle())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(Text("Centrar en mi ubicación"))
                    Spacer()
                    // Se puede hablar sin salir del mapa: es la misma sesión.
                    PushToTalkButton(radio: radio, size: 84)
                        .frame(width: 220)
                    Spacer()
                    if radio.room != nil {
                        Button(action: fitFleet) {
                            Image(systemName: "person.3.fill")
                                .font(.system(size: 17, weight: .bold))
                                .frame(width: 52, height: 52)
                                .background(RadioPalette.graphite.opacity(0.92), in: Circle())
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityLabel(Text("Ver toda la flota"))
                    } else {
                        Color.clear.frame(width: 52, height: 52)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .background(LinearGradient(colors: [.clear, RadioPalette.graphite.opacity(0.9)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            }
        }
        .background(RadioPalette.graphite)
    }

    private func centerOnMe() {
        guard let here = NavigationEngine.shared.location?.coordinate else { return }
        withAnimation(.easeInOut(duration: 0.5)) {
            position = .region(MKCoordinateRegion(center: here, span: .init(latitudeDelta: 0.03, longitudeDelta: 0.03)))
        }
    }

    /// Encuadra a todos los miembros de la sala (y a mí), donde estén en el país.
    private func fitFleet() {
        var points = RadioRoomsStore.shared.others(in: radio.room).compactMap(\.coordinate)
        if let here = NavigationEngine.shared.location?.coordinate { points.append(here) }
        guard let region = RadioRoomsStore.region(fitting: points) else { return }
        withAnimation(.easeInOut(duration: 0.6)) { position = .region(region) }
    }
}

// MARK: - Tarjeta en el inicio

/// Tarjeta de SOS en el inicio: pedir ayuda a la comunidad sin abrir el mapa.
struct SOSCard: View {
    @ObservedObject private var cloud = LetsGoCloud.shared

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: HomeIcon.size * 0.225, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: "#FF6B5E"), Color(hex: "#FF3B30"), Color(hex: "#C1271D")],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "sos").font(.system(size: HomeIcon.size * 0.34, weight: .black)).foregroundStyle(.white)
            }
            .frame(width: HomeIcon.size, height: HomeIcon.size)
            .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            VStack(alignment: .leading, spacing: 3) {
                Text(cloud.sosActive ? "SOS activo" : "Ayuda SOS").font(.headline).foregroundStyle(.primary)
                Text(cloud.sosActive ? "La comunidad te ve en el mapa · toca para administrar"
                                     : "Pide ayuda a los conductores cercanos en tiempo real")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct WalkieTalkieCard: View {
    var body: some View {
        HStack(spacing: 14) {
            Image("radio-walkie").resizable().scaledToFit()
                .padding(8)
                .frame(width: HomeIcon.size, height: HomeIcon.size)
                .background(LinearGradient(colors: [Color(hex: "#3FE0A0"), RadioPalette.green, Color(hex: "#0F7A4F")], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: HomeIcon.size * 0.225, style: .continuous))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Radio de conductores").font(.headline).foregroundStyle(.primary)
                    Text("NUEVO").font(.caption2.weight(.heavy)).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RadioPalette.green, in: Capsule())
                }
                Text("Habla con conductores de tu ciudad, como un walkie-talkie").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(14)
        .background(.background, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

// MARK: - Barra de radio en Let's Go Maps

/// Con la radio abierta, el mapa muestra quién habla y un botón para hablar sin salir de la navegación.
struct RadioMapBar: View {
    @ObservedObject var radio: WalkieTalkieStore
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: open) {
                HStack(spacing: 8) {
                    Image("radio-walkie").resizable().scaledToFit()
                        .padding(3)
                        .frame(width: 34, height: 34)
                        .background(RadioPalette.green.gradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Radio · \(radio.city.name)").font(.subheadline.weight(.bold)).lineLimit(1)
                        Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityHint(Text("Abre el Radioteléfono"))
            Spacer(minLength: 4)
            PushToTalkButton(radio: radio, size: 46, compact: true)
        }
        .foregroundStyle(Color.primary)
        .padding(.leading, 10)
        .padding(.trailing, 2)
        .frame(height: 60)
        .liquidGlass(in: Capsule())
    }

    private var status: String {
        switch radio.ptt {
        case .transmitting: String(localized: "Estás transmitiendo")
        case .busy, .queued: radio.speaker.map { String(localized: "\($0.alias) está hablando") } ?? String(localized: "Sala ocupada")
        case .connecting: String(localized: "Conectando…")
        case .error: String(localized: "Sin conexión")
        default: String(localized: "\(radio.visibleDrivers.count) conectados · mantén para hablar")
        }
    }
}

/// Radio sobre el mapa (conectada): micrófono grande con «Mantén para hablar» y, aparte, «Ver sala».
struct RadioMicButton: View {
    @ObservedObject var radio: WalkieTalkieStore
    let open: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            PushToTalkButton(radio: radio, size: 54, compact: true)
            Text(hint)
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(radio.ptt == .transmitting ? Color.white : Color.primary)
                .lineLimit(1)
                .padding(.horizontal, 8).frame(height: 22)
                .background(radio.ptt == .transmitting ? AnyShapeStyle(RadioPalette.red) : AnyShapeStyle(.regularMaterial), in: Capsule())
                .accessibilityHidden(true)
            Button(action: open) {
                Label("Ver sala", systemImage: "person.3.fill")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(RadioPalette.green)
                    .padding(.horizontal, 8).frame(height: 24)
                    .background(.regularMaterial, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Abrir la sala de la Radio de conductores"))
        }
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
