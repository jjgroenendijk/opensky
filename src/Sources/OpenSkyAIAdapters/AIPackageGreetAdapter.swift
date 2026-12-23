// How a package's greeting reaches the dialogue menu
// (docs/skyrim/ai/force-greet-procedure.md#the-step).

import OpenSkyAIPackages
import OpenSkyFormatsESM
public import OpenSkySessionInterface
import OpenSkyWorldInterface

/// What `AIPackageGreetAdapter` reads from the session.
@MainActor
public protocol AIPackageGreetHost: AnyObject, SendableMetatype {
    var audio: any AudioPort { get }
    var dialogueMenu: any DialogueMenuPort { get }
}

struct AIPackageGreetAdapter {
    let game: any AIPackageGreetHost

    /// Asks for the conversation once the player is in none and the actor's present line
    /// has ended. The asking is the success, also when the opening is refused.
    func greet(_ actor: ReferenceKey, topic: Package.GreetingTopic?) -> PackageActionResult {
        guard !game.dialogueMenu.isOpen, !game.audio.isSpeaking(actor)
        else { return .retry(afterSeconds: 0) }
        game.dialogueMenu.forceGreet(from: actor, topic: topic)
        return .done
    }
}
