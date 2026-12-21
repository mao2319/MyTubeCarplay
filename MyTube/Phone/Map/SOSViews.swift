import MapKit
import SwiftUI

/// Marcador de un conductor que pidió ayuda SOS: rojo, pulsante, con el ícono del vehículo.
struct SOSMarker: View {
    let driver: NearbyDriver
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().fill(Color(hex: "#FF3B30").opacity(0.3))
                    .frame(width: 76, height: 76)
                    .scaleEffect(pulse ? 1.35 : 0.8)
                    .opacity(pulse ? 0 : 0.8)
                // Avatar del conductor con aro rojo y distintivo SOS.
                DriverAvatarView(avatar: driver.avatar.isEmpty ? "f:person" : driver.avatar, size: 34)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(.white))
                    .overlay(Circle().strokeBorder(Color(hex: "#FF3B30"), lineWidth: 3))
                    .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "sos").font(.system(size: 8, weight: .black)).foregroundStyle(.white)
                            .padding(4).background(Circle().fill(Color(hex: "#FF3B30")))
                            .offset(x: 6, y: -6)
                    }
            }
            Text(driver.nickname)
                .font(.system(size: 11, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(Color(hex: "#FF3B30"), in: Capsule())
        }
        .onAppear { withAnimation(.easeOut(duration: 1.1).repeatForever(autoreverses: false)) { pulse = true } }
        .accessibilityLabel(Text("SOS de \(driver.nickname)"))
    }
}

/// Halo rojo pulsante que rodea mi propio vehículo mientras mi SOS está activo,
/// para que vea en el mapa que mi reporte está publicado.
struct SOSSelfHalo: View {
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: "#FF3B30").opacity(0.25))
                .frame(width: 120, height: 120)
                .scaleEffect(pulse ? 1.25 : 0.7)
                .opacity(pulse ? 0 : 0.8)
            Circle().strokeBorder(Color(hex: "#FF3B30"), lineWidth: 3)
                .frame(width: 92, height: 92)
        }
        .allowsHitTesting(false)
        .onAppear { withAnimation(.easeOut(duration: 1.1).repeatForever(autoreverses: false)) { pulse = true } }
        .accessibilityHidden(true)
    }
}

/// Pedir o cancelar ayuda SOS en vivo.
struct SOSSheet: View {
    let show: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var cloud = LetsGoCloud.shared
    @ObservedObject private var store = MapStore.shared
    @State private var message = ""
    @State private var sharePlate = true
    @State private var sending = false
    // Igual que «Ayuda en la vía»: qué pasó y qué servicio (los proveedores reciben el pedido).
    @State private var subtype: String?
    @State private var service: HelpService?
    @State private var serviceChosen = false
    @StateObject private var recorder = AudioNoteRecorder()
    /// Manos libres: «solicita ayuda y asistencia de policía», «tuve un accidente, necesito ambulancia».
    @StateObject private var voice = VoiceEngine()
    @State private var heard = ""
    /// Escribiendo el mensaje: el asistente de voz de la hoja se apaga (no se mezclan teclado y voz).
    @State private var voiceOff = false
    @FocusState private var messageFocused: Bool

    var body: some View {
        NavigationStack {
            Group {
                if cloud.sosActive { activeState } else { form }
            }
            .task(id: cloud.sosActive && !voiceOff) { if !cloud.sosActive && !voiceOff { await voiceFlow() } }
            .onChange(of: messageFocused) { _, focused in
                if focused { voiceOff = true; voice.stop() }
            }
            .onDisappear { voice.stop() }
            .navigationTitle("Ayuda SOS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Cerrar") { dismiss() } } }
        }
    }

    private var form: some View {
        List {
            Section {
                Text("Pide ayuda a los conductores cercanos. Verán tu vehículo moverse en tiempo real en el mapa.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } footer: {
                // Sección fija: lo que escuchó va como nota (insertar secciones mientras se escribe cerraba la app).
                if !heard.isEmpty { Text("Te escuché: «\(heard)»") }
            }
            HelpNeedsSections(subtype: $subtype, service: $service, serviceChosen: $serviceChosen)
            Section("Mensaje (opcional)") {
                TextField("Ej: Me quedé varado, necesito ayuda", text: $message, axis: .vertical)
                    .lineLimit(1...3)
                    .focused($messageFocused)
                    .onChange(of: message) { _, value in if value.count > 140 { message = String(value.prefix(140)) } }
            }
            Section {
                Toggle(isOn: $sharePlate) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Compartir mi placa")
                        Text(store.profile.plate?.isEmpty == false ? (store.profile.plate ?? "") : "No tienes placa guardada")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .disabled(store.profile.plate?.isEmpty != false)
            } footer: {
                Text("La placa solo se comparte mientras el SOS esté activo.")
            }
            Section {
                Button {
                    Task { await sendSOS() }
                } label: {
                    HStack { Spacer()
                        if sending { ProgressView() } else { Label("Pedir ayuda SOS", systemImage: "sos") }
                        Spacer() }
                        .font(.headline).foregroundStyle(.white)
                }
                .listRowBackground(Color(hex: "#FF3B30"))
                .disabled(sending)
            }
        }
    }

    private func sendSOS() async {
        guard !sending else { return }
        sending = true
        voice.stop()
        // Desde el inicio el mapa puede estar cerrado: se enciende la ubicación y la comunidad.
        NavigationEngine.shared.start()
        cloud.start()
        await cloud.setSOS(on: true, message: message, plate: sharePlate ? store.profile.plate : nil)
        let requested = await requestService()
        sending = false
        let text = requested.map { String(localized: "SOS activado. Pediste \($0.title.lowercased()); te avisamos cuando alguien la tome.") }
            ?? String(localized: "SOS activado. La comunidad te ve en el mapa.")
        NavigationEngine.shared.say(text, .alert)
        show(text)
        dismiss()
    }

    /// Conversación por voz al abrir el SOS: qué pasó y qué servicio; confirma antes de enviar.
    private func voiceFlow() async {
        let lang = GameLanguage.current
        await voice.prepare(language: lang)
        guard voice.speechAvailable else { return }
        await voice.speak(lang.t("Ayuda SOS. Dime qué pasó y qué ayuda necesitas. Por ejemplo: tuve un accidente, necesito ambulancia. Di cancelar para salir.",
                                 "SOS help. Tell me what happened and what help you need. For example: I had an accident, I need an ambulance. Say cancel to exit."))
        for _ in 0..<3 {
            guard !Task.isCancelled, !cloud.sosActive else { return }
            guard let answer = await voice.listen(timeout: 15), !answer.isEmpty else { continue }
            heard = answer
            let text = GameText.normalize(answer)
            if ["cancelar", "cancela", "salir", "nada", "cancel", "no"].contains(text) {
                await voice.speak(lang.t("Listo, no envié nada.", "Okay, I didn't send anything."))
                dismiss()
                return
            }
            if let found = HelpService.situation(in: text) { subtype = found }
            if let wanted = HelpService.requested(in: text) {
                service = wanted
                serviceChosen = true
            } else if let subtype, !serviceChosen {
                service = HelpService.suggested(for: subtype, vehicle: store.profile.vehicle)
            }
            let what = subtype.flatMap { IncidentKind.help.subtypeTitle($0) }?.lowercased()
            let parts = [what, service.map { lang.t("pedir \($0.title.lowercased())", "request \($0.title.lowercased())") }].compactMap { $0 }
            let summary = parts.isEmpty ? lang.t("pedir ayuda a los conductores cercanos", "ask nearby drivers for help") : parts.joined(separator: lang.t(" y ", " and "))
            await voice.speak(lang.t("Entendí: \(summary). ¿Envío el SOS?", "Got it: \(summary). Shall I send the SOS?"))
            guard let confirm = await voice.listen(timeout: 10), HomeAssistant.isYes(confirm) else {
                await voice.speak(lang.t("No lo envié. Puedes corregirlo en la pantalla o decírmelo otra vez.",
                                         "I didn't send it. You can fix it on screen or tell me again."))
                continue
            }
            if let service, service.isEmergency {
                await voice.speak(lang.t("¿Llamo también a la línea de emergencias?", "Should I also call emergency services?"))
                if let call = await voice.listen(timeout: 8), HomeAssistant.isYes(call) {
                    let number = Locale.current.region?.identifier == "CO" ? "123" : "112"
                    if let url = URL(string: "tel://\(number)") { await UIApplication.shared.open(url) }
                }
            }
            await sendSOS()
            return
        }
    }

    /// Con qué pasó o un servicio elegido, el SOS publica también la solicitud de ayuda (la que reciben los proveedores).
    /// Devuelve el servicio pedido, si hubo.
    private func requestService() async -> HelpService? {
        guard subtype != nil || service != nil, cloud.myHelp == nil else { return nil }
        // Espera la ubicación hasta 8 s (desde el inicio el GPS puede estar arrancando).
        var location = NavigationEngine.shared.location
        for _ in 0..<16 where location == nil {
            try? await Task.sleep(for: .milliseconds(500))
            location = NavigationEngine.shared.location
        }
        guard let location else { return nil }
        do {
            try await cloud.publishHelp(subtype: subtype ?? "other", urgent: true, note: message, service: service, at: location.coordinate)
            if service != nil { cloud.requestServiceNotifications() }
            return service
        } catch {
            return nil
        }
    }

    private var activeState: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "sos").font(.title).foregroundStyle(Color(hex: "#FF3B30"))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SOS activo").font(.headline)
                        Text("La comunidad te ve moverte en el mapa en tiempo real.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            // La solicitud de servicio del SOS: quién la tomó, su placa, teléfono y chat.
            if let mine = cloud.myHelp {
                Section {
                    NavigationLink {
                        HelpChatSheet(pin: mine, recorder: recorder, show: show)
                    } label: {
                        Label(mine.service.map { String(localized: "Ver tu pedido de \($0.title.lowercased())") }
                              ?? String(localized: "Ver tu solicitud de ayuda"),
                              systemImage: "wrench.and.screwdriver.fill")
                    }
                } footer: {
                    if let provider = cloud.myHelpProvider {
                        Text("\(provider.name) va en camino.")
                    }
                }
            }
            Section {
                Button(role: .destructive) {
                    Task {
                        await cloud.setSOS(on: false)
                        // «Ya estoy bien»: la solicitud de servicio también se retira.
                        if let mine = cloud.myHelp { await cloud.deletePin(mine) }
                        show(String(localized: "SOS cancelado."))
                        dismiss()
                    }
                } label: {
                    HStack { Spacer(); Text("Cancelar SOS").font(.headline); Spacer() }
                }
            }
        }
    }
}

/// Detalle del SOS de otro conductor + "Voy a ayudar".
struct SOSDriverSheet: View {
    let driver: NearbyDriver
    let show: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var cloud = LetsGoCloud.shared
    @State private var helpers: Int?
    @State private var helping = false

    private var engine: NavigationEngine { .shared }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        Text(DriverAvatar.emoji(driver.avatar)).font(.system(size: 44))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(driver.nickname).font(.title3.weight(.bold))
                            Text(driver.vehicle.title).font(.subheadline).foregroundStyle(.secondary)
                            if let plate = driver.sosPlate, !plate.isEmpty {
                                Text(plate).font(.subheadline.weight(.semibold).monospaced())
                                    .padding(.horizontal, 8).padding(.vertical, 2)
                                    .background(Color.yellow.opacity(0.3), in: RoundedRectangle(cornerRadius: 5))
                            }
                        }
                    }
                }
                if let msg = driver.sosMessage, !msg.isEmpty {
                    Section("Mensaje") { Text(msg) }
                }
                Section {
                    Label("\(helpers ?? driver.sosHelpers) van en camino", systemImage: "person.2.fill")
                        .foregroundStyle(.secondary)
                }
                Section {
                    Button {
                        helping = true
                        Task {
                            let n = await cloud.helpSOS(driver.id)
                            helpers = max(n, (helpers ?? driver.sosHelpers) + 1)
                            helping = false
                            await engine.navigate(to: SavedPlace(name: driver.nickname,
                                                                 address: String(localized: "Ayuda SOS"),
                                                                 coordinate: driver.coordinate))
                            show(String(localized: "Vas en camino. Te llevo al vehículo."))
                            dismiss()
                        }
                    } label: {
                        HStack { Spacer()
                            if helping { ProgressView() } else { Label("Voy a ayudar", systemImage: "hand.raised.fill") }
                            Spacer() }
                            .font(.headline).foregroundStyle(.white)
                    }
                    .listRowBackground(Color(hex: "#34C759"))
                    .disabled(helping)

                    Button {
                        Task {
                            await engine.navigate(to: SavedPlace(name: driver.nickname,
                                                                 address: String(localized: "Ayuda SOS"),
                                                                 coordinate: driver.coordinate))
                            dismiss()
                        }
                    } label: {
                        Label("Cómo llegar", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    }
                }
            }
            .navigationTitle("Ayuda SOS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Cerrar") { dismiss() } } }
        }
    }
}
