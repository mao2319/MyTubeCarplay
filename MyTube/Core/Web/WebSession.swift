import Combine
import UIKit
import WebKit

/// Un WKWebView configurado para reproducir video en línea, con ecualizador inyectado.
/// Se usa tanto en el iPhone como en la ventana de CarPlay.
@MainActor
final class WebSession: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, UIGestureRecognizerDelegate {
    let app: LinkedApp
    let webView: WKWebView

    @Published private(set) var canGoBack = false
    @Published private(set) var isLoading = true

    /// Se llama cuando el usuario toca el contenido (para mostrar los controles).
    var onUserInteraction: (() -> Void)?

    private var cancellables = Set<AnyCancellable>()

    static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    init(app: LinkedApp, startURL: URL? = nil) {
        self.app = app

        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = true
        config.websiteDataStore = SessionVault.shared.dataStore(for: app)
        config.preferences.isElementFullscreenEnabled = true
        config.defaultWebpagePreferences.preferredContentMode = app.useDesktopMode ? .desktop : .mobile
        config.userContentController.addUserScript(WKUserScript(
            source: EqualizerScript.source(initial: AppSettings.shared.equalizer),
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: false
        ))

        webView = WKWebView(frame: .zero, configuration: config)
        super.init()

        webView.customUserAgent = app.useDesktopMode ? nil : Self.mobileUserAgent
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        #if DEBUG
        webView.isInspectable = true
        #endif

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        webView.addGestureRecognizer(tap)

        webView.publisher(for: \.canGoBack).receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.canGoBack = $0 }.store(in: &cancellables)
        webView.publisher(for: \.isLoading).receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.isLoading = $0 }.store(in: &cancellables)
        AppSettings.shared.$equalizer.dropFirst()
            .sink { [weak self] settings in
                self?.webView.evaluateJavaScript(EqualizerScript.updateCall(settings), completionHandler: nil)
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)
            .sink { [weak self] _ in self?.backupSession() }
            .store(in: &cancellables)

        // Restaurar la sesión guardada antes de la primera carga.
        let firstURL = startURL ?? app.url
        Task { [weak self] in
            await SessionVault.shared.restoreIfNeeded(for: app)
            self?.webView.load(URLRequest(url: firstURL))
        }
    }

    private var backupTask: Task<Void, Never>?

    /// Guarda la sesión (con un pequeño retardo para agrupar navegaciones seguidas).
    func backupSession(after delay: Duration = .zero) {
        backupTask?.cancel()
        let app = self.app
        backupTask = Task {
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            await SessionVault.shared.backup(for: app)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        backupSession(after: .seconds(2))
    }

    var currentURL: URL? { webView.url }

    func goBack() { if webView.canGoBack { webView.goBack() } }
    func reload() { webView.reload() }
    func goHome() { webView.load(URLRequest(url: app.url)) }

    func pauseMedia() {
        webView.evaluateJavaScript("document.querySelectorAll('video,audio').forEach(function(m){m.pause()});",
                                   completionHandler: nil)
    }

    func togglePlayback() {
        webView.evaluateJavaScript("""
            (function(){var all=[].slice.call(document.querySelectorAll('video,audio'));
            var on=all.filter(function(m){return !m.paused&&!m.ended});
            if(on.length){on.forEach(function(m){m.pause()});return}
            var m=all.filter(function(m){return m.currentTime>0})[0]||all[0]; if(m) m.play();})();
            """, completionHandler: nil)
    }

    /// ¿Suena algo?, ¿hay algo empezado? y su título.
    func mediaState() async -> WebPlayback.MediaState {
        let script = """
            (function(){var all=[].slice.call(document.querySelectorAll('video,audio'));
            var meta=navigator.mediaSession&&navigator.mediaSession.metadata;
            return JSON.stringify({playing:all.some(function(m){return !m.paused&&!m.ended&&m.readyState>2}),
            started:all.some(function(m){return m.currentTime>0&&!m.ended}),
            title:String((meta&&meta.title)||document.title||'').slice(0,120)});})()
            """
        let value = try? await webView.evaluateJavaScript(script)
        guard let text = value as? String, let state = try? JSONDecoder().decode(WebPlayback.MediaState.self, from: Data(text.utf8)) else { return .init() }
        return state
    }

    /// Imagen en imagen del sistema: el video sigue fuera de la app si el sitio lo permite.
    func togglePictureInPicture() {
        webView.evaluateJavaScript("""
            (function(){var v=document.querySelector('video'); if(!v||!v.webkitSupportsPresentationMode||!v.webkitSupportsPresentationMode('picture-in-picture')) return;
            v.webkitSetPresentationMode(v.webkitPresentationMode==='picture-in-picture'?'inline':'picture-in-picture');})();
            """, completionHandler: nil)
    }

    /// Adelanta o retrocede el video (controles nativos).
    func seek(by seconds: Double) {
        webView.evaluateJavaScript("""
            (function(){var v=document.querySelector('video'); if(!v) return; v.currentTime=Math.max(0, v.currentTime + (\(seconds)));})();
            """, completionHandler: nil)
    }

    /// Hace clic en el elemento que está en el centro de la vista (cursor de CarPlay).
    func clickCenter() {
        webView.evaluateJavaScript("""
            (function(){var el=document.elementFromPoint(innerWidth/2, innerHeight/2);
            if(el){el.dispatchEvent(new MouseEvent('click',{bubbles:true,cancelable:true,view:window})); if(el.focus) el.focus();}})();
            """, completionHandler: nil)
    }

    func scroll(by delta: CGPoint) {
        let scrollView = webView.scrollView
        let maxX = max(0, scrollView.contentSize.width - scrollView.bounds.width)
        let maxY = max(0, scrollView.contentSize.height - scrollView.bounds.height)
        let target = CGPoint(x: min(max(0, scrollView.contentOffset.x + delta.x), maxX),
                             y: min(max(0, scrollView.contentOffset.y + delta.y), maxY))
        scrollView.setContentOffset(target, animated: false)
    }

    func tearDown() {
        backupSession()
        pauseMedia()
        webView.stopLoading()
        cancellables.removeAll()
    }

    @objc private func handleTap() { onUserInteraction?() }

    nonisolated func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                                       shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    // Abrir enlaces target=_blank en el mismo WebView.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }
}
