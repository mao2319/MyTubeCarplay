import SwiftUI
import WebKit

/// Reproductor a pantalla completa en horizontal, con borde tornasol y botón para volver al Home.
struct WebPlayerView: View {
    let app: LinkedApp
    /// Karaoke: enlace a la canción en Apple Music (allí se puede activar Apple Music Sing).
    var appleMusicURL: URL?

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var carPlay: CarPlayCoordinator
    @Environment(\.dismiss) private var dismiss
    @StateObject private var session: WebSession
    @State private var controlsVisible = true
    @State private var hideTask: Task<Void, Never>?
    @ObservedObject private var driving = DrivingState.shared

    init(app: LinkedApp, startURL: URL? = nil, appleMusicURL: URL? = nil) {
        self.app = app
        self.appleMusicURL = appleMusicURL
        _session = StateObject(wrappedValue: WebPlayback.shared.open(app, startURL: startURL, appleMusicURL: appleMusicURL))
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()

            IridescentFrame(enabled: settings.iridescentBorder) {
                WebViewContainer(webView: session.webView)
            }
            .ignoresSafeArea()

            if session.isLoading {
                ProgressView()
                    .tint(.white)
                    .controlSize(.large)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
            }

            // Carro en movimiento: la imagen se tapa y el audio sigue (seguridad y normas de Apple).
            if app.isVideo && driving.restrictsTouch {
                DrivingVideoShield(driving: driving) { dismiss() }
                    .transition(.opacity)
                    .zIndex(2)
            }

            controls
                .opacity(controlsVisible ? 1 : 0)
                .allowsHitTesting(controlsVisible)
                .accessibilityHidden(!controlsVisible)
                .animation(.easeInOut(duration: 0.25), value: controlsVisible)

            showControlsButton
                .opacity(controlsVisible ? 0 : 1)
                .allowsHitTesting(!controlsVisible)
                .accessibilityHidden(controlsVisible)
                .animation(.easeInOut(duration: 0.25), value: controlsVisible)
        }
        .animation(.easeInOut(duration: 0.3), value: driving.restrictsTouch)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .onAppear {
            OrientationController.lock(.allButUpsideDown) // sigue la rotación del iPhone
            if app.isVideo { driving.beginWatching() }
            RadioPlayer.shared.pause()
            WebPlayback.shared.didExpand(session)
            session.onUserInteraction = { showControls() }
            scheduleHide()
        }
        .onDisappear {
            // Si algo suena, sigue en la barra del inicio.
            session.onUserInteraction = nil
            if app.isVideo { driving.endWatching() }
            WebPlayback.shared.minimize(session)
            OrientationController.lock(.portrait)
        }
    }

    /// Todos los controles en una barra de vidrio líquido; si no caben (vertical), se desliza a los lados.
    private var controls: some View {
        HStack(spacing: 0) {
            GlassButton(systemImage: "chevron.down", label: "Minimizar") { dismiss() }
            Divider().frame(height: 24).padding(.horizontal, 4)
            ViewThatFits(in: .horizontal) {
                actionButtons
                ScrollView(.horizontal, showsIndicators: false) { actionButtons }
            }
            Divider().frame(height: 24).padding(.horizontal, 4)
            // Cerrar (detiene la reproducción) a la derecha; «Minimizar» la deja sonando.
            GlassButton(systemImage: "xmark", label: "Cerrar") {
                WebPlayback.shared.close()
                dismiss()
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .environment(\.colorScheme, .dark)
        .background(Color.black.opacity(0.35), in: Capsule())
        .liquidGlass(in: Capsule())
        .clipShape(Capsule())
        .frame(maxWidth: 620)
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .simultaneousGesture(DragGesture(minimumDistance: 1).onChanged { _ in scheduleHide() })
    }

    private var actionButtons: some View {
        HStack(spacing: 2) {
            GlassButton(systemImage: "chevron.backward", label: "Atrás") { session.goBack() }
                .disabled(!session.canGoBack)
                .opacity(session.canGoBack ? 1 : 0.4)
            GlassButton(systemImage: "arrow.clockwise", label: "Recargar") { session.reload() }
            GlassButton(systemImage: "gobackward.10", label: "Retroceder 10 segundos") { session.seek(by: -10) }
            GlassButton(systemImage: "playpause.fill", label: "Reproducir o pausar") { session.togglePlayback() }
            GlassButton(systemImage: "goforward.10", label: "Adelantar 10 segundos") { session.seek(by: 10) }
            GlassButton(systemImage: "pip.enter", label: "Imagen en imagen") { session.togglePictureInPicture() }
            if let url = session.currentURL {
                ShareLink(item: url) {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(Text("Compartir"))
            }
            if let appleMusicURL {
                GlassButton(systemImage: "music.note", label: "Abrir en Apple Music") {
                    session.pauseMedia()
                    UIApplication.shared.open(appleMusicURL)
                }
            }
            if carPlay.isConnected {
                GlassButton(systemImage: "car.fill", label: "Ver en CarPlay") {
                    carPlay.open(app, url: session.currentURL, karaoke: appleMusicURL != nil)
                    session.pauseMedia()
                    dismiss()
                }
            }
        }
    }

    /// Cuando la barra se oculta queda este botón para volver a mostrarla.
    private var showControlsButton: some View {
        Button { showControls() } label: {
            Image(systemName: "chevron.down")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 30)
                .background(Color.black.opacity(0.35), in: Capsule())
                .liquidGlass(in: Capsule())
                .contentShape(Capsule())
        }
        .environment(\.colorScheme, .dark)
        .padding(.top, 6)
        .accessibilityLabel(Text("Mostrar controles"))
    }

    private func showControls() {
        controlsVisible = true
        scheduleHide()
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            controlsVisible = false
        }
    }
}

struct GlassButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(Text(label))
    }
}

struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    /// La web va dentro de un contenedor: al cerrar la pantalla, SwiftUI quita el contenedor y la web puede seguir viva.
    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        webView.removeFromSuperview()
        webView.frame = container.bounds
        webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(webView)
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

/// Barra minimizada de la app web que sigue sonando.
struct WebMiniBar: View {
    @ObservedObject private var playback = WebPlayback.shared
    let expand: (WebPlayback.Item) -> Void

    var body: some View {
        if let item = playback.minimized {
            HStack(spacing: 12) {
                Button { expand(item) } label: {
                    HStack(spacing: 12) {
                        AppIconView(app: item.app, size: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(playback.state.title.isEmpty ? item.app.displayName : playback.state.title)
                                .font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(item.app.displayName).font(.caption).foregroundStyle(Color.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(Text("Abre el reproductor"))
                Button { playback.togglePlayback() } label: {
                    Image(systemName: playback.state.playing ? "pause.fill" : "play.fill")
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .contentTransition(.symbolEffect(.replace))
                }
                .accessibilityLabel(Text(playback.state.playing ? "Pausar" : "Reproducir"))
                Button { playback.close() } label: {
                    Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 36, height: 44)
                }
                .accessibilityLabel(Text("Detener"))
            }
            .foregroundStyle(Color.primary)
            .padding(.leading, 10)
            .padding(.trailing, 6)
            .padding(.vertical, 8)
            .liquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }
}
