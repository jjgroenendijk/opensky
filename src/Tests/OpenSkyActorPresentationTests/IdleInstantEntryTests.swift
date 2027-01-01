// The instant entry: the activate tree runs once and its idle seats the actor at once
// (docs/skyrim/world/furniture-instant-entry.md).

import Foundation
@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldInterface
import Testing

@MainActor
struct IdleInstantEntryTests {
    private static let dragon = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x32DB7)
    private static let perch = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x6CF54)

    /// The coordinator holds its world weakly.
    private let world = PairedIdleWorld()

    private func idles(activateIdle: Bool, plansAtOnce: Bool = false) throws -> IdleCoordinator {
        var records = [
            ESMFixture.recordBytes("AACT", formID: 0x08, fields: [
                ("EDID", ESMFixture.zstring("ActionActivate"))
            ])
        ]
        records.append(ESMFixture.recordBytes("IDLE", formID: 0x11, fields: [
            ("EDID", ESMFixture.zstring("IdleLuteStart")),
            ("DNAM", ESMFixture.zstring(PairedIdleWorld.master)),
            ("ENAM", ESMFixture.zstring("IdleLuteStart")),
            ("DATA", ESMFixture.u8(0, 0, 1, 0) + ESMFixture.u16(0))
        ]))
        if activateIdle {
            records.append(ESMFixture.recordBytes("IDLE", formID: 0x10, fields: [
                ("EDID", ESMFixture.zstring("EnterTowerAttackInstant")),
                ("ENAM", ESMFixture.zstring("EnterPerchTowerAttackInstant")),
                ("DNAM", ESMFixture.zstring(PairedIdleWorld.master)),
                ("ANAM", ESMFixture.u32(0x08, 0)),
                ("DATA", ESMFixture.u8(0, 0, 0, 0) + ESMFixture.u16(0))
            ]))
        }
        let store = try IdleStore(plugins: [("Base.esm", ESMFixture.plugin(records: records))])
        let data = IdleSessionData(
            store: store, files: InMemoryFileSource(),
            clips: ActorClipLoader(worker: ImmediateAssetLoadWorker { _ in
                let spline = try BehaviorFixture.splineClip(boneIndex: 0)
                return ActorAnimationClip(
                    skeleton: BehaviorProjectFixture.rig, animation: spline.animation,
                    binding: spline.binding
                )
            }),
            conditionFunctions: .empty,
            planWorker: plansAtOnce ? ImmediateAssetLoadWorker(load: IdlePlaybackResolver.planLoad(
                files: InMemoryFileSource(), animatedObjects: store.animatedObjects
            )) : nil
        )
        return IdleCoordinator(world: world, data: data)
    }

    private static let use = FurnitureUse(
        sitState: .loading, animationType: 0, entry: 0, furniture: perch
    )

    @Test func theActivateIdleSeatsTheActorAtOnce() throws {
        let idles = try idles(activateIdle: true)
        #expect(idles.enterFurnitureInstantly(Self.dragon, use: Self.use))
        let seated = try #require(idles.furnitureUses[Self.dragon])
        #expect(seated.sitState == .sitting)
        #expect(!seated.isQuickEntry, "the quick flag is cleared after the entry")
        #expect(seated.furniture == Self.perch)
    }

    /// The idle does not ask for `IsExitingInstant`, so it would carry the actor out of a
    /// seat it already left.
    @Test func anInstantExitPlaysNoOrdinaryExitIdle() throws {
        let idles = try idles(activateIdle: true)
        #expect(idles.enterFurnitureInstantly(Self.dragon, use: Self.use))
        #expect(idles.leaveFurniture(Self.dragon, exit: .instant) == nil)
        #expect(idles.furnitureUses[Self.dragon]?.sitState == .readyToStand)
    }

    /// `GetSitting` reads 0 at once, with no second of standing up.
    @Test func aForgottenSeatLeavesNoStandUpTime() throws {
        let idles = try idles(activateIdle: true)
        #expect(idles.enterFurnitureInstantly(Self.dragon, use: Self.use))
        idles.leaveFurniture(Self.dragon, exit: .instant)
        idles.forgetFurniture(Self.dragon)
        #expect(idles.furnitureUses[Self.dragon] == nil)
        #expect(idles.standingUntil[Self.dragon] == nil)
    }

    /// The walk asks for the clips of the entry, and changes nothing about the actor.
    @Test func theWalkToASeatAsksForItsClips() throws {
        let idles = try idles(activateIdle: true)
        #expect(idles.planFurniture(Self.dragon, uses: [Self.use]) == Self.use)
        #expect(idles.planFurniture(Self.dragon, uses: []) == nil)
        #expect(world.preparedFurniture == ["EnterPerchTowerAttackInstant", nil])
        #expect(idles.furnitureUses[Self.dragon] == nil)
    }

    /// The walk to a seat needs each passing entry with the motion of its clip.
    @Test func theEntriesOfASeatWaitForTheirMotion() throws {
        let idles = try idles(activateIdle: true, plansAtOnce: true)
        #expect(idles.furnitureEntries(Self.dragon, uses: [Self.use]) == nil, "it is asked for")
        idles.drainLoads()
        let entries = try #require(idles.furnitureEntries(Self.dragon, uses: [Self.use]))
        #expect(entries.map(\.use) == [Self.use])
        #expect(entries.first?.motion == nil, "no animation data names its clip")
        #expect(idles.furnitureUses[Self.dragon] == nil)
        try #expect(#require(idles.furnitureEntries(Self.dragon, uses: [])).isEmpty)
        // The planned entry is the one the actor takes.
        #expect(idles.planFurniture(Self.dragon, uses: [Self.use]) == Self.use)
        #expect(idles.enterFurniture(Self.dragon, use: Self.use)?.chosen
            == "EnterTowerAttackInstant")
        let bare = try self.idles(activateIdle: false, plansAtOnce: true)
        try #expect(#require(bare.furnitureEntries(Self.dragon, uses: [Self.use])).isEmpty)
    }

    /// An actor that arrives before its clips waits at the marker.
    @Test func anEntryWaitsForItsClips() throws {
        let idles = try idles(activateIdle: true, plansAtOnce: true)
        world.actors = [IdleActorPresence(
            key: Self.dragon, feet: .zero, procedure: nil, isDead: false
        )]
        world.loadingSets = ["EnterPerchTowerAttackInstant"]
        #expect(idles.enterFurniture(Self.dragon, use: Self.use)?.failure == "loading")
        #expect(idles.isEntryLoading(Self.dragon))
        idles.drainLoads()
        idles.advance()
        #expect(idles.lastReport(of: Self.dragon)?.failure == "loading")
        world.loadingSets = []
        idles.advance()
        #expect(idles.lastReport(of: Self.dragon)?.failure != "loading")
        #expect(!idles.isEntryLoading(Self.dragon))
    }

    /// An idle that is replaced before its end sends the events its state leaves with.
    @Test(arguments: zip([Float(0.5), 2], [["Exit"], []]))
    func aReplacedIdleLeavesItsState(now: Float, sent: [String]) throws {
        let idles = try idles(activateIdle: true)
        let spline = try BehaviorFixture.splineClip(boneIndex: 0)
        idles.sessions[Self.dragon, default: IdleCoordinator.Session()].playing =
            IdleCoordinator.Playing(
                clip: ActorAnimationClip(
                    skeleton: BehaviorProjectFixture.rig, animation: spline.animation,
                    binding: spline.binding
                ),
                start: 0, end: 1, exitEvents: ["Exit"], graphEvent: nil
            )
        idles.leaveState(of: Self.dragon, now: now)
        #expect(world.sentEvents == sent)
    }

    /// Only a stop by the game starts the time the clips of the idle stay loaded.
    @Test(arguments: [true, false])
    func onlyAStoppedIdleLetsItsClipsGo(byItself: Bool) throws {
        let idles = try idles(activateIdle: true)
        let spline = try BehaviorFixture.splineClip(boneIndex: 0)
        idles.sessions[Self.dragon, default: IdleCoordinator.Session()].playing =
            IdleCoordinator.Playing(
                clip: ActorAnimationClip(
                    skeleton: BehaviorProjectFixture.rig, animation: spline.animation,
                    binding: spline.binding
                ),
                start: 0, end: 1, graphEvent: nil
            )
        idles.endIdle(of: Self.dragon, byItself: byItself)
        #expect(world.stoppedIdles.map(\.isInstant) == (byItself ? [] : [false]))
    }

    /// The next part of the package lets the clips of an idle that ended before go.
    @Test func theEndOfAPackagePartLetsEndedClipsGo() throws {
        let idles = try idles(activateIdle: true)
        for procedure: PackageProcedureKind? in [.sandbox, .sandbox, .travel, nil] {
            world.actors = [IdleActorPresence(
                key: Self.dragon, feet: .zero, procedure: procedure, isDead: false
            )]
            idles.advance()
        }
        #expect(world.stoppedIdles.map(\.actor) == [Self.dragon, Self.dragon])
    }

    /// The event is sent once. An entry that still loads when the actor arrives reads 2 and
    /// stays there, and one that is ready reads 1.
    @Test func aRefusedEntryIsNotTriedAgain() throws {
        let idles = try idles(activateIdle: true, plansAtOnce: true)
        world.actors = [IdleActorPresence(
            key: Self.dragon, feet: .zero, procedure: nil, isDead: false
        )]
        world.ownGraphs = [Self.dragon]
        world.handles[Self.dragon] = false
        #expect(idles.enterFurniture(Self.dragon, use: Self.use)?.failure == "loading")
        idles.drainLoads()
        idles.advance()
        #expect(idles.lastReport(of: Self.dragon)?.failure == IdleCoordinator.graphRefusal)
        #expect(idles.furnitureUses[Self.dragon]?.getSittingValue == 2)

        #expect(idles.enterFurniture(Self.dragon, use: Self.use)?.failure
            == IdleCoordinator.graphRefusal)
        #expect(idles.furnitureUses[Self.dragon]?.getSittingValue == 1)
        world.handles[Self.dragon] = true
        idles.advance()
        idles.advanceSitStates(now: 60)
        #expect(idles.furnitureUses[Self.dragon]?.getSittingValue == 1)
        #expect(idles.lastReport(of: Self.dragon)?.failure == IdleCoordinator.graphRefusal)
        idles.leaveFurniture(Self.dragon)
        #expect(idles.furnitureUses[Self.dragon]?.isRefused != true)
    }

    /// With no animation data the furniture falls back to the place before the seat.
    @Test func anInstantExitKnowsNoMotionWithoutAnimationData() throws {
        let idles = try idles(activateIdle: true, plansAtOnce: true)
        #expect(idles.enterFurnitureInstantly(Self.dragon, use: Self.use))
        idles.drainLoads()
        idles.leaveFurniture(Self.dragon, exit: .instant)
        #expect(idles.instantExitMotion(of: Self.dragon) == nil)
    }

    /// The graph refuses the exit of a hit actor, so it waits for the time limit.
    @Test func aRefusedQuickExitLeavesTheActorGettingUp() throws {
        let idles = try idles(activateIdle: true)
        #expect(idles.enterFurnitureInstantly(Self.dragon, use: Self.use))
        world.ownGraphs = [Self.dragon]
        world.handles[Self.dragon] = false
        idles.leaveFurniture(Self.dragon, exit: .quick)
        idles.advanceSitStates(now: 100)
        #expect(idles.furnitureUses[Self.dragon]?.sitState == .readyToStand)
        #expect(idles.isExitLoading(Self.dragon))
        idles.forgetFurniture(Self.dragon)
        #expect(!idles.isExitLoading(Self.dragon))
    }

    /// A get-up without a hit does not wait: the actor is off in the same step.
    @Test func aRefusedNormalExitTakesTheActorOffAtOnce() throws {
        let idles = try idles(activateIdle: true)
        #expect(idles.enterFurnitureInstantly(Self.dragon, use: Self.use))
        world.ownGraphs = [Self.dragon]
        world.handles[Self.dragon] = false
        idles.leaveFurniture(Self.dragon)
        #expect(idles.furnitureUses[Self.dragon] == nil)
        #expect(!idles.isExitLoading(Self.dragon))
        #expect(idles.refusedSeatEvents.isEmpty)
    }

    /// An actor whose own graph has no tree under the action finds no idle, so a hit leaves it
    /// waiting and a normal get-up ends at once.
    @Test func anActorOfAnotherGraphFindsNoExit() throws {
        let idles = try idles(activateIdle: true)
        #expect(idles.enterFurnitureInstantly(Self.dragon, use: Self.use))
        world.rootBehavior = "actors\\canine\\behaviors wolf\\wolfbehavior.hkx"
        idles.leaveFurniture(Self.dragon, exit: .quick)
        #expect(idles.isExitLoading(Self.dragon))
        idles.leaveFurniture(Self.dragon)
        #expect(idles.furnitureUses[Self.dragon] == nil)
    }

    /// A second hit that finds nothing leaves the exit that already plays alone.
    @Test func aSecondHitDoesNotStopThePlayingExit() throws {
        let idles = try idles(activateIdle: true)
        #expect(idles.enterFurnitureInstantly(Self.dragon, use: Self.use))
        idles.standingUntil[Self.dragon] = 0 ... 3
        idles.furnitureUses[Self.dragon]?.sitState = .readyToStand
        world.rootBehavior = nil
        idles.leaveFurniture(Self.dragon, exit: .quick)
        #expect(idles.standingUntil[Self.dragon] == 0 ... 3)
        #expect(!idles.isExitLoading(Self.dragon))
    }

    @Test func withoutAnActivateIdleTheActorIsNotSeated() throws {
        let idles = try idles(activateIdle: false)
        #expect(!idles.enterFurnitureInstantly(Self.dragon, use: Self.use))
        #expect(idles.furnitureUses[Self.dragon] == nil)
        #expect(!IdleCoordinator(world: nil, data: nil)
            .enterFurnitureInstantly(Self.dragon, use: Self.use))
    }

    /// `PlayIdle` refuses an unknown idle by its conditions, and an actor that is not loaded.
    @Test func aScriptedIdleIsRefusedForAnActorThatIsNotLoaded() throws {
        let idles = try idles(activateIdle: false)
        let lute = ResolvedFormID(plugin: "Base.esm", objectID: 0x11)
        #expect(idles.playScriptedIdle(
            ResolvedFormID(plugin: "Base.esm", objectID: 0x99), on: Self.dragon, target: nil,
            isKnockedDown: false
        ) == .conditions)
        #expect(idles.playScriptedIdle(
            lute, on: Self.dragon, target: nil, isKnockedDown: false
        ) != nil)
        #expect(idles.playScriptedIdle(lute, on: .player, target: nil, isKnockedDown: false) != nil)
    }

    /// A recorded furniture reaches every condition context, and a seat wins over it.
    @Test func aRecordedFurnitureReachesTheConditionsUntilItIsCleared() {
        let idles = IdleCoordinator(world: nil, data: nil)
        idles.recordFurniture(Self.dragon, use: Self.use)
        #expect(idles.furnitureResolution.recorded(Self.dragon)?.furniture == Self.perch)
        #expect(idles.furnitureResolution.uses[Self.dragon] == nil)
        idles.recordFurniture(Self.dragon, use: nil)
        #expect(idles.furnitureResolution.recorded(Self.dragon) == nil)
    }
}
