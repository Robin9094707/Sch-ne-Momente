import SwiftUI
import UIKit

/// iOS 27 verbindet externe Bildschirme nur noch, wenn die App ein Scene-Accessory anmeldet.
/// Diese unsichtbare Ansicht hält die Anmeldung, solange die App geöffnet ist.
struct ExternalDisplayRegistrar: UIViewControllerRepresentable {
    final class Controller: UIViewController {
        private var registration: UISceneAccessoryRegistration?
        override func viewDidLoad() {
            super.viewDidLoad()
            view.backgroundColor = .clear
            view.isUserInteractionEnabled = false
            let configuration = UISceneConfiguration(name: nil, sessionRole: .windowExternalDisplayNonInteractive)
            configuration.delegateClass = TVSceneDelegate.self
            registration = registerSceneAccessory(.externalNonInteractive(sceneConfiguration: configuration))
        }
    }
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ c: Controller, context: Context) {}
}

final class TVSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        scene.screen.overscanCompensation = .none
        let window = UIWindow(windowScene: scene)
        window.backgroundColor = .black
        window.rootViewController = UIHostingController(rootView: TVRootView().environment(AppModel.shared))
        window.isHidden = false
        self.window = window
        let native = scene.screen.nativeBounds.size
        AppModel.shared.tv = CGSize(width: max(native.width, native.height), height: min(native.width, native.height))
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        window = nil
        AppModel.shared.tv = nil
    }
}
