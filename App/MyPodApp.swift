import SwiftUI

@main
struct MyPodApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(delegate.model)
                .environment(delegate.model.player)
                .environment(delegate.model.library)
                .environment(delegate.model.settings)
                .environment(delegate.model.downloads)
                .environment(\.locale, Format.locale)
                .environment(\.layoutDirection, .rightToLeft)
                .preferredColorScheme(delegate.model.settings.appearance.scheme)
                .onOpenURL { delegate.model.open($0) }
        }
        .onChange(of: phase, initial: true) { delegate.model.sceneChanged(to: phase) }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Here rather than in the scene, because the Dynamic Island can start the app without showing it.
    private(set) var model: AppModel!

    func application(_ application: UIApplication, willFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        #if DEBUG
        Demo.prepareIfAsked()
        #endif
        model = AppModel()
        #if DEBUG
        Demo.run(in: model)
        #endif
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        model.downloads.whenDone = completionHandler
    }
}
