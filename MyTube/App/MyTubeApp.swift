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
            HomeView()
                .environmentObject(catalog)
                .environmentObject(settings)
                .environmentObject(radio)
                .environmentObject(directory)
                .environmentObject(carPlay)
        }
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
    static func configure() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
    }

    static func activate() {
        try? AVAudioSession.sharedInstance().setActive(true)
    }
}
