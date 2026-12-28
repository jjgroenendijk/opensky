// App side of the AI coordinators: packages, the AI & Navigation readout, NPC
// gait clips, and perception. It wires them into the frame loop and answers
// their ports from the session systems. See docs/opensky/core/coordinators.md.

import OpenSkyActorPresentation
import OpenSkyActorsInterface
public import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyNavigation
import OpenSkyPerception
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `AIWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol AIWorldHost: AnyObject, SendableMetatype {
    var followerCommands: any FollowerCommandPort { get }
    var audio: any AudioPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var loadingScreens: any LoadingScreenPort { get }
    var actorGraphWorld: any ActorGraphWorldPort { get }
    var combat: any CombatPort { get }
    var npcAnimation: any NPCAnimationPort { get }
    var packages: any PackagePort { get }
    var scripts: any ScriptPort { get }
    var aiRecords: (any AIRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
}

/// Every host an `AIWorldAdapter` part reads, all one object.
public typealias AIWorldHosts = AIBodyPointsHost & AIBumpsHost & AIDetectionSenseHost &
    AIGuardHost &
    AINavigationHost &
    AIPackageActsHost & AIPackageFindHost & AIPackageFoodHost &
    AIPackageGreetHost & AIPackageMovesHost & AIPackageShoutHost &
    AIPackageSituationsHost & AIPackageStateHost &
    AIPackageWeaponHost &
    AIPerceptionSenseHost & AISeatingHost & AIWorldHost & OwnerDoorLocksHost

public final class AIWorldAdapter {
    public let game: any AIWorldHost

    let frames: AIFrameSteps

    var seating: AISeatingAdapter {
        frames.seating
    }

    public var perceptionSense: AIPerceptionSenseAdapter {
        frames.perceptionSense
    }

    var navigation: AINavigationAdapter {
        frames.navigation
    }

    var packageMoves: AIPackageMovesAdapter {
        frames.packageMoves
    }

    var packageState: AIPackageStateAdapter {
        frames.packageState
    }

    var packageFood: AIPackageFoodAdapter {
        frames.packageFood
    }

    var guards: AIGuardAdapter {
        frames.guards
    }

    public var packageActs: AIPackageActsAdapter {
        frames.packageActs
    }

    public private(set) lazy var worlds = AIWorlds(self)
    public private(set) lazy var furnitureWorlds = FurnitureWorlds(self)
    public private(set) lazy var perceptionWorlds = PerceptionWorlds(self)

    public var bumps: AIBumpsAdapter {
        frames.bumps
    }

    public init(game: some AIWorldHosts) {
        self.game = game
        frames = AIFrameSteps(hosts: game)
    }

    public func packageData() -> PackageSessionData? {
        records.packageData()
    }
}

/// The AI parts over one host, and the frame steps that move NPCs, run packages and
/// perception, and seat actors.
final class AIFrameSteps {
    let hosts: any AIWorldHosts
    let cellPoints = InCellPointCache()
    let warnedStrangers = WarnedStrangers()
    let objectBoxes = ObjectBoxCentres()
    let lightMemory = DetectionLightMemory()
    var lockListPursuit = CellLockListPursuitState()

    init(hosts: any AIWorldHosts) {
        self.hosts = hosts
    }

    var seating: AISeatingAdapter {
        AISeatingAdapter(game: hosts, packageMoves: packageMoves)
    }

    var detectionSense: AIDetectionSenseAdapter {
        AIDetectionSenseAdapter(game: hosts, light: lightMemory)
    }

    var perceptionSense: AIPerceptionSenseAdapter {
        AIPerceptionSenseAdapter(
            game: hosts, detectionSense: detectionSense,
            bodyPoints: AIBodyPointsAdapter(game: hosts)
        )
    }

    var navigation: AINavigationAdapter {
        AINavigationAdapter(game: hosts)
    }

    var packageMoves: AIPackageMovesAdapter {
        AIPackageMovesAdapter(game: hosts, cellPoints: cellPoints)
    }

    var packageState: AIPackageStateAdapter {
        AIPackageStateAdapter(game: hosts, packageMoves: packageMoves)
    }

    var guards: AIGuardAdapter {
        AIGuardAdapter(game: hosts, packageMoves: packageMoves)
    }

    var flights: AIFlightAdapter {
        AIFlightAdapter(hosts: hosts, packageMoves: packageMoves, packageState: packageState)
    }

    var packageActs: AIPackageActsAdapter {
        AIPackageActsAdapter(
            game: hosts, packageMoves: packageMoves, objectBoxes: objectBoxes,
            navigation: navigation, shout: AIPackageShoutAdapter(game: hosts),
            doorLocks: OwnerDoorLocksAdapter(
                game: hosts, packageMoves: packageMoves, warned: warnedStrangers
            ),
            finder: AIPackageFindAdapter(
                game: hosts,
                references: AIPackageActsAdapter.References(
                    game: hosts, packageMoves: packageMoves, objectBoxes: objectBoxes
                )
            ),
            greeter: AIPackageGreetAdapter(game: hosts),
            weapon: AIPackageWeaponAdapter(
                game: hosts,
                references: AIPackageActsAdapter.References(
                    game: hosts, packageMoves: packageMoves, objectBoxes: objectBoxes
                )
            )
        )
    }

    var situations: AIPackageSituationsAdapter {
        AIPackageSituationsAdapter(game: hosts)
    }

    var packageFood: AIPackageFoodAdapter {
        AIPackageFoodAdapter(game: hosts)
    }

    var bumps: AIBumpsAdapter {
        AIBumpsAdapter(game: hosts)
    }
}
