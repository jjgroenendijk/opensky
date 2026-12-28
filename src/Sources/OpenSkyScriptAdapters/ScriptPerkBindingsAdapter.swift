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

/// What `ScriptPerkBindingsAdapter` reads from the session.
@MainActor
public protocol ScriptPerkBindingsHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var containerMenu: any ContainerMenuPort { get }
    var crime: any CrimePort { get }
    var factionWorld: any FactionWorldPort { get }
    var inventory: any InventoryPort { get }
    var magic: any MagicPort { get }
    var magicWorld: any MagicWorldPort { get }
    var menuWorld: any MenuWorldPort { get }
    var perks: any PerkPort { get }
    var progression: any ProgressionPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `ScriptWorldAdapter`, over its own narrow host.
public struct ScriptPerkBindingsAdapter {
    public let game: any ScriptPerkBindingsHost
}

extension ScriptPerkBindingsAdapter {}
