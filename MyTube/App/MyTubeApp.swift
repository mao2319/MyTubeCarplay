import SwiftUI
import AVFoundation

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Orientaciones permitidas en el iPhone. El inicio va en vertical; el reproductor gira libremente.
    static var orientationLock: UIInterfaceOrientationMask = .portrait

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        AudioSessionManager.configure()
        Task { @MainActor in
            _ = PurchaseStore.shared
            await KnowledgeSync.shared.syncIfNeeded()
            await RemoteConfigStore.shared.sync()
            MyTubeShortcuts.updateAppShortcutParameters()
        }
        return true
    }

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in NotificationManager.shared.didRegister(token: deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        // Sin la capacidad de notificaciones push (cuenta gratuita o sideload) el registro falla: se ignora.
    }

    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        AppDelegate.orientationLock
    }
}

@main
struct MyTubeApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var catalog = AppCatalogStore.shared
    @StateObject private var settings = AppSettings.shared
    @StateObject private var radio = RadioPlayer.shared
    @StateObject private var directory = RadioDirectory.shared
    @StateObject private var carPlay = CarPlayCoordinator.shared

    var body: some Scene {
        WindowGroup {
            ZStack {
                HomeView()
                    .environmentObject(catalog)
                    .environmentObject(settings)
                    .environmentObject(radio)
                    .environmentObject(directory)
                    .environmentObject(carPlay)
                if showSplash {
                    SplashView()
                        .transition(.opacity.combined(with: .scale(scale: 1.04)))
                        .zIndex(1)
                }
            }
            // Invitación a una sala de radio: letsgomycar://sala/LGM-7K4P → Radio › Salas con el código.
            .onOpenURL { url in
                guard url.scheme == "letsgomycar", url.host == "sala",
                      let code = url.pathComponents.dropFirst().first, !code.isEmpty else { return }
                RadioRoomsStore.shared.pendingInvite = code
                LaunchRouter.shared.route(.radioPhone)
            }
            .task {
                // Transición breve (no bloquea): Apple desaconseja esperas artificiales en el arranque.
                try? await Task.sleep(for: .milliseconds(800))
                withAnimation(.easeOut(duration: 0.35)) { showSplash = false }
                // Miembro de una sala privada con seguimiento de flota: su sala lo ve desde que abre la app.
                let rooms = RadioRoomsStore.shared
                if rooms.isInPrivateRoom, rooms.backgroundTracking {
                    LetsGoCloud.shared.start()
                    NavigationEngine.shared.refreshBackgroundMode()
                }
            }
        }
    }

    @State private var showSplash = true
}

/// Continúa la pantalla de lanzamiento (mismo fondo e icono) con un brillo tornasol y el nombre,
/// y se desvanece hacia el inicio.
struct SplashView: View {
    @State private var appear = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color("LaunchBackground").ignoresSafeArea()
            if !reduceMotion {
                IridescentBorder(cornerRadius: 46, lineWidth: 5)
                    .frame(width: 196, height: 196)
                    .blur(radius: 10)
                    .opacity(appear ? 0.9 : 0)
            }
            VStack(spacing: 18) {
                Image("LaunchLogo")
                    .resizable()
                    .frame(width: 180, height: 180)
                    .shadow(color: .black.opacity(0.4), radius: 20, y: 10)
                    .scaleEffect(appear ? 1 : 0.96)
                Text("Lets Go MyCar")
                    .font(.system(size: 28, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .opacity(appear ? 1 : 0)
                    .offset(y: appear ? 0 : 8)
            }
            .offset(y: 23) // centra el logo igual que la pantalla de lanzamiento
        }
        .onAppear { withAnimation(.easeOut(duration: 0.45)) { appear = true } }
        .accessibilityHidden(true)
    }
}

enum OrientationController {
    @MainActor
    static func lock(_ mask: UIInterfaceOrientationMask) {
        AppDelegate.orientationLock = mask
        let scenes = UIApplication.shared.connectedScenes
            .filter { $0.session.role == .windowApplication }
            .compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
            scene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }
}

enum AudioSessionManager {
    /// Suena una app web minimizada: la voz se mezcla con ella en vez de detenerla.
    nonisolated(unsafe) static var mixesWithWeb = false

    static func configure() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: mixesWithWeb ? [.mixWithOthers] : [])
    }

    static func activate() {
        try? AVAudioSession.sharedInstance().setActive(true)
    }
}
