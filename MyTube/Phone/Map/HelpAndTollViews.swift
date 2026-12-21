import MapKit
import SwiftUI

// MARK: - Ayuda en la vía

/// Marcador SOS con pulso para que se vea de lejos.
struct HelpMarker: View {
    let pin: MapPin
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var color: Color { Color(hex: pin.urgent == true ? "#FF3B30" : "#FF9F0A") }

    /// "No prende", "Grúa pedida" o "Grúa en camino".
    private var label: String {
        guard let service = pin.service else { return IncidentKind.help.subtypeTitle(pin.subtype) ?? IncidentKind.help.title }
        return pin.providerId != nil ? String(localized: "\(service.title) en camino") : String(localized: "Pide \(service.title.lowercased())")
    }

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                Circle().fill(color.opacity(0.35))
                    .frame(width: 58, height: 58)
                    .scaleEffect(pulse ? 1.5 : 0.85)
                    .opacity(pulse ? 0 : 0.9)
                Circle().fill(.white)
                    .frame(width: 50, height: 50)
                    .overlay(Circle().strokeBorder(color, lineWidth: 4))
                HelpIcon(subtype: pin.subtype, size: 34)
            }
            .overlay(alignment: .topLeading) { HelpIcon(size: 22).offset(x: -4, y: -4) }
            .overlay(alignment: .bottomTrailing) { Text(pin.authorAvatar).font(.system(size: 18)).offset(x: 6, y: 4) }
            // Servicio pedido (grúa, ambulancia…): insignia arriba a la derecha.
            .overlay(alignment: .topTrailing) {
                if let service = pin.service {
                    Image(service.imageName).resizable().scaledToFit()
                        .frame(width: 24, height: 24)
                        .padding(3)
                        .background(Circle().fill(.white))
                        .overlay(Circle().strokeBorder(color, lineWidth: 2))
                        .offset(x: 8, y: -6)
                }
            }
            Text(label)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(pin.providerId != nil ? Color(hex: "#1E9E4A") : color, in: Capsule())
        }
        .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: pin.urgent == true ? 0.9 : 1.5).repeatForever(autoreverses: false)) { pulse = true }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(pin.authorName) necesita ayuda"))
    }
}

/// Pedir ayuda: qué pasó, si es urgente y una nota. Se fija en el mapa por 3 horas.
struct HelpRequestSheet: View {
    let show: (String) -> Void
    /// Servicio pedido por voz ("pide una grúa"): llega ya elegido.
    var preselectedService: HelpService? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var subtype: String?
    @State private var urgent = true
    @State private var note = ""
    @State private var service: HelpService?
    /// El conductor eligió el servicio a mano: ya no se cambia con la sugerencia.
    @State private var serviceChosen = false
    @State private var sending = false
    @State private var errorText: String?

    var body: some View {
        Form {
            HelpNeedsSections(subtype: $subtype, service: $service, serviceChosen: $serviceChosen) { id in
                if id == "medical" || id == "accident" { urgent = true }
            }
            Section {
                Toggle("Es urgente", isOn: $urgent)
                TextField("Nota (opcional): color del carro, kilómetro…", text: $note, axis: .vertical)
                    .lineLimit(1...3)
                    .onChange(of: note) { _, value in if value.count > 140 { note = String(value.prefix(140)) } }
            } footer: {
                Text("Tu ubicación actual se marca en el mapa por 3 horas. Los conductores cercanos con el mapa abierto la ven y pueden escribirte. Se retira al iniciar un viaje nuevo.")
            }
            Section {
                Button(action: send) {
                    HStack {
                        Spacer()
                        if sending { ProgressView().tint(.white) } else { Label("Pedir ayuda", systemImage: "sos") }
                        Spacer()
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.vertical, 6)
                }
                .listRowBackground(Color(hex: "#FF3B30").opacity(subtype == nil || sending ? 0.45 : 1))
                .disabled(subtype == nil || sending)
                if let errorText { Text(errorText).font(.footnote).foregroundStyle(.primary) }
            }
            EmergencyCallSection()
        }
        .navigationTitle("Necesito ayuda")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // Servicio pedido por voz ("pide una grúa"): llega ya elegido.
            if let pre = preselectedService ?? MapAssistant.shared.requestedService {
                service = pre
                serviceChosen = true
            }
            MapAssistant.shared.requestedService = nil
        }
    }

    private func send() {
        guard let subtype else { return }
        guard let location = NavigationEngine.shared.location else {
            errorText = String(localized: "Aún no tengo tu ubicación. Inténtalo en unos segundos.")
            return
        }
        sending = true
        errorText = nil
        let service = service
        Task {
            do {
                try await LetsGoCloud.shared.publishHelp(subtype: subtype, urgent: urgent, note: note, service: service, at: location.coordinate)
                if service != nil { LetsGoCloud.shared.requestServiceNotifications() }
                show(service.map { String(localized: "Pediste \($0.title.lowercased()). Te avisamos cuando alguien la tome.") }
                     ?? String(localized: "Tu solicitud de ayuda está en el mapa"))
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
            sending = false
        }
    }
}

/// «¿Qué te pasó?» y «¿Necesitas un servicio?»: la misma elección en Ayuda en la vía y en el SOS, para que
/// los proveedores (grúa, ambulancia, policía, talleres) reciban igual cualquier pedido de ayuda.
struct HelpNeedsSections: View {
    @Binding var subtype: String?
    @Binding var service: HelpService?
    @Binding var serviceChosen: Bool
    /// Se llama al elegir qué pasó (p. ej. para marcar urgente).
    var onPickSubtype: (String) -> Void = { _ in }

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 10)]

    var body: some View {
        Section {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(IncidentKind.help.subtypes, id: \.id) { option in optionButton(option.id, option.title) }
            }
            .padding(.vertical, 6)
        } header: {
            Text("¿Qué te pasó?")
        }
        Section {
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(HelpService.allCases) { option in serviceButton(option) }
                serviceButton(nil)
            }
            .padding(.vertical, 6)
        } header: {
            Text("¿Necesitas un servicio?")
        } footer: {
            Text("Los proveedores de ese servicio cerca de ti ven tu solicitud. Cuando uno la toma, ves quién es, su placa, su teléfono y cómo se acerca.")
        }
        if service?.isEmergency == true {
            EmergencyFirstSection(service: service ?? .ambulance)
        }
    }

    /// Un servicio, o «Ninguno» (nil).
    private func serviceButton(_ option: HelpService?) -> some View {
        let selected = service == option
        return Button {
            service = option
            serviceChosen = true
        } label: {
            HStack(spacing: 8) {
                if let option {
                    Image(option.imageName).resizable().scaledToFit().frame(width: 32, height: 32)
                } else {
                    Image(systemName: "xmark.circle").font(.title2).frame(width: 32, height: 32)
                }
                Text(option?.title ?? String(localized: "Ninguno"))
            }
            .font(.subheadline.weight(.semibold))
            .lineLimit(2)
            .minimumScaleFactor(0.8)
            .foregroundStyle(selected ? Color.white : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(selected ? Color(hex: "#1A5CFF") : Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.borderless)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func optionButton(_ id: String, _ title: String) -> some View {
        let selected = subtype == id
        return Button {
            subtype = id
            onPickSubtype(id)
            // Sugerencia de servicio según lo que pasó (si no lo eligió a mano).
            if !serviceChosen { service = HelpService.suggested(for: id, vehicle: MapStore.shared.profile.vehicle) }
        } label: {
            HStack(spacing: 8) {
                HelpIcon(subtype: id, size: 32)
                Text(title)
            }
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .foregroundStyle(selected ? Color.white : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(selected ? Color(hex: "#FF3B30") : Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.borderless)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Ambulancia o policía: primero la línea de emergencias, la alerta a proveedores cercanos va además.
private struct EmergencyFirstSection: View {
    let service: HelpService
    private var number: String { Locale.current.region?.identifier == "CO" ? "123" : "112" }

    var body: some View {
        Section {
            if let url = URL(string: "tel://\(number)") {
                Link(destination: url) {
                    HStack {
                        Spacer()
                        Label("Llamar al \(number) ahora", systemImage: "phone.fill")
                        Spacer()
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .padding(.vertical, 6)
                }
                .listRowBackground(Color(hex: "#FF3B30"))
            }
        } footer: {
            Text("Para \(service.title.lowercased()), llama primero a la línea de emergencias. Let's Go además avisa a quienes estén cerca y registrados como \(service.title.lowercased()), pero no reemplaza al \(number).")
        }
    }
}

/// La app no reemplaza a los servicios de emergencia.
private struct EmergencyCallSection: View {
    private var number: String { Locale.current.region?.identifier == "CO" ? "123" : "112" }

    var body: some View {
        Section {
            if let url = URL(string: "tel://\(number)") {
                Link(destination: url) { Label("Llamar a emergencias (\(number))", systemImage: "phone.fill") }
            }
        } footer: {
            Text("Si hay heridos o peligro, llama primero a emergencias. Otros conductores podrían no ver tu solicitud.")
        }
    }
}

/// Conversación de una solicitud de ayuda, un mensaje o una nota de voz: se responde con texto o voz.
struct HelpChatSheet: View {
    let pin: MapPin
    @ObservedObject var recorder: AudioNoteRecorder
    let show: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var cloud = LetsGoCloud.shared
    @ObservedObject private var store = MapStore.shared
    @State private var text = ""
    @State private var sending = false
    @State private var errorText: String?
    @State private var confirmClose = false

    private var isMine: Bool { pin.authorId == cloud.userId }
    private var isHelp: Bool { pin.incident == .help }
    private var messages: [HelpMessage] { (cloud.helpMessages[pin.id] ?? []).filter { !store.blockedDrivers.contains($0.authorId) } }

    private var quickReplies: [String] {
        if !isHelp { return [String(localized: "¡Gracias!"), String(localized: "Entendido"), String(localized: "Voy para allá"), String(localized: "¿Dónde exactamente?")] }
        return isMine ? [String(localized: "¿Cuánto tardas?"), String(localized: "Estoy a la derecha"), String(localized: "¡Gracias!")]
               : [String(localized: "Voy en camino"), String(localized: "Tengo cables"), String(localized: "Tengo repuesto"), String(localized: "¿Qué necesitas?")]
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        if messages.isEmpty {
                            Text(isHelp ? "Aún no hay mensajes. Los conductores cercanos pueden leer este chat." : "Sé el primero en responder. Los conductores cercanos pueden leer las respuestas.")
                                .font(.footnote).foregroundStyle(Color.secondary).multilineTextAlignment(.center).padding(.top, 24)
                        }
                        ForEach(messages) { message in bubble(message).id(message.id) }
                    }
                    .padding(14)
                }
                .onChange(of: messages.last?.id) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id, anchor: .bottom) } }
                }
            }
            composer
        }
        .navigationTitle(screenTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button("Cerrar") { dismiss() } }
            if !isMine {
                ToolbarItem(placement: .primaryAction) { moreMenu }
            }
        }
        .confirmationDialog(isHelp ? "¿Cerrar tu solicitud de ayuda?" : "¿Eliminar tu publicación?", isPresented: $confirmClose, titleVisibility: .visible) {
            Button(isHelp ? "Ya me ayudaron" : "Eliminar", role: .destructive) {
                Task { await cloud.deletePin(pin) }
                dismiss()
            }
        } message: {
            Text("Se quitará del mapa junto con sus respuestas.")
        }
        .task {
            cloud.watchedHelp = pin.id
            cloud.lastThread = pin.id
            await cloud.loadHelpMessages(pin.id)
        }
        .onDisappear { cloud.watchedHelp = nil }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                headerIcon
                VStack(alignment: .leading, spacing: 2) {
                    Text(headerTitle).font(.headline)
                    if pin.kind == .incident, !isHelp {
                        Text("\(DriverAvatar.emoji(pin.authorAvatar)) \(pin.authorName)\(starsSuffix(pin.authorId))").font(.caption).foregroundStyle(Color.secondary)
                    }
                    if isHelp, let body = pin.body { Text(body).font(.subheadline) }
                    if !isMine, let distance = NavigationEngine.shared.distance(to: pin.coordinate) {
                        Text("A \(store.unit.short(distance)) · quedan \(pin.minutesLeft) min").font(.caption).foregroundStyle(Color.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            if pin.kind == .audio {
                Button { Task { await CommunityAnnouncer.shared.play(pin) } } label: {
                    Label("Escuchar nota de voz", systemImage: "play.circle.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: "#BF5AF2"))
            }
            if !isMine, pin.kind == .incident, !isHelp {
                HStack(spacing: 10) {
                    Button { Task { await cloud.vote(pin, stillThere: true); show(String(localized: "¡Gracias por confirmar!")) } } label: {
                        Label("Sigue ahí", systemImage: "hand.thumbsup.fill").frame(maxWidth: .infinity)
                    }
                    Button { Task { await cloud.vote(pin, stillThere: false); show(String(localized: "¡Gracias! Lo quitaremos si otros lo confirman")) } } label: {
                        Label("Ya no está", systemImage: "hand.thumbsdown.fill").frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(.bordered)
            }
            if isMine, isHelp, !helpers.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Envía una estrella a quien te ayudó").font(.caption.weight(.semibold)).foregroundStyle(Color.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(helpers, id: \.authorId) { helper in starButton(helper.authorId, helper.authorName) }
                        }
                    }
                }
            }
            if isHelp, current.service != nil { serviceSection }
            if isMine {
                Button { confirmClose = true } label: {
                    Label(isHelp ? "Ya me ayudaron" : "Eliminar mi publicación", systemImage: isHelp ? "checkmark.circle.fill" : "trash").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(isHelp ? .green : .red)
            } else if isHelp, !takenByMe {
                Button(action: goHelp) {
                    Label("Ir a ayudar", systemImage: "car.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .background(.regularMaterial)
    }

    /// La solicitud como está ahora (se asigna o se libera mientras el chat está abierto).
    private var current: MapPin { cloud.pins.first { $0.id == pin.id } ?? pin }
    private var takenByMe: Bool { current.providerId != nil && current.providerId == cloud.userId }

    /// Servicio pedido: quién va en camino (para quien pidió) o tomarlo (para el proveedor).
    @ViewBuilder
    private var serviceSection: some View {
        let service = current.service ?? .tow
        if isMine {
            if let provider = cloud.myHelpProvider {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Image(service.imageName).resizable().scaledToFit().frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(service.title) en camino").font(.subheadline.weight(.bold))
                            Text([provider.name, provider.plate].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(Color.secondary)
                            if let at = provider.coordinate {
                                let meters = CLLocation(latitude: at.latitude, longitude: at.longitude)
                                    .distance(from: CLLocation(latitude: pin.latitude, longitude: pin.longitude))
                                Text("A \(store.unit.short(meters)) de ti").font(.caption.weight(.semibold))
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 10) {
                        if let url = URL(string: "tel://\(provider.phone.filter { $0.isNumber || $0 == "+" })") {
                            Link(destination: url) { Label("Llamar", systemImage: "phone.fill").frame(maxWidth: .infinity) }
                                .buttonStyle(.borderedProminent).tint(Color(hex: "#1E9E4A"))
                        }
                        Button(role: .destructive) {
                            Task {
                                try? await cloud.releaseService(current)
                                show(String(localized: "Rechazaste a \(provider.name). Tu solicitud queda libre para otro proveedor."))
                            }
                        } label: { Label("Rechazar", systemImage: "xmark").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                    }
                    Text("Teléfono: \(provider.phone)").font(.caption).foregroundStyle(Color.secondary).textSelection(.enabled)
                }
                .padding(10)
                .background(Color(hex: "#1E9E4A").opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                Label("Buscando \(service.title.lowercased()) cerca de ti…", systemImage: "antenna.radiowaves.left.and.right")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.secondary)
            }
        } else if takenByMe {
            VStack(spacing: 8) {
                Label("Tomaste este servicio. Quien pidió ayuda te ve acercarte.", systemImage: "checkmark.seal.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color(hex: "#1E9E4A"))
                HStack(spacing: 10) {
                    Button(action: goHelp) { Label("Ir al sitio", systemImage: "car.fill").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                    Button(role: .destructive) {
                        Task {
                            try? await cloud.releaseService(current)
                            show(String(localized: "Soltaste el servicio. Queda libre para otro proveedor."))
                        }
                    } label: { Label("Soltar", systemImage: "arrow.uturn.backward").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                }
            }
        } else if current.providerId != nil {
            Label("Otro proveedor ya tomó este servicio.", systemImage: "checkmark.circle")
                .font(.subheadline).foregroundStyle(Color.secondary)
        } else if cloud.attends(current) {
            Button {
                Task {
                    do {
                        if try await cloud.takeService(current) {
                            show(String(localized: "Tomaste el servicio. Te llevo al sitio."))
                            goHelp()
                        } else {
                            show(String(localized: "Otro proveedor lo tomó primero."))
                        }
                    } catch {
                        errorText = error.localizedDescription
                    }
                }
            } label: {
                Label("Tomar el servicio de \(service.title.lowercased())", systemImage: "hand.raised.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color(hex: "#1A5CFF"))
        }
    }

    private func starsSuffix(_ driver: UUID) -> String {
        guard let stars = cloud.driverStars[driver], stars > 0 else { return "" }
        return " · ⭐ \(stars)"
    }

    /// Quienes respondieron en la ayuda (sin repetir).
    private var helpers: [HelpMessage] {
        var seen = Set<UUID>()
        return messages.filter { $0.authorId != cloud.userId && seen.insert($0.authorId).inserted }
    }

    private func starButton(_ driver: UUID, _ name: String) -> some View {
        let given = cloud.givenStars.contains(LetsGoCloud.starKey(driver, pin.id))
        return Button {
            Task {
                do {
                    try await cloud.giveStar(to: driver, for: pin.id)
                    show(String(localized: "Estrella enviada a \(name)"))
                } catch {
                    errorText = error.localizedDescription
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image("report-star").resizable().scaledToFit().frame(width: 22, height: 22)
                Text(name).lineLimit(1)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Color(hex: "#FFD60A").opacity(given ? 0.5 : 0.2), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(given)
    }

    private var screenTitle: String {
        if isHelp { return isMine ? String(localized: "Mi solicitud de ayuda") : String(localized: "\(pin.authorName) necesita ayuda") }
        if pin.kind == .incident { return pin.incident?.title ?? String(localized: "Reporte") }
        return pin.kind == .audio ? String(localized: "Nota de voz") : String(localized: "Mensaje")
    }

    private var headerTitle: String {
        if isHelp {
            let what = IncidentKind.help.subtypeTitle(pin.subtype) ?? IncidentKind.help.title
            return pin.urgent == true ? what + " · " + String(localized: "urgente") : what
        }
        if pin.kind == .incident, let incident = pin.incident {
            return [incident.title, incident.subtypeTitle(pin.subtype)].compactMap { $0 }.joined(separator: " · ")
        }
        if let body = pin.body { return body }
        return "\(DriverAvatar.emoji(pin.authorAvatar)) \(pin.authorName)"
    }

    @ViewBuilder
    private var headerIcon: some View {
        if isHelp {
            HelpIcon(subtype: pin.subtype, size: 48)
        } else {
            if pin.kind == .incident, let incident = pin.incident {
                ReportIcon(kind: incident, subtype: pin.subtype, size: 48)
            } else {
                DriverAvatarView(avatar: pin.authorAvatar, size: 48)
            }
        }
    }

    private func goHelp() {
        let place = SavedPlace(name: String(localized: "Ayuda a \(pin.authorName)"), address: "", coordinate: pin.coordinate)
        dismiss()
        Task {
            try? await cloud.sendHelpMessage(String(localized: "Voy en camino"), to: pin.id)
            if NavigationEngine.shared.routeTarget != nil {
                await NavigationEngine.shared.addStop(place)
            } else {
                await NavigationEngine.shared.navigate(to: place)
            }
        }
    }

    private var moreMenu: some View {
        Menu {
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
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel(Text("Más opciones"))
    }

    private func bubble(_ message: HelpMessage) -> some View {
        let mine = message.authorId == cloud.userId
        return HStack {
            if mine { Spacer(minLength: 50) }
            VStack(alignment: .leading, spacing: 2) {
                if !mine { Text("\(DriverAvatar.emoji(message.authorAvatar)) \(message.authorName)\(starsSuffix(message.authorId))").font(.caption.weight(.semibold)).foregroundStyle(Color.secondary) }
                if let body = message.body { Text(body).foregroundStyle(mine ? Color.white : Color.primary) }
                if message.audioPath != nil {
                    Button { Task { await CommunityAnnouncer.shared.play(message) } } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.circle.fill").font(.system(size: 30))
                            Image(systemName: "waveform").font(.title3)
                            Text("Nota de voz").font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(mine ? Color.white : Color(hex: "#BF5AF2"))
                        .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                }
                Text(message.createdAt, style: .time).font(.caption2).foregroundStyle(mine ? Color.white.opacity(0.7) : Color.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(mine ? Color(hex: "#0A84FF") : Color.secondary.opacity(0.18), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .contextMenu {
                if !mine {
                    if isMine, isHelp, !cloud.givenStars.contains(LetsGoCloud.starKey(message.authorId, pin.id)) {
                        Button {
                            Task { try? await cloud.giveStar(to: message.authorId, for: pin.id) }
                        } label: { Label("Dar estrella a \(message.authorName)", systemImage: "star.fill") }
                    }
                    Button("Reportar mensaje", role: .destructive) {
                        Task { await cloud.reportHelpMessage(message) }
                    }
                    Button("Bloquear a \(message.authorName)", role: .destructive) { store.block(message.authorId) }
                }
            }
            if !mine { Spacer(minLength: 50) }
        }
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if let errorText { Text(errorText).font(.footnote).foregroundStyle(.primary) }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(quickReplies, id: \.self) { reply in
                        Button(reply) { send(reply) }.buttonStyle(.bordered).controlSize(.small)
                    }
                }
            }
            HStack(spacing: 10) {
                TextField("Mensaje", text: $text, axis: .vertical)
                    .lineLimit(1...3)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .onChange(of: text) { _, value in if value.count > 280 { text = String(value.prefix(280)) } }
                Button { send(text) } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 32)) }
                    .disabled(sending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityLabel(Text("Enviar"))
            }
            HStack(spacing: 10) {
                VoiceNoteButton(recorder: recorder) { file in sendAudio(file) }
                    .frame(width: 64, height: 64)
                    .background(Color(hex: "#BF5AF2").opacity(0.18), in: Circle())
                    .disabled(sending)
                Text(recorder.isRecording ? "Suelta para enviar" : "Mantén presionado para responder con voz")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.primary)
                Spacer(minLength: 0)
                if sending { ProgressView() }
            }
        }
        .padding(12)
        .background(.regularMaterial)
    }

    private func sendAudio(_ file: URL?) {
        guard !sending else { return }
        guard let file else {
            errorText = String(localized: "La nota fue muy corta. Mantén presionado mientras hablas.")
            return
        }
        sending = true
        errorText = nil
        Task {
            do {
                try await cloud.sendAudioReply(file, to: pin.id)
            } catch {
                errorText = error.localizedDescription
            }
            sending = false
        }
    }

    private func send(_ body: String) {
        guard !sending else { return }
        sending = true
        errorText = nil
        Task {
            do {
                try await cloud.sendHelpMessage(body, to: pin.id)
                if body == text { text = "" }
            } catch {
                errorText = error.localizedDescription
            }
            sending = false
        }
    }
}

// MARK: - Peajes y tramos

struct TollMarker: View {
    let item: RouteToll

    var body: some View {
        VStack(spacing: 1) {
            Image(systemName: "road.lanes")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Color(hex: "#0A84FF"), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white, lineWidth: 2))
            if let price = item.price {
                Text(TollBook.format(price))
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 5)
                    .background(.white, in: Capsule())
            }
        }
        .shadow(radius: 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("Peaje \(item.toll.name)"))
    }
}

/// Peajes y paradas de la ruta, con el color de cada tramo.
struct RouteStrip: View {
    @ObservedObject var engine: NavigationEngine
    let showTolls: () -> Void

    private var total: Int { engine.tolls.compactMap(\.price).reduce(0, +) }

    var body: some View {
        if !engine.legs.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    LiveShareChip(engine: engine)
                    if let place = engine.destination {
                        ShareMenu(engine: engine, place: place) {
                            Label("Compartir", systemImage: "square.and.arrow.up")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.primary)
                                .padding(.horizontal, 14)
                                .frame(height: 38)
                                .liquidGlass(in: Capsule())
                        }
                        Button { Task { await engine.cancelRoute() } } label: {
                            Label("Quitar ruta", systemImage: "xmark")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.primary)
                                .padding(.horizontal, 14)
                                .frame(height: 38)
                                .liquidGlass(in: Capsule())
                        }
                    }
                    Button { Task { await openOptions() } } label: {
                        Label("Rutas", systemImage: "arrow.triangle.branch")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.primary)
                            .padding(.horizontal, 14)
                            .frame(height: 38)
                            .liquidGlass(in: Capsule())
                    }
                    if !engine.tolls.isEmpty || engine.hasUnknownTolls {
                        Button(action: showTolls) { tollLabel }
                    }
                    if engine.legs.count > 1 {
                        ForEach(Array(engine.legs.enumerated()), id: \.element.id) { index, leg in legChip(index, leg) }
                    }
                }
                .padding(.horizontal, 2)
            }
        }
    }

    private func openOptions() async {
        if engine.routeOptions.isEmpty { await engine.loadOptions() } else { engine.showsOptions = true }
    }

    private var tollLabel: some View {
        HStack(spacing: 6) {
            Image(systemName: "road.lanes").foregroundStyle(Color(hex: "#0A84FF"))
            if engine.tolls.isEmpty {
                Text("Con peajes")
            } else {
                Text(engine.tolls.count == 1 ? String(localized: "1 peaje") : String(localized: "\(engine.tolls.count) peajes"))
                if total > 0 { Text(TollBook.format(total)).fontWeight(.heavy) }
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 14)
        .frame(height: 38)
        .liquidGlass(in: Capsule())
    }

    private func legChip(_ index: Int, _ leg: RouteLeg) -> some View {
        HStack(spacing: 6) {
            Circle().fill(Color(hex: leg.colorHex)).frame(width: 12, height: 12)
            Text("\(index + 1). \(leg.place.name)").lineLimit(1)
            if index < engine.legs.count - 1 {
                Button { Task { await engine.removeStop(leg.place.id) } } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.secondary)
                }
                .accessibilityLabel(Text("Quitar parada"))
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 12)
        .frame(maxWidth: 220)
        .frame(height: 38)
        .liquidGlass(in: Capsule())
    }
}

struct TollsSheet: View {
    @ObservedObject private var engine = NavigationEngine.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                if engine.tolls.isEmpty {
                    Text("La ruta tiene peajes, pero no conocemos su tarifa.").foregroundStyle(Color.secondary)
                }
                ForEach(engine.tolls) { item in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.toll.name).font(.headline)
                            Text(item.toll.date.isEmpty ? String(localized: "Tarifa \(item.toll.source), sin fecha") : String(localized: "Tarifa \(item.toll.source) del \(item.toll.date)"))
                                .font(.caption).foregroundStyle(Color.secondary)
                        }
                        Spacer()
                        Text(item.price.map { TollBook.format($0) } ?? String(localized: "Sin dato")).font(.headline).monospacedDigit()
                    }
                }
                if engine.tolls.count > 1 {
                    HStack {
                        Text("Total").font(.headline)
                        Spacer()
                        Text(TollBook.format(engine.tolls.compactMap(\.price).reduce(0, +))).font(.title3.weight(.heavy)).monospacedDigit()
                    }
                }
            } footer: {
                Text("Valores de referencia en pesos colombianos según tu vehículo. Pueden cambiar. Fuente: datos.gov.co (INVÍAS, CC BY-SA 4.0, y ANI).")
            }
        }
        .navigationTitle("Peajes de la ruta")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Cerrar") { dismiss() } } }
    }
}
