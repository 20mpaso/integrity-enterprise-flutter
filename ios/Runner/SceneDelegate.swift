import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
    override func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let response = connectionOptions.notificationResponse { IOSNotifications.shared.noteTap(response) }
        super.scene(scene, willConnectTo: session, options: connectionOptions)
    }
    override func sceneDidEnterBackground(_ scene: UIScene) {
        super.sceneDidEnterBackground(scene)
        IOSNotifications.shared.schedule()
    }
}
