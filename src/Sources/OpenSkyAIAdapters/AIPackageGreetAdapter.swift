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
    var inventory: any InventoryPort { get }
    var mountWorld: any MountWorldPort { get }
}

struct AIPackageGreetAdapter {
    let game: any AIPackageGreetHost

    /// Asks for the conversation once the player can be greeted and the actor's present line
    /// has ended. The asking is the success, also when the opening is refused.
    func greet(_ actor: ReferenceKey, topic: Package.GreetingTopic?) -> PackageActionResult {
        guard playerCanBeGreeted, !game.audio.isSpeaking(actor)
        else { return .retry(afterSeconds: 0) }
        game.dialogueMenu.forceGreet(from: actor, topic: topic)
        return .done
    }

    /// Not in a conversation, at a crafting bench, or on a flying mount.
    private var playerCanBeGreeted: Bool {
        !game.dialogueMenu.isOpen && !game.inventory.isCrafting
            && game.mountWorld.flyingMounts.isEmpty
    }
}
