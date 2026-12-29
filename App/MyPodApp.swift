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
                .environment(\.locale, Format.locale)
                .environment(\.layoutDirection, .rightToLeft)
                .onOpenURL { delegate.model.open($0) }
        }
        .onChange(of: phase, initial: true) { delegate.model.sceneChanged(to: phase) }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Here rather than in the scene, because iOS can start the app for its play button without showing it.
    private(set) lazy var model: AppModel = {
        #if DEBUG
        Demo.prepareIfAsked()
        #endif
        let model = AppModel()
        #if DEBUG
        Demo.run(in: model)
        #endif
        return model
    }()

    func application(_ application: UIApplication, willFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        _ = model
        return true
    }
}
