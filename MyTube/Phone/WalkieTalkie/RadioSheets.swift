import CoreLocation
import SwiftUI

// MARK: - Detalle de un reporte de voz

struct ReportBottomSheet: View {
    @ObservedObject var radio: WalkieTalkieStore
    @ObservedObject private var cloud = LetsGoCloud.shared
    @State private var starMessage: String?
    @State private var chatOpen = false
    let reportId: UUID
    let onNavigate: (VoiceReport) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var reported = false

    private var report: VoiceReport? { radio.reports.first { $0.id == reportId } }

    var body: some View {
        if let report {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    driverCard(report)
                    HStack(spacing: 10) {
                        Image(report.category.imageName).resizable().scaledToFit().frame(width: 34, height: 34)
                        Text(report.category.title).font(.headline)
                        Spacer()
                        if let meters = distance(report) {
                            Label(MapStore.shared.unit.short(meters), systemImage: "location.fill")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(RadioPalette.muted)
                        }
                    }
                    .padding(12)
                    .background(report.category.color.opacity(0.18), in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    // Un reporte no confirmado no se presenta como hecho.
                    Label(report.verification.title, systemImage: report.verification == .unverified ? "questionmark.circle" : "checkmark.seal.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(report.verification == .unverified ? RadioPalette.orange : RadioPalette.green)

                    if let url = report.localAudio {
                        SelfMessageButton(url: url)
                    }
                    if let transcript = report.transcript {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Transcripción").font(.caption.weight(.bold)).foregroundStyle(RadioPalette.muted)
                            Text("“\(transcript)”").font(.body)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(RadioPalette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    Label(report.localAudio == nil
                          ? String(localized: "El audio se escucha en vivo y no se guarda. El reporte vence a los \(WalkieTalkieStore.reportMinutes) minutos.")
                          : String(localized: "Tu mensaje solo está guardado en este iPhone, para que lo escuches. No se sube a ningún servidor."),
                          systemImage: "waveform.slash")
                        .font(.footnote).foregroundStyle(RadioPalette.muted)
                    if report.coordinate == nil {
                        Label("Sin ubicación: este reporte no aparece en el mapa.", systemImage: "location.slash")
                            .font(.footnote).foregroundStyle(RadioPalette.muted)
                    }

                    VStack(spacing: 10) {
                        if report.driverId != radio.myId {
                            Button { radio.confirm(report) } label: {
                                Label(report.confirmedByMe ? "Confirmaste este reporte" : "Confirmar: sigue ahí", systemImage: "hand.thumbsup.fill")
                                    .frame(maxWidth: .infinity, minHeight: 50)
                            }
                            .buttonStyle(.borderedProminent).tint(RadioPalette.green)
                            .disabled(report.confirmedByMe)
                        }
                        if report.coordinate != nil {
                            Button { onNavigate(report) } label: {
                                Label("Ir al lugar", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                    .frame(maxWidth: .infinity, minHeight: 50)
                            }
                            .buttonStyle(.bordered).tint(.white)
                        }
                        if report.driverId != radio.myId {
                            Button(role: .destructive) {
                                reported = true
                                radio.flag(report)
                                dismiss()
                            } label: {
                                Label(reported ? "Gracias, lo revisaremos" : "Reportar contenido inapropiado", systemImage: "flag.fill")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .disabled(reported)
                        }
                    }
                    .font(.headline)
                }
                .padding(20)
            }
            .foregroundStyle(.white)
            .background(RadioPalette.slate)
            // Cerrar siempre arriba a la derecha, como en el resto de la app.
            .overlay(alignment: .topTrailing) {
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill").font(.title2).symbolRenderingMode(.hierarchical).foregroundStyle(.white)
                }
                .padding(14)
                .accessibilityLabel(Text("Cerrar"))
            }
            .presentationDetents([.medium, .large])
            .presentationBackground(RadioPalette.slate)
            .preferredColorScheme(.dark)
        } else {
            Text("El reporte ya no está disponible.").padding()
        }
    }

    /// Datos públicos del conductor: avatar, apodo, estrellas y actividad en la sala. Nunca correo ni placa.
    private func driverCard(_ report: VoiceReport) -> some View {
        let isMe = report.driverId == radio.myId
        let inRoom = radio.drivers.first { $0.id == report.driverId }
        let count = radio.reports.filter { $0.driverId == report.driverId }.count
        let stars = cloud.driverStars[report.driverId] ?? 0
        let given = cloud.givenStars.contains(LetsGoCloud.starKey(report.driverId, nil))
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                DriverAvatarView(avatar: report.avatar, size: 60)
                    .frame(width: 72, height: 72)
                    .background(RadioPalette.card, in: Circle())
                    .overlay(Circle().strokeBorder(radio.speakerId == report.driverId ? RadioPalette.green : .clear, lineWidth: 3))
                VStack(alignment: .leading, spacing: 4) {
                    Text(isMe ? String(localized: "\(report.alias) (tú)") : report.alias).font(.title3.weight(.bold))
                    HStack(spacing: 10) {
                        Label("\(stars)", systemImage: "star.fill").foregroundStyle(Color(hex: "#F5B400"))
                        Label(count == 1 ? String(localized: "1 reporte") : String(localized: "\(count) reportes"), systemImage: "waveform")
                    }
                    .font(.subheadline.weight(.semibold))
                    Label(inRoom != nil ? String(localized: "Conectado en la sala") : String(localized: "Fuera de la sala"),
                          systemImage: inRoom != nil ? "dot.radiowaves.left.and.right" : "moon.zzz.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(inRoom != nil ? RadioPalette.green : RadioPalette.muted)
                }
                Spacer(minLength: 0)
            }
            if let vehicle = inRoom?.vehicle, !vehicle.isEmpty {
                Label(vehicle, systemImage: "car.fill").font(.subheadline).foregroundStyle(RadioPalette.muted)
            }
            Text("\(report.city) · \(report.date.formatted(date: .omitted, time: .shortened)) · \(report.date.radioAgo)")
                .font(.subheadline).foregroundStyle(RadioPalette.muted)
            if !isMe && !radio.isDemo {
                HStack(spacing: 10) {
                    Button {
                        Task {
                            do {
                                try await cloud.giveStar(to: report.driverId, for: nil)
                                starMessage = String(localized: "Estrella enviada a \(report.alias)")
                            } catch {
                                starMessage = error.localizedDescription
                            }
                        }
                    } label: {
                        Label(given ? String(localized: "Estrella enviada") : String(localized: "Dar estrella"), systemImage: "star.fill")
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.bordered).tint(Color(hex: "#F5B400"))
                    .disabled(given)
                    Button { chatOpen = true } label: {
                        Label("Mensaje", systemImage: "bubble.left.fill").frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.bordered).tint(Color(hex: "#3D8BFF"))
                    Button(role: .destructive) {
                        radio.block(report.driverId)
                        dismiss()
                    } label: {
                        Label("Bloquear", systemImage: "hand.raised.fill").frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.bordered)
                }
                .sheet(isPresented: $chatOpen) {
                    NavigationStack {
                        ChatThreadView(otherId: report.driverId, otherName: report.alias, otherAvatar: report.avatar)
                            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Cerrar") { chatOpen = false } } }
                    }
                }
                .font(.subheadline.weight(.semibold))
                if let starMessage { Text(starMessage).font(.caption).foregroundStyle(RadioPalette.muted) }
            }
        }
        .padding(14)
        .background(RadioPalette.card.opacity(0.6), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
    }

    private func distance(_ report: VoiceReport) -> CLLocationDistance? {
        report.coordinate.flatMap { NavigationEngine.shared.distance(to: $0) }
    }
}

// MARK: - Conductores en la sala

struct RadioDriversList: View {
    @ObservedObject var radio: WalkieTalkieStore
    @Environment(\.dismiss) private var dismiss
    @State private var reportedDriver: RadioDriver?
    @State private var chatWith: RadioDriver?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(radio.visibleDrivers) { driver in
                        row(driver)
                            .listRowBackground(RadioPalette.card)
                            .swipeActions {
                                if !driver.isMe {
                                    Button(role: .destructive) { radio.block(driver.id) } label: { Label("Bloquear", systemImage: "hand.raised.fill") }
                                    Button { reportedDriver = driver } label: { Label("Reportar", systemImage: "flag.fill") }.tint(RadioPalette.orange)
                                    if !radio.isDemo {
                                        Button { chatWith = driver } label: { Label("Mensaje", systemImage: "bubble.left.fill") }.tint(Color(hex: "#3D8BFF"))
                                    }
                                }
                            }
                            .onTapGesture { if !driver.isMe && !radio.isDemo { chatWith = driver } }
                            .contextMenu {
                                if !driver.isMe {
                                    if !radio.isDemo {
                                        Button { chatWith = driver } label: { Label("Enviar mensaje", systemImage: "bubble.left.fill") }
                                    }
                                    Button(role: .destructive) { radio.block(driver.id) } label: { Label("Bloquear", systemImage: "hand.raised.fill") }
                                    Button { reportedDriver = driver } label: { Label("Reportar", systemImage: "flag.fill") }
                                }
                            }
                    }
                } footer: {
                    Text("Toca un conductor para escribirle. Solo se muestran el apodo, el avatar y el tipo de vehículo. Desliza a la izquierda para bloquear o reportar.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(RadioPalette.slate)
            .navigationDestination(item: $chatWith) { driver in
                ChatThreadView(otherId: driver.id, otherName: driver.alias, otherAvatar: driver.avatar)
            }
            .navigationTitle("Conductores en \(radio.city.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
            .alert("Gracias por reportar", isPresented: Binding(get: { reportedDriver != nil }, set: { if !$0 { reportedDriver = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("El equipo revisa los reportes en menos de 24 horas.")
            }
        }
        .preferredColorScheme(.dark)
    }

    private func row(_ driver: RadioDriver) -> some View {
        let talking = radio.speakerId == driver.id
        return HStack(spacing: 12) {
            DriverAvatarView(avatar: driver.avatar, size: 38)
                .frame(width: 46, height: 46)
                .background(RadioPalette.slate, in: Circle())
                .overlay(Circle().strokeBorder(talking ? RadioPalette.green : .clear, lineWidth: 3))
            VStack(alignment: .leading, spacing: 3) {
                Text(driver.isMe ? String(localized: "\(driver.alias) (tú)") : driver.alias).font(.headline)
                Text(driver.vehicle).font(.caption).foregroundStyle(RadioPalette.muted)
            }
            Spacer()
            if talking {
                Label("Hablando", systemImage: "waveform").font(.caption.weight(.bold)).foregroundStyle(RadioPalette.green)
            }
            Image(systemName: driver.sharesLocation ? "location.fill" : "location.slash")
                .foregroundStyle(driver.sharesLocation ? Color(hex: "#3D8BFF") : RadioPalette.muted)
                .accessibilityLabel(Text(driver.sharesLocation ? "Comparte ubicación" : "No comparte ubicación"))
            Circle().fill(RadioPalette.green).frame(width: 9, height: 9).accessibilityLabel(Text("Conectado"))
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Ciudad y privacidad

struct CitySelector: View {
    @ObservedObject var radio: WalkieTalkieStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        radio.useAutomaticCity()
                        dismiss()
                    } label: {
                        HStack {
                            Label("Automática por GPS", systemImage: "location.circle.fill")
                            Spacer()
                            if radio.automaticCity { Image(systemName: "checkmark").foregroundStyle(RadioPalette.green) }
                        }
                    }
                } footer: {
                    Text("La sala cambia sola cuando entras a otra ciudad (después de varias lecturas del GPS, para no saltar por un error).")
                }
                Section("Elegir ciudad") {
                    ForEach(RadioCity.all) { city in
                        Button {
                            radio.selectCity(city)
                            dismiss()
                        } label: {
                            HStack {
                                Text(city.name)
                                Spacer()
                                if !radio.automaticCity && radio.city == city { Image(systemName: "checkmark").foregroundStyle(RadioPalette.green) }
                            }
                        }
                    }
                }
            }
            .foregroundStyle(.white)
            .scrollContentBackground(.hidden)
            .background(RadioPalette.slate)
            .navigationTitle("Sala por ciudad")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }
}

struct RadioPrivacySheet: View {
    @ObservedObject var radio: WalkieTalkieStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Compartir mi ubicación en la sala", isOn: $radio.sharesLocation)
                } footer: {
                    Text("Apagado por defecto. Si lo activas, los conductores de la sala ven tu avatar y apodo en el mapa mientras estés conectado. La radio funciona igual sin compartirla.")
                }
                Section {
                    Toggle("Avisos de reportes nuevos", isOn: $radio.notifyReports)
                } footer: {
                    Text("El audio no se guarda por defecto. Los reportes de voz vencen y no guardamos tu recorrido.")
                }
                Section("Permisos del iPhone") {
                    Label("GPS: \(permissionText)", systemImage: "location.fill")
                    Label("Micrófono: se abre solo mientras mantienes presionado el botón", systemImage: "mic.fill")
                }
                if !MapStore.shared.blockedDrivers.isEmpty {
                    Section {
                        Button("Desbloquear \(MapStore.shared.blockedDrivers.count) conductores") { MapStore.shared.unblockAll() }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(RadioPalette.slate)
            .navigationTitle("Privacidad")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }

    private var permissionText: String {
        NavigationEngine.shared.location == nil ? String(localized: "sin ubicación") : String(localized: "activo")
    }
}
