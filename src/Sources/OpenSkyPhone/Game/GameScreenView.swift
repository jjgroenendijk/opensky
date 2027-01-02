// Puts a running game inside the SwiftUI screens.

import OpenSkyPlay
import SwiftUI

struct GameScreenView: UIViewControllerRepresentable {
    let run: GameRun
    let game: PhoneGame
    let orientation: PhoneOrientation
    let isActive: Bool

    func makeUIViewController(context _: Context) -> PhoneGameViewController {
        PhoneGameViewController(run: run, game: game, orientation: orientation)
    }

    func updateUIViewController(_ controller: PhoneGameViewController, context _: Context) {
        controller.setActive(isActive)
    }

    static func dismantleUIViewController(
        _ controller: PhoneGameViewController,
        coordinator _: ()
    ) {
        controller.finish()
    }
}
