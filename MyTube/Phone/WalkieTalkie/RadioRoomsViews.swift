import MapKit
import SwiftUI

// MARK: - Inicio de salas

/// Inicio de la Radio de conductores: salas privadas (empresas, flotas, grupos), crear o unirse con código,
/// y las salas públicas por ciudad.
struct RadioRoomsHome: View {
    @ObservedObject var radio: WalkieTalkieStore
    @ObservedObject private var store = RadioRoomsStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var code = ""
    @State private var working = false
    @State private var errorText: String?
    @State private var created: RadioRoom?
    @State private var confirmLeave: RadioRoom?
    @FocusState private var codeFocused: Bool

    var body: some View {
        NavigationStack {
            List {
                if let created {
                    createdSection(created)
                }
                roomsSection
                createSection
                joinSection
                if store.isInPrivateRoom {
                    Section {
                        Toggle("Seguimiento de flota en segundo plano", isOn: $store.backgroundTracking)
                            .tint(RadioPalette.green)
                    } footer: {
                        Text("Activo: tus salas te ven en el mapa aunque cierres la app. Apagado: solo mientras usas la app, la radio o un viaje.")
                    }
                }
                citiesSection
            }
            .foregroundStyle(.white)
            .scrollContentBackground(.hidden)
            .background(RadioPalette.slate)
            .navigationTitle("Salas de radio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .confirmationDialog(confirmLeave?.isOwner == true ? "¿Cerrar la sala?" : "¿Salir de la sala?",
                                isPresented: Binding(get: { confirmLeave != nil }, set: { if !$0 { confirmLeave = nil } }),
                                titleVisibility: .visible, presenting: confirmLeave) { room in
                Button(room.isOwner ? "Cerrar «\(room.name)» para todos" : "Salir de «\(room.name)»", role: .destructive) { leave(room) }
            } message: { room in
                Text(room.isOwner ? "Todos los miembros quedarán fuera y el código dejará de funcionar."
                                  : "Dejarás de ver a los miembros y ellos dejarán de verte.")
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await store.load()
            if let invite = store.pendingInvite {
                code = invite
                store.pendingInvite = nil
                codeFocused = true
            }
        }
    }

    // MARK: Secciones

    private func createdSection(_ room: RadioRoom) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label("Sala «\(room.name)» creada", systemImage: "checkmark.seal.fill")
                    .font(.headline).foregroundStyle(RadioPalette.green)
                Text(room.code)
                    .font(.system(size: 34, weight: .heavy, design: .monospaced))
                    .textSelection(.enabled)
                    .accessibilityLabel(Text("Código \(room.code.map(String.init).joined(separator: " "))"))
                Text("Comparte el código o el enlace con tu equipo. Vence en \(room.daysLeft) días.")
                    .font(.footnote).foregroundStyle(RadioPalette.muted)
                HStack(spacing: 10) {
                    ShareLink(item: room.inviteText) {
                        Label("Compartir invitación", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).tint(RadioPalette.green)
                    Button { enter(room) } label: { Label("Entrar", systemImage: "arrow.right.circle.fill").frame(maxWidth: .infinity) }
                        .buttonStyle(.bordered)
                }
            }
            .padding(.vertical, 4)
        }
        .listRowBackground(RadioPalette.card)
    }

    private var roomsSection: some View {
        Section {
            if store.rooms.isEmpty {
                Text("Crea una sala para tu empresa, tu flota o tu grupo: sus miembros se ven en el mapa en todo el país y hablan por radio entre todos.")
                    .font(.subheadline).foregroundStyle(RadioPalette.muted)
            }
            ForEach(store.rooms) { room in
                Button { enter(room) } label: { roomRow(room) }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { confirmLeave = room } label: {
                            Label(room.isOwner ? "Cerrar" : "Salir", systemImage: room.isOwner ? "xmark.circle" : "rectangle.portrait.and.arrow.right")
                        }
                    }
                    .contextMenu {
                        ShareLink(item: room.inviteText) { Label("Compartir invitación", systemImage: "square.and.arrow.up") }
                        if room.isOwner {
                            Button { renew(room) } label: { Label("Renovar \(RadioRoomsStore.renewDaysText)", systemImage: "arrow.clockwise") }
                        }
                        Button(role: .destructive) { confirmLeave = room } label: {
                            Label(room.isOwner ? "Cerrar la sala" : "Salir de la sala", systemImage: "xmark.circle")
                        }
                    }
            }
        } header: {
            Text("Mis salas privadas")
        } footer: {
            if !store.rooms.isEmpty {
                Text("Mantén presionada una sala para compartir su invitación, renovarla o salir.")
            }
        }
    }

    private func roomRow(_ room: RadioRoom) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.fill")
                .font(.system(size: 16, weight: .bold))
                .frame(width: 38, height: 38)
                .background(RadioPalette.green.opacity(0.25), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .foregroundStyle(RadioPalette.green)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(room.name).font(.headline).lineLimit(1)
                    if room.isOwner {
                        Text("Admin").font(.caption2.weight(.heavy))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(RadioPalette.green.opacity(0.3), in: Capsule())
                    }
                }
                Text("\(room.code) · \(room.members) \(room.members == 1 ? String(localized: "miembro") : String(localized: "miembros"))")
                    .font(.caption.monospacedDigit()).foregroundStyle(RadioPalette.muted)
                Text(room.daysLeft == 0 ? String(localized: "Vence hoy") : String(localized: "Vence en \(room.daysLeft) días"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(room.isExpiringSoon ? RadioPalette.orange : RadioPalette.muted)
            }
            Spacer(minLength: 4)
            if radio.room?.id == room.id { Image(systemName: "checkmark").foregroundStyle(RadioPalette.green) }
        }
        .contentShape(Rectangle())
    }

    private var createSection: some View {
        Section {
            TextField("Nombre (ej. Mensajería Rápida)", text: $newName)
                .onChange(of: newName) { _, value in if value.count > 40 { newName = String(value.prefix(40)) } }
            Button(action: create) {
                Label("Crear sala privada", systemImage: "plus.circle.fill").font(.headline)
            }
            .disabled(newName.trimmingCharacters(in: .whitespaces).count < 2 || working || !store.canCreate)
        } header: {
            Text("Crear una sala")
        } footer: {
            Text(store.canCreate
                 ? "Puedes administrar hasta 3 salas. Cada sala vence a los \(RadioRoomsStore.renewDaysText) y la puedes renovar."
                 : "Ya administras 3 salas: cierra una para crear otra.")
        }
    }

    private var joinSection: some View {
        Section {
            TextField("Código (LGM-7K4P)", text: $code)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($codeFocused)
                .font(.body.monospaced())
            Button(action: join) {
                Label("Unirme a la sala", systemImage: "person.badge.plus").font(.headline)
            }
            .disabled(code.filter { $0.isLetter || $0.isNumber }.count < 4 || working)
            if let errorText { Text(errorText).font(.footnote).foregroundStyle(RadioPalette.red) }
        } header: {
            Text("Unirme con un código")
        } footer: {
            Text("Al unirte, los miembros de la sala verán tu ubicación en tiempo real en el mapa, también si pides ayuda, hasta que salgas de la sala.")
        }
    }

    private var citiesSection: some View {
        Section {
            Button {
                radio.useAutomaticCity()
                dismiss()
            } label: {
                HStack {
                    Label("Mi ciudad, por GPS", systemImage: "location.circle.fill")
                    Spacer()
                    if radio.room == nil, radio.automaticCity { Image(systemName: "checkmark").foregroundStyle(RadioPalette.green) }
                }
            }
            ForEach(RadioCity.all) { city in
                Button {
                    radio.selectCity(city)
                    dismiss()
                } label: {
                    HStack {
                        Label(city.name, systemImage: "building.2")
                        Spacer()
                        if radio.room == nil, !radio.automaticCity, radio.city == city {
                            Image(systemName: "checkmark").foregroundStyle(RadioPalette.green)
                        }
                    }
                }
            }
        } header: {
            Text("Salas públicas por ciudad")
        } footer: {
            Text("Abiertas a todos los conductores de la ciudad. Con «Mi ciudad, por GPS», la sala cambia sola al entrar a otra ciudad.")
        }
    }

    // MARK: Acciones

    private func enter(_ room: RadioRoom) {
        radio.enterRoom(room)
        dismiss()
    }

    private func create() {
        working = true
        errorText = nil
        let name = newName.trimmingCharacters(in: .whitespaces)
        Task {
            do {
                created = try await store.create(name: name)
                newName = ""
            } catch {
                errorText = error.localizedDescription
            }
            working = false
        }
    }

    private func join() {
        working = true
        errorText = nil
        Task {
            do {
                let room = try await store.join(code: code)
                code = ""
                enter(room)
            } catch {
                errorText = error.localizedDescription
            }
            working = false
        }
    }

    private func leave(_ room: RadioRoom) {
        Task {
            do { try await store.leave(room) } catch { errorText = error.localizedDescription }
        }
    }

    private func renew(_ room: RadioRoom) {
        Task {
            do { try await store.renew(room) } catch { errorText = error.localizedDescription }
        }
    }
}

// MARK: - Miembros

/// Miembros de la sala privada: primero quien pidió ayuda, luego los que están en línea.
struct RoomMembersList: View {
    let room: RadioRoom
    let open: (RoomMember) -> Void
    @ObservedObject private var store = RadioRoomsStore.shared
    @Environment(\.dismiss) private var dismiss

    private var members: [RoomMember] {
        let here = NavigationEngine.shared.location
        func distance(_ m: RoomMember) -> Double {
            guard let here, let at = m.coordinate else { return .greatestFiniteMagnitude }
            return CLLocation(latitude: at.latitude, longitude: at.longitude).distance(from: here)
        }
        // Primero quien pidió ayuda, luego los que están en línea del más cercano al más lejano.
        return (store.members[room.id] ?? []).sorted {
            if $0.needsHelp != $1.needsHelp { return $0.needsHelp }
            if $0.isLive != $1.isLive { return $0.isLive }
            let a = distance($0), b = distance($1)
            if a != b { return a < b }
            return $0.name < $1.name
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if members.count <= 1 {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Solo estás tú en la sala", systemImage: "person.badge.plus").font(.headline)
                            Text("Comparte la invitación con tu equipo. Con el código \(room.code) entran desde Radio › Salas.")
                                .font(.subheadline).foregroundStyle(RadioPalette.muted)
                            ShareLink(item: room.inviteURL, message: Text(room.inviteText)) {
                                Label("Invitar a mi equipo", systemImage: "square.and.arrow.up")
                                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                            }
                            .buttonStyle(.borderedProminent).tint(RadioPalette.green)
                        }
                        .padding(.vertical, 6)
                    }
                }
                Section {
                    ForEach(members) { member in
                        Button {
                            dismiss()
                            open(member)
                        } label: { RoomMemberRow(member: member) }
                    }
                } footer: {
                    Text("\(members.filter(\.isLive).count) en línea de \(members.count). La ubicación se actualiza mientras cada miembro usa la app o tiene el seguimiento de flota activo.")
                }
            }
            .foregroundStyle(.white)
            .scrollContentBackground(.hidden)
            .background(RadioPalette.slate)
            .navigationTitle(room.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: room.inviteURL, message: Text(room.inviteText)) { Image(systemName: "person.badge.plus") }
                        .accessibilityLabel(Text("Invitar a la sala"))
                }
            }
            .refreshable { await store.refreshMembers(of: room) }
        }
        .preferredColorScheme(.dark)
    }
}

/// Renglón de un miembro: ayuda, en línea con distancia y ciudad, o última ubicación conocida.
struct RoomMemberRow: View {
    let member: RoomMember

    var body: some View {
        HStack(spacing: 12) {
            DriverAvatarView(avatar: member.avatar ?? "🙂", size: 30)
                .frame(width: 42, height: 42)
                .background(RadioPalette.card, in: Circle())
                .overlay(Circle().strokeBorder(member.needsHelp ? RadioPalette.red : member.isLive ? RadioPalette.green : RadioPalette.muted,
                                               lineWidth: 2.5))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(member.name).font(.headline).lineLimit(1)
                    if member.isOwner {
                        Text("Admin").font(.caption2.weight(.heavy))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(RadioPalette.green.opacity(0.3), in: Capsule())
                    }
                }
                if let help = member.helpText {
                    Label(help, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.bold)).foregroundStyle(RadioPalette.red)
                }
                Text(RoomMemberRow.status(member)).font(.caption).foregroundStyle(RadioPalette.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// "En línea · a 12 km · Medellín" / "Última ubicación hace 2 h" / "Sin ubicación todavía".
    static func status(_ member: RoomMember) -> String {
        guard let at = member.coordinate else { return String(localized: "Sin ubicación todavía") }
        var parts: [String] = []
        if member.isLive {
            parts.append(String(localized: "En línea"))
        } else if let updated = member.updatedAt {
            parts.append(String(localized: "Última ubicación \(updated.formatted(.relative(presentation: .named)))"))
        }
        if let here = NavigationEngine.shared.location {
            let meters = CLLocation(latitude: at.latitude, longitude: at.longitude).distance(from: here)
            parts.append(String(localized: "a \(MapStore.shared.unit.short(meters))"))
        }
        if let city = RadioCity.containing(at)?.name { parts.append(city) }
        return parts.joined(separator: " · ")
    }
}

/// Ficha de un miembro: escribirle, ir hasta donde está y, para el administrador, quitarlo de la sala.
struct RoomMemberSheet: View {
    let room: RadioRoom
    let member: RoomMember
    let navigate: (RoomMember) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmRemove = false
    @State private var errorText: String?

    private var isMe: Bool { member.driverId == LetsGoCloud.shared.userId }

    var body: some View {
        NavigationStack {
            List {
                Section { RoomMemberRow(member: member) }
                if !isMe {
                    Section {
                        NavigationLink {
                            ChatThreadView(otherId: member.driverId, otherName: member.name, otherAvatar: member.avatar ?? "🙂")
                        } label: {
                            Label("Escribir un mensaje", systemImage: "text.bubble.fill")
                        }
                        if member.coordinate != nil {
                            Button {
                                dismiss()
                                navigate(member)
                            } label: {
                                Label(member.needsHelp ? "Ir a ayudarlo" : "Cómo llegar", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                            }
                        }
                    } footer: {
                        Text("Para hablarle a toda la sala, mantén presionado el botón de la radio.")
                    }
                    if room.isOwner {
                        Section {
                            Button("Quitar de la sala", role: .destructive) { confirmRemove = true }
                            if let errorText { Text(errorText).font(.footnote).foregroundStyle(RadioPalette.red) }
                        }
                    }
                }
            }
            .foregroundStyle(.white)
            .scrollContentBackground(.hidden)
            .background(RadioPalette.slate)
            .navigationTitle(member.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } } }
            .confirmationDialog("¿Quitar a \(member.name) de la sala?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Quitar", role: .destructive) {
                    Task {
                        do {
                            try await RadioRoomsStore.shared.remove(member, from: room)
                            dismiss()
                        } catch {
                            errorText = error.localizedDescription
                        }
                    }
                }
            } message: {
                Text("Dejará de ver a la sala. Puede volver a unirse si tiene el código.")
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
    }
}

/// Marcador de un miembro en el mapa: verde en línea, gris con la última ubicación, rojo si pidió ayuda.
struct RoomMemberMarker: View {
    let member: RoomMember
    var compact = false
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var color: Color { member.needsHelp ? RadioPalette.red : member.isLive ? RadioPalette.green : RadioPalette.muted }

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                if member.needsHelp {
                    Circle().fill(RadioPalette.red.opacity(0.35))
                        .frame(width: compact ? 40 : 52, height: compact ? 40 : 52)
                        .scaleEffect(pulse ? 1.5 : 0.9).opacity(pulse ? 0 : 0.9)
                }
                DriverAvatarView(avatar: member.avatar ?? "🙂", size: compact ? 18 : 24)
                    .frame(width: compact ? 30 : 38, height: compact ? 30 : 38)
                    .background(Circle().fill(RadioPalette.graphite))
                    .overlay(Circle().strokeBorder(color, lineWidth: 3))
            }
            if !compact {
                Text(member.name).font(.system(size: 10, weight: .bold)).lineLimit(1)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(color, in: Capsule())
                    .foregroundStyle(.white)
            }
        }
        .opacity(member.isLive || member.needsHelp ? 1 : 0.75)
        .onAppear {
            guard member.needsHelp, !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1).repeatForever(autoreverses: false)) { pulse = true }
        }
        .accessibilityLabel(Text(member.helpText.map { "\(member.name): \($0)" } ?? member.name))
    }
}
