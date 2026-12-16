import SwiftUI

/// Chat de texto en vivo de la sala de la Radio (pública de la ciudad o privada).
/// Lo nuevo llega al instante por el canal de datos de la radio; la base guarda las últimas 24 h.
struct RadioChatSheet: View {
    @ObservedObject var radio: WalkieTalkieStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var sending = false
    @State private var error: String?
    @FocusState private var focused: Bool

    /// Respuestas de un toque: en el carro se escribe lo menos posible.
    private var quick: [String] {
        radio.room != nil
            ? [String(localized: "Voy en camino"), String(localized: "Ya llegué"), String(localized: "Entrega lista"),
               String(localized: "Tráfico pesado"), String(localized: "¿Alguien cerca?")]
            : [String(localized: "Tráfico pesado"), String(localized: "Vía despejada"), String(localized: "¿Alguien cerca?"),
               String(localized: "Gracias por el aviso")]
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            Text(radio.room != nil
                                 ? String(localized: "Solo los miembros de la sala ven estos mensajes. Se borran a las 24 horas.")
                                 : String(localized: "Los conductores de \(radio.city.name) ven estos mensajes. Se borran a las 24 horas. Nunca compartas datos personales."))
                                .font(.caption).foregroundStyle(RadioPalette.muted).multilineTextAlignment(.center)
                                .padding(.vertical, 12).padding(.horizontal, 24)
                            if radio.chat.isEmpty {
                                VStack(spacing: 8) {
                                    Image(systemName: "bubble.left.and.bubble.right").font(.system(size: 34))
                                    Text("Aún no hay mensajes. Escribe el primero o toca una respuesta rápida.")
                                        .font(.subheadline).multilineTextAlignment(.center)
                                }
                                .foregroundStyle(RadioPalette.muted)
                                .padding(.top, 40).padding(.horizontal, 32)
                            }
                            ForEach(radio.chat) { message in row(message).id(message.id) }
                        }
                        .padding(.horizontal, 12)
                    }
                    .onAppear { if let last = radio.chat.last { proxy.scrollTo(last.id, anchor: .bottom) } }
                    .onChange(of: radio.chat.count) { _, _ in
                        if let last = radio.chat.last { withAnimation { proxy.scrollTo(last.id, anchor: .bottom) } }
                    }
                }
                composer
            }
            .background(RadioPalette.graphite.ignoresSafeArea())
            .navigationTitle(radio.channelName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title3) }
                        .tint(RadioPalette.muted)
                        .accessibilityLabel(Text("Cerrar"))
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .onAppear { radio.chatOpen = true }
        .onDisappear { radio.chatOpen = false }
        .task { await radio.loadChat() }
    }

    private var composer: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quick, id: \.self) { text in
                        Button(text) { send(text) }
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(RadioPalette.card, in: Capsule())
                            .disabled(sending)
                    }
                }
                .padding(.horizontal, 12)
            }
            if let error {
                Text(error).font(.footnote).foregroundStyle(RadioPalette.red).padding(.horizontal)
            }
            HStack(spacing: 8) {
                TextField("Escribe a la sala", text: $draft, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit { send(draft) }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(RadioPalette.slate, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                Button { send(draft) } label: {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(RadioPalette.green, in: Circle())
                }
                .disabled(sending || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel(Text("Enviar"))
            }
            .padding(.horizontal, 10)
        }
        .padding(.vertical, 10)
        .background(RadioPalette.slate.opacity(0.6))
    }

    private func row(_ message: LetsGoCloud.ChannelMessage) -> some View {
        let mine = message.author_id == radio.myId
        return HStack(alignment: .bottom, spacing: 8) {
            if mine { Spacer(minLength: 48) } else {
                DriverAvatarView(avatar: message.author_avatar.isEmpty ? "f:person" : message.author_avatar, size: 28)
            }
            VStack(alignment: mine ? .trailing : .leading, spacing: 3) {
                if !mine {
                    Text(message.author_name).font(.caption.weight(.bold)).foregroundStyle(RadioPalette.orange)
                }
                Text(message.body)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(mine ? RadioPalette.green : RadioPalette.card,
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                Text(message.created_at.formatted(date: .omitted, time: .shortened))
                    .font(.caption2).foregroundStyle(RadioPalette.muted)
            }
            .contextMenu {
                Button { UIPasteboard.general.string = message.body } label: { Label("Copiar", systemImage: "doc.on.doc") }
                if !mine {
                    Button(role: .destructive) { Task { await radio.reportChat(message) } } label: {
                        Label("Denunciar mensaje", systemImage: "flag.fill")
                    }
                    Button(role: .destructive) {
                        MapStore.shared.block(message.author_id)
                        Task { await radio.loadChat() }
                    } label: { Label("Bloquear a \(message.author_name)", systemImage: "hand.raised.fill") }
                }
            }
            if !mine { Spacer(minLength: 48) }
        }
        .accessibilityElement(children: .combine)
    }

    private func send(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !sending else { return }
        sending = true
        error = nil
        Task {
            do {
                try await radio.sendChat(clean)
                if clean == draft.trimmingCharacters(in: .whitespacesAndNewlines) { draft = "" }
            } catch {
                self.error = error.localizedDescription
            }
            sending = false
        }
    }
}
