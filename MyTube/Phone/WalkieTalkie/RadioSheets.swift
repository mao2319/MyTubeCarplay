import CoreLocation
import SwiftUI

// MARK: - Detalle de un reporte de voz

struct ReportBottomSheet: View {
    @ObservedObject var radio: WalkieTalkieStore
    let reportId: UUID
    let onNavigate: (VoiceReport) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var reported = false

    private var report: VoiceReport? { radio.reports.first { $0.id == reportId } }

    var body: some View {
        if let report {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        DriverAvatarView(avatar: report.avatar, size: 52)
                            .frame(width: 60, height: 60)
                            .background(RadioPalette.card, in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text(report.alias).font(.title3.weight(.bold))
                            Text("\(report.city) · \(report.date.formatted(date: .omitted, time: .shortened)) · \(report.date.radioAgo)")
                                .font(.subheadline).foregroundStyle(RadioPalette.muted)
                        }
                        Spacer()
                    }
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

                    if let transcript = report.transcript {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Transcripción").font(.caption.weight(.bold)).foregroundStyle(RadioPalette.muted)
                            Text("“\(transcript)”").font(.body)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                        .background(RadioPalette.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    Label("El audio se escucha en vivo y no se guarda. El reporte vence a las 2 horas.", systemImage: "waveform.slash")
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
            .presentationDetents([.medium, .large])
            .presentationBackground(RadioPalette.slate)
            .preferredColorScheme(.dark)
        } else {
            Text("El reporte ya no está disponible.").padding()
        }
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
                                }
                            }
                            .contextMenu {
                                if !driver.isMe {
                                    Button(role: .destructive) { radio.block(driver.id) } label: { Label("Bloquear", systemImage: "hand.raised.fill") }
                                    Button { reportedDriver = driver } label: { Label("Reportar", systemImage: "flag.fill") }
                                }
                            }
                    }
                } footer: {
                    Text("Solo se muestran el apodo, el avatar y el tipo de vehículo. Desliza a la izquierda para bloquear o reportar.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(RadioPalette.slate)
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
