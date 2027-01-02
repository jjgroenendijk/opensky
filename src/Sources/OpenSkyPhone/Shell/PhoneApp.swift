// OpenSky for iPhone. SwiftUI draws the screens around the game
// (docs/opensky/decisions/ios-app.md).

import SwiftUI
import UIKit

@main
struct PhoneApp: App {
    @UIApplicationDelegateAdaptor private var delegate: PhoneAppDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var files = GameFilesModel()
    @State private var game = PhoneGame()

    var body: some Scene {
        WindowGroup {
            Group {
                switch game.phase {
                case .start:
                    StartScreen(files: files, game: game)
                case .loading:
                    LoadScreen(game: game)
                case let .playing(run):
                    GameScreenView(
                        run: run, game: game, orientation: delegate.orientation,
                        isActive: scenePhase == .active
                    )
                    .ignoresSafeArea()
                    .statusBarHidden()
                    .persistentSystemOverlays(.hidden)
                    .defersSystemGestures(on: .all)
                }
            }
            .preferredColorScheme(.dark)
        }
    }
}

/// The game is played in landscape, and the screens around it turn with the phone.
final class PhoneAppDelegate: NSObject, UIApplicationDelegate {
    let orientation = PhoneOrientation()

    func application(
        _: UIApplication, supportedInterfaceOrientationsFor _: UIWindow?
    ) -> UIInterfaceOrientationMask {
        orientation.allowed
    }
}

final class PhoneOrientation {
    private(set) var allowed = UIInterfaceOrientationMask.allButUpsideDown

    func allow(_ orientations: UIInterfaceOrientationMask, for window: UIWindow?) {
        allowed = orientations
        window?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: orientations))
    }
}
