import SwiftUI

/// Registro de proveedor de servicios de ayuda (grúa, ambulancia, policía, talleres).
/// Registro abierto: quien se registra y se pone «En servicio» recibe las solicitudes de su tipo cercanas.
struct ServiceProviderView: View {
    @ObservedObject private var cloud = LetsGoCloud.shared
    @ObservedObject private var store = MapStore.shared
    @State private var service: HelpService = .tow
    @State private var name = ""
    @State private var plate = ""
    @State private var phone = ""
    @State private var saving = false
    @State private var message: String?
    @State private var errorText: String?
    @State private var confirmDelete = false

    private var registered: LetsGoCloud.ServiceProvider? { cloud.myProvider }
    private var canSave: Bool {
        name.trimmingCharacters(in: .whitespaces).count >= 2 && phone.filter(\.isNumber).count >= 7 && !saving
    }

    var body: some View {
        Form {
            if let mine = registered, mine.revoked {
                Section {
                    Label("El equipo de Let's Go suspendió tu registro de proveedor. Escríbenos desde Soporte si crees que es un error.",
                          systemImage: "exclamationmark.octagon.fill")
                        .foregroundStyle(.primary)
                }
            } else if let mine = registered {
                Section {
                    Toggle(isOn: Binding(get: { mine.onDuty }, set: { setDuty($0) })) {
                        HStack(spacing: 12) {
                            Image(mine.service.imageName).resizable().scaledToFit().frame(width: 40, height: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("En servicio").font(.headline)
                                Text(mine.onDuty ? "Recibes solicitudes de \(mine.service.title.lowercased()) cerca de ti."
                                                 : "Actívalo cuando puedas atender solicitudes.")
                                    .font(.caption).foregroundStyle(Color.secondary)
                            }
                        }
                    }
                    .tint(Color(hex: "#1E9E4A"))
                } footer: {
                    Text("En servicio, la app te avisa con voz y notificación de cada solicitud nueva de tu tipo, aunque estés en otra app.")
                }
            }

            if registered?.revoked != true {
                Section {
                    Picker("Servicio", selection: $service) {
                        ForEach(HelpService.allCases) { option in
                            Label { Text(option.title) } icon: { Image(option.imageName).resizable().scaledToFit() }.tag(option)
                        }
                    }
                    TextField("Nombre o empresa", text: $name)
                        .textContentType(.organizationName)
                    TextField("Placa (opcional)", text: $plate)
                        .textInputAutocapitalization(.characters)
                        .onChange(of: plate) { _, value in if value.count > 12 { plate = String(value.prefix(12)) } }
                    TextField("Teléfono de contacto", text: $phone)
                        .keyboardType(.phonePad)
                        .textContentType(.telephoneNumber)
                } header: {
                    Text(registered == nil ? "Regístrate como proveedor" : "Tus datos")
                } footer: {
                    Text("Cuando tomes una solicitud, quien pidió ayuda verá tu nombre, tu placa y tu teléfono, y te verá acercarte en el mapa.")
                }

                Section {
                    Button(action: save) {
                        HStack {
                            Spacer()
                            if saving { ProgressView() } else { Text(registered == nil ? "Registrarme" : "Guardar cambios") }
                            Spacer()
                        }
                        .font(.headline)
                    }
                    .disabled(!canSave)
                    if let message { Text(message).font(.footnote).foregroundStyle(Color(hex: "#1E9E4A")) }
                    if let errorText { Text(errorText).font(.footnote).foregroundStyle(.primary) }
                }
            }

            if registered != nil {
                Section {
                    Button("Dejar de ser proveedor", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .navigationTitle("Proveedor de servicio")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("¿Dejar de ser proveedor?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Borrar mi registro", role: .destructive) {
                Task {
                    do { try await cloud.deleteProvider(); message = nil } catch { errorText = error.localizedDescription }
                }
            }
        } message: {
            Text("Dejarás de recibir solicitudes de ayuda. Puedes registrarte otra vez cuando quieras.")
        }
        .task {
            await cloud.loadMyProvider()
            fill()
        }
    }

    private func fill() {
        if let mine = registered {
            service = mine.service
            name = mine.name
            plate = mine.plate ?? ""
            phone = mine.phone
        } else if name.isEmpty {
            name = store.profile.nickname
        }
    }

    private func save() {
        saving = true
        errorText = nil
        message = nil
        let cleanPlate = plate.trimmingCharacters(in: .whitespaces)
        let provider = LetsGoCloud.ServiceProvider(
            service: service, name: String(name.trimmingCharacters(in: .whitespaces).prefix(60)),
            plate: cleanPlate.isEmpty ? nil : cleanPlate.uppercased(),
            phone: String(phone.trimmingCharacters(in: .whitespaces).prefix(20)),
            onDuty: registered?.onDuty ?? true, revoked: false)
        Task {
            do {
                let isNew = registered == nil
                try await cloud.saveProvider(provider)
                if provider.onDuty { cloud.requestServiceNotifications() }
                message = isNew ? String(localized: "Listo. Estás en servicio y recibirás solicitudes de \(service.title.lowercased()).")
                                : String(localized: "Cambios guardados.")
            } catch {
                errorText = error.localizedDescription
            }
            saving = false
        }
    }

    private func setDuty(_ on: Bool) {
        Task {
            do {
                try await cloud.setOnDuty(on)
                if on { cloud.requestServiceNotifications() }
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}
