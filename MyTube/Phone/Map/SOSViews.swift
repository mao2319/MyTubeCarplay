import MapKit
import SwiftUI

/// Marcador de un conductor que pidió ayuda SOS: rojo, pulsante, con el ícono del vehículo.
struct SOSMarker: View {
    let driver: NearbyDriver
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle().fill(Color(hex: "#FF3B30").opacity(0.3))
                .frame(width: 70, height: 70)
                .scaleEffect(pulse ? 1.3 : 0.8)
                .opacity(pulse ? 0 : 0.8)
            Circle().fill(Color(hex: "#FF3B30"))
                .frame(width: 42, height: 42)
                .overlay(Circle().strokeBorder(.white, lineWidth: 2))
                .shadow(color: .black.opacity(0.3), radius: 4, y: 2)
            Image(systemName: "sos").font(.system(size: 13, weight: .black)).foregroundStyle(.white)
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

    var body: some View {
        NavigationStack {
            Group {
                if cloud.sosActive { activeState } else { form }
            }
            .navigationTitle("Ayuda SOS")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
        }
    }

    private var form: some View {
        List {
            Section {
                Text("Pide ayuda a los conductores cercanos. Verán tu vehículo moverse en tiempo real en el mapa.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            HelpNeedsSections(subtype: $subtype, service: $service, serviceChosen: $serviceChosen)
            Section("Mensaje (opcional)") {
                TextField("Ej: Me quedé varado, necesito ayuda", text: $message, axis: .vertical)
                    .lineLimit(1...3)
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
                    sending = true
                    Task {
                        // Desde el inicio el mapa puede estar cerrado: se enciende la ubicación y la comunidad.
                        NavigationEngine.shared.start()
                        cloud.start()
                        await cloud.setSOS(on: true, message: message,
                                           plate: sharePlate ? store.profile.plate : nil)
                        let requested = await requestService()
                        sending = false
                        show(requested.map { String(localized: "SOS activado. Pediste \($0.title.lowercased()); te avisamos cuando alguien la tome.") }
                             ?? String(localized: "SOS activado. La comunidad te ve en el mapa."))
                        dismiss()
                    }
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
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
        }
    }
}
