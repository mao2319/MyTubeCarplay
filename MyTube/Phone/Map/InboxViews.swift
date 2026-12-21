import AVFoundation
import SwiftUI

// MARK: - Bandeja: mensajes y estrellas recibidas

/// Lo que otros conductores me enviaron: conversaciones privadas y estrellas de reconocimiento.
struct InboxView: View {
    @ObservedObject private var cloud = LetsGoCloud.shared
    @State private var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("Bandeja", selection: $tab) {
                Text(unreadTitle).tag(0)
                Text(starsTitle).tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            if tab == 0 { threadsList } else { starsList }
        }
        .navigationTitle("Bandeja")
        .navigationBarTitleDisplayMode(.inline)
        .task { await cloud.refreshInbox() }
        .onChange(of: tab) { _, value in if value == 1 { cloud.markStarsSeen() } }
    }

    private var unreadTitle: String {
        let unread = cloud.threads.reduce(0) { $0 + $1.unread }
        return unread > 0 ? String(localized: "Mensajes (\(unread))") : String(localized: "Mensajes")
    }

    private var starsTitle: String {
        let seen = UserDefaults.standard.object(forKey: "letsgo.starsSeenAt") as? Date ?? .distantPast
        let fresh = cloud.receivedStars.filter { $0.created_at > seen }.count
        return fresh > 0 ? String(localized: "Estrellas (\(fresh))") : String(localized: "Estrellas")
    }

    @ViewBuilder
    private var threadsList: some View {
        if cloud.threads.isEmpty {
            ContentUnavailableView("Sin mensajes", systemImage: "bubble.left.and.bubble.right",
                                   description: Text("Toca el avatar de un conductor en el mapa o en la radio para escribirle."))
        } else {
            List(cloud.threads) { thread in
                NavigationLink {
                    ChatThreadView(otherId: thread.other_id, otherName: thread.other_name, otherAvatar: thread.other_avatar)
                } label: {
                    HStack(spacing: 12) {
                        DriverAvatarView(avatar: thread.other_avatar.isEmpty ? "f:person" : thread.other_avatar, size: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(thread.other_name).font(.headline)
                                Spacer()
                                Text(thread.last_at.radioAgo).font(.caption).foregroundStyle(.secondary)
                            }
                            Text((thread.last_from_me ? String(localized: "Tú: ") : "") + (thread.last_body.isEmpty ? "🎤 " + String(localized: "Nota de voz") : thread.last_body))
                                .font(.subheadline)
                                .foregroundStyle(thread.unread > 0 ? Color.primary : Color.secondary)
                                .fontWeight(thread.unread > 0 ? .semibold : .regular)
                                .lineLimit(2)
                        }
                        if thread.unread > 0 {
                            Text("\(thread.unread)")
                                .font(.caption.weight(.bold)).foregroundStyle(.white)
                                .frame(minWidth: 22, minHeight: 22)
                                .background(Color(hex: "#FF3B30"), in: Capsule())
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.plain)
        }
    }

    @ViewBuilder
    private var starsList: some View {
        if cloud.receivedStars.isEmpty {
            ContentUnavailableView("Aún no tienes estrellas", systemImage: "star",
                                   description: Text("Los conductores te dan estrellas cuando los ayudas en la vía o les sirven tus reportes."))
        } else {
            List(cloud.receivedStars) { star in
                HStack(spacing: 12) {
                    Image("report-star").resizable().scaledToFit().frame(width: 34, height: 34)
                    DriverAvatarView(avatar: star.from_avatar.isEmpty ? "f:person" : star.from_avatar, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(star.from_name) te dio una estrella").font(.subheadline.weight(.semibold))
                        Text(star.created_at.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    NavigationLink {
                        ChatThreadView(otherId: star.from_id, otherName: star.from_name, otherAvatar: star.from_avatar)
                    } label: {
                        Image(systemName: "bubble.left.fill").foregroundStyle(Color(hex: "#1A5CFF"))
                    }
                    .fixedSize()
                    .accessibilityLabel(Text("Agradecer con un mensaje"))
                }
            }
            .listStyle(.plain)
        }
    }
}

// MARK: - Conversación privada

struct ChatThreadView: View {
    let otherId: UUID
    let otherName: String
    let otherAvatar: String
    @ObservedObject private var cloud = LetsGoCloud.shared
    @State private var messages: [LetsGoCloud.DirectMessage] = []
    @State private var draft = ""
    @State private var sending = false
    @State private var error: String?
    @State private var reported: Set<UUID> = []
    @StateObject private var recorder = AudioNoteRecorder()
    @StateObject private var player = DirectAudioPlayer()
    @FocusState private var focused: Bool

    private var quick: [String] {
        [String(localized: "¡Gracias por la ayuda!"), String(localized: "¿Necesitas ayuda?"),
         String(localized: "Gracias por el reporte"), String(localized: "Voy en camino")]
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 8) {
                        Text("Solo tú y \(otherName) ven esta conversación. Nunca compartas tu ubicación exacta, placa ni datos personales.")
                            .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            .padding(.vertical, 12).padding(.horizontal, 24)
                        ForEach(messages) { message in bubble(message).id(message.id) }
                    }
                    .padding(.horizontal, 12)
                }
                .onChange(of: messages.count) { _, _ in
                    if let last = messages.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
            if messages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(quick, id: \.self) { text in
                            Button(text) { draft = text; send() }
                                .font(.subheadline.weight(.semibold))
                                .buttonStyle(.bordered)
                        }
                    }
                    .padding(.horizontal, 12)
                }
                .padding(.bottom, 6)
            }
            if let error {
                Text(error).font(.footnote).foregroundStyle(.primary).padding(.horizontal)
            }
            HStack(spacing: 8) {
                TextField("Escribe un mensaje", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($focused)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    // Sin texto: mantener presionado para grabar una nota de voz (como en WhatsApp).
                    VoiceNoteButton(recorder: recorder, size: 40) { file in sendAudio(file) }
                        .frame(width: 40, height: 40)
                        .disabled(sending)
                } else {
                    Button(action: send) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Color(hex: "#1A5CFF"), in: Circle())
                    }
                    .disabled(sending)
                    .accessibilityLabel(Text("Enviar"))
                }
            }
            .padding(10)
            .background(.bar)
        }
        .navigationTitle(otherName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 8) {
                    DriverAvatarView(avatar: otherAvatar.isEmpty ? "f:person" : otherAvatar, size: 28)
                    Text(otherName).font(.headline)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button(role: .destructive) {
                        MapStore.shared.block(otherId)
                        Task { await cloud.refreshInbox() }
                    } label: { Label("Bloquear a \(otherName)", systemImage: "hand.raised.fill") }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .task(id: cloud.inboxVersion) { await load() }
        .onDisappear { player.stop(); if recorder.isRecording { recorder.cancel() } }
    }

    private func bubble(_ message: LetsGoCloud.DirectMessage) -> some View {
        let mine = message.from_id == cloud.userId
        return HStack {
            if mine { Spacer(minLength: 50) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 2) {
                if message.isAudio {
                    Button { player.toggle(message) } label: {
                        Label(player.playing == message.id ? String(localized: "Detener") : String(localized: "Nota de voz"),
                              systemImage: player.playing == message.id ? "stop.fill" : (player.loading == message.id ? "hourglass" : "play.fill"))
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .foregroundStyle(mine ? .white : Color.primary)
                            .background(mine ? Color(hex: "#1A5CFF") : Color.secondary.opacity(0.15),
                                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Reproducir nota de voz"))
                }
                if !message.body.isEmpty {
                    Text(message.body)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .foregroundStyle(mine ? .white : Color.primary)
                        .background(mine ? Color(hex: "#1A5CFF") : Color.secondary.opacity(0.15),
                                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                Text(message.created_at.formatted(date: .omitted, time: .shortened) + (mine && message.read_at != nil ? " · " + String(localized: "Leído") : ""))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .contextMenu {
                if !mine {
                    Button(role: .destructive) {
                        reported.insert(message.id)
                        Task { try? await cloud.flagMessage(message.id); await load() }
                    } label: { Label("Denunciar mensaje", systemImage: "flag.fill") }
                }
                if !message.body.isEmpty {
                    Button { UIPasteboard.general.string = message.body } label: { Label("Copiar", systemImage: "doc.on.doc") }
                }
            }
            if !mine { Spacer(minLength: 50) }
        }
    }

    private func load() async {
        guard !MapStore.shared.blockedDrivers.contains(otherId) else { messages = []; return }
        if let list = try? await cloud.messages(with: otherId) {
            messages = list.filter { !reported.contains($0.id) }
        }
        if messages.contains(where: { $0.from_id == otherId && $0.read_at == nil }) {
            await cloud.markRead(from: otherId)
        }
    }

    private func sendAudio(_ file: URL?) {
        guard let file else { return }
        sending = true
        error = nil
        Task {
            do {
                try await cloud.sendAudioMessage(to: otherId, file: file)
                await load()
                await cloud.refreshInbox()
            } catch {
                self.error = error.localizedDescription
            }
            try? FileManager.default.removeItem(at: file)
            sending = false
        }
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sending = true
        error = nil
        Task {
            do {
                try await cloud.sendMessage(to: otherId, body: text)
                draft = ""
                await load()
                await cloud.refreshInbox()
            } catch {
                self.error = error.localizedDescription
            }
            sending = false
        }
    }
}

/// Botón con contador para abrir la bandeja (cabecera del mapa).
struct InboxButton: View {
    @ObservedObject private var cloud = LetsGoCloud.shared
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: cloud.unseenCount > 0 ? "bell.badge.fill" : "bell.fill")
                .symbolRenderingMode(cloud.unseenCount > 0 ? .multicolor : .monochrome)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.primary)
                .frame(width: 44, height: 44)
                .overlay(alignment: .topTrailing) {
                    if cloud.unseenCount > 0 {
                        Text(cloud.unseenCount > 9 ? "9+" : "\(cloud.unseenCount)")
                            .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 5)
                            .frame(minWidth: 18, minHeight: 18)
                            .background(Color(hex: "#FF3B30"), in: Capsule())
                            .offset(x: 2, y: 2)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text(cloud.unseenCount > 0 ? "Bandeja, \(cloud.unseenCount) sin ver" : "Bandeja"))
    }
}

/// Reproduce las notas de voz del chat privado (una a la vez).
@MainActor
final class DirectAudioPlayer: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var playing: UUID?
    @Published private(set) var loading: UUID?
    private var player: AVAudioPlayer?

    func toggle(_ message: LetsGoCloud.DirectMessage) {
        if playing == message.id { stop(); return }
        stop()
        loading = message.id
        Task {
            defer { if loading == message.id { loading = nil } }
            guard let file = try? await LetsGoCloud.shared.downloadAudio(message), loading == message.id else { return }
            try? AVAudioSession.sharedInstance().setActive(true)
            guard let player = try? AVAudioPlayer(contentsOf: file) else { return }
            player.delegate = self
            player.play()
            self.player = player
            playing = message.id
        }
    }

    func stop() {
        player?.stop()
        player = nil
        playing = nil
        loading = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.playing = nil }
    }
}
