import OpenSkyActorPresentation
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyEffects
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScripting
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWeather
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `ScriptActorBindingsAdapter` reads from the session.
@MainActor
public protocol ScriptActorBindingsHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    var aiWorld: any AIWorldPort { get }
    var combat: any CombatPort { get }
    var crime: any CrimePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var menuScreens: any MenuScreensPort { get }
    var packages: any PackagePort { get }
    var perception: any PerceptionPort { get }
    var ragdoll: any RagdollPort { get }
    var runtimeStateWorld: any RuntimeStateWorldPort { get }
    var streamer: any CellStreamerPort { get }
}

/// What a reset or a calmed actor touches beside `ScriptActorBindingsHost`.
@MainActor
public protocol ScriptActorResetHost: AnyObject, SendableMetatype {
    var factions: any FactionPort { get }
    var inventory: any InventoryPort { get }
}

/// Part of `ScriptWorldAdapter`, over its own narrow hosts.
public struct ScriptActorBindingsAdapter {
    public let game: any ScriptActorBindingsHost
    let resets: any ScriptActorResetHost
    public let skyBindings: ScriptSkyBindingsAdapter
    public let physicsBindings: ScriptPhysicsBindingsAdapter
}

extension ScriptActorBindingsAdapter {}
