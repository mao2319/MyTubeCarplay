import AVFoundation
import Combine
import UIKit
import WebKit

/// Mantiene viva la app web (YouTube, TikTok, karaoke…) al volver al inicio: sigue sonando y se controla
/// desde la barra minimizada, igual que la radio. Una sola a la vez.
@MainActor
final class WebPlayback: ObservableObject {
    static let shared = WebPlayback()

    struct Item: Identifiable, Equatable {
        let id = UUID()
        let app: LinkedApp
        let startURL: URL?
        let appleMusicURL: URL?

        func matches(_ app: LinkedApp, _ startURL: URL?) -> Bool { self.app.id == app.id && self.startURL == startURL }
    }

    struct MediaState: Decodable, Equatable {
        var playing = false
        /// Hay un video o audio empezado (aunque esté en pausa).
        var started = false
        var title = ""
    }

    /// Lo que se muestra en la barra minimizada (nil = pantalla completa o nada).
    @Published private(set) var minimized: Item?
    @Published private(set) var state = MediaState()

    var isPlaying: Bool { session != nil && state.playing }

    private var session: WebSession?
    private var item: Item?
    private var poll: Task<Void, Never>?

    /// Sesión para la pantalla completa: la que ya sonaba, si es la misma app y enlace; si no, una nueva.
    func open(_ app: LinkedApp, startURL: URL?, appleMusicURL: URL?) -> WebSession {
        if let session, let item, item.matches(app, startURL) { return session }
        session?.tearDown()
        session?.webView.removeFromSuperview()
        let fresh = WebSession(app: app, startURL: startURL)
        session = fresh
        item = Item(app: app, startURL: startURL, appleMusicURL: appleMusicURL)
        return fresh
    }

    /// La pantalla completa está visible.
    func didExpand(_ shown: WebSession) {
        guard shown === session else { return }
        minimized = nil
        startPolling()
    }

    /// Se cerró la pantalla completa: si hay algo empezado queda en la barra; si no, se cierra.
    func minimize(_ closing: WebSession) {
        guard closing === session, let item else {
            closing.tearDown()
            return
        }
        keepInWindow(closing.webView)
        Task {
            await refreshState()
            guard closing === session else { return }
            if state.started { minimized = item } else { close() }
        }
    }

    func togglePlayback() {
        session?.togglePlayback()
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            await refreshState()
        }
    }

    /// Al empezar la radio, un juego o CarPlay.
    func pause() {
        guard session != nil else { return }
        session?.pauseMedia()
        state.playing = false
        updateAudioSession()
    }

    func close() {
        poll?.cancel()
        poll = nil
        session?.tearDown()
        session?.webView.removeFromSuperview()
        session = nil
        item = nil
        minimized = nil
        state = MediaState()
        updateAudioSession()
    }

    // MARK: - Estado

    private func startPolling() {
        guard poll == nil else { return }
        poll = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshState()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func refreshState() async {
        guard let current = session else { return }
        let fresh = await current.mediaState()
        guard current === session, fresh != state else { return }
        state = fresh
        updateAudioSession()
    }

    /// Mientras suena la web, la voz del mapa y del asistente se mezcla en vez de cortarla.
    private func updateAudioSession() {
        guard AudioSessionManager.mixesWithWeb != isPlaying else { return }
        AudioSessionManager.mixesWithWeb = isPlaying
        if AVAudioSession.sharedInstance().category == .playback { AudioSessionManager.configure() }
    }

    /// Fuera de una ventana iOS detiene la web: queda detrás de la interfaz.
    private func keepInWindow(_ webView: WKWebView) {
        let window = UIApplication.shared.connectedScenes
            .filter { $0.session.role == .windowApplication }
            .compactMap { ($0 as? UIWindowScene)?.keyWindow ?? ($0 as? UIWindowScene)?.windows.first }
            .first
        guard let window else { return }
        webView.removeFromSuperview()
        webView.frame = window.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.insertSubview(webView, at: 0)
    }
}
