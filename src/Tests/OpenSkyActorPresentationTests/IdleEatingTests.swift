// An eating actor plays what `ActionIdle` picks for a random food.

import Foundation
@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyWorldInterface
import Testing

@MainActor
struct IdleEatingTests {
    private static let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x32DB7)
    private static let chair = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x6CF54)

    /// The coordinator holds its world weakly.
    private let world = PairedIdleWorld()

    nonisolated private static func clip() throws -> ActorAnimationClip {
        let spline = try BehaviorFixture.splineClip(boneIndex: 0)
        return ActorAnimationClip(
            skeleton: BehaviorProjectFixture.rig, animation: spline.animation,
            binding: spline.binding
        )
    }

    private func idles(food: Bool, type: String? = "ALCH") throws -> IdleCoordinator {
        var records = [
            ESMFixture.recordBytes("AACT", formID: 0x08, fields: [
                ("EDID", ESMFixture.zstring("ActionIdle"))
            ]),
            ESMFixture.recordBytes("IDLE", formID: 0x10, fields: [
                ("EDID", ESMFixture.zstring("EatingRoot")),
                ("ENAM", ESMFixture.zstring("idleEatingStandingStart")),
                ("DNAM", ESMFixture.zstring(PairedIdleWorld.master)),
                ("ANAM", ESMFixture.u32(0x08, 0)),
                ("DATA", ESMFixture.u8(0, 0, 0, 0) + ESMFixture.u16(0))
            ])
        ]
        if food {
            records.append(ESMFixture.recordBytes("DOBJ", formID: 0x31, fields: [
                ("DNAM", Data("EPDF".utf8) + ESMFixture.u32(0x41))
            ]))
        }
        if let type {
            records.append(ESMFixture.recordBytes(type, formID: 0x41, fields: []))
        }
        let store = try IdleStore(plugins: [("Base.esm", ESMFixture.plugin(records: records))])
        let data = IdleSessionData(
            store: store, files: InMemoryFileSource(),
            clips: ActorClipLoader(worker: ImmediateAssetLoadWorker { _ in
                try Self.clip()
            }),
            conditionFunctions: .empty
        )
        return IdleCoordinator(world: world, data: data)
    }

    @Test func withoutAFoodTheActorDoesNotEat() throws {
        let idles = try idles(food: false)
        #expect(idles.eat(Self.actor) == .noFood)
        #expect(idles.lastReport(of: Self.actor) == nil)
    }

    @Test func onlyAPotionAFoodOrAnIngredientIsEaten() throws {
        let types: [(String?, Bool)] = [
            ("ALCH", true), ("INGR", true), ("FLST", false), (nil, false)
        ]
        for (type, isFood) in types {
            let idles = try idles(food: true, type: type)
            #expect((idles.eat(Self.actor) != .noFood) == isFood)
        }
    }

    /// The actor counts as eating only once its idle plays, and keeps its food until then.
    @Test func aMealWaitsForItsIdle() throws {
        let idles = try idles(food: true)
        let clip = try Self.clip()
        var playing = IdleCoordinator.Playing(clip: clip, start: 0, end: 10)
        playing.source = "marker"
        idles.sessions[Self.actor] = IdleCoordinator.Session(playing: playing)
        let first = idles.eat(Self.actor)
        #expect((idles.meals[Self.actor] != nil) == (first == .waits))
        playing.source = IdleCoordinator.eatingSource
        idles.sessions[Self.actor] = IdleCoordinator.Session(playing: playing)
        #expect(idles.eat(Self.actor) == .plays)
        #expect(idles.meals[Self.actor] == nil)
    }

    /// The actor asks no more after its idle played, until the idle is stopped.
    @Test func aFedActorAsksAgainOnlyAfterAStop() throws {
        let idles = try idles(food: true)
        idles.fedActors = [Self.actor]
        #expect(idles.eat(Self.actor) == .plays)
        #expect(idles.lastReport(of: Self.actor) == nil)
        idles.stopEating(Self.actor)
        #expect(idles.eat(Self.actor) != .noFood)
        #expect(idles.lastReport(of: Self.actor) != nil)
    }

    /// An actor that ate when its cell unloaded plays its idle again when it comes back.
    @Test func aFedActorThatLeftAsksAgain() throws {
        let idles = try idles(food: true)
        idles.fedActors = [Self.actor, .player]
        idles.advance()
        #expect(idles.fedActors == [.player])
        #expect(idles.eat(Self.actor) != .noFood)
        #expect(idles.lastReport(of: Self.actor) != nil, "it asked for the idle")
    }

    @Test func aNamedFoodNeedsNoDefaultFood() throws {
        let idles = try idles(food: false)
        let food = ResolvedFormID(plugin: "Base.esm", objectID: 0x41)
        #expect(idles.eat(Self.actor, food: food) != .noFood)
        let missing = ResolvedFormID(plugin: "Base.esm", objectID: 0x99)
        #expect(try self.idles(food: false).eat(Self.actor, food: missing) == .noFood)
    }

    @Test func aStandingEaterThatStartsToMoveStopsItsIdle() throws {
        let idles = try idles(food: true)
        let clip = try Self.clip()
        var playing = IdleCoordinator.Playing(clip: clip, start: 0, end: 10)
        playing.source = IdleCoordinator.eatingSource
        idles.sessions[Self.actor] = IdleCoordinator.Session(playing: playing)
        var presence = IdleActorPresence(
            key: Self.actor, feet: .zero, procedure: .sandbox, isDead: false
        )
        #expect(!idles.stopsEatingToMove(presence), "it still slows down from its walk")
        presence.isStill = true
        #expect(!idles.stopsEatingToMove(presence))
        presence.isStill = false
        #expect(idles.stopsEatingToMove(presence))
        #expect(idles.sessions[Self.actor]?.playing == nil)
    }

    @Test func anActionPlaysTheIdleOfItsTree() throws {
        let idles = try idles(food: false)
        let report = try #require(idles.fireAction("ActionIdle", on: Self.actor, target: .player))
        #expect(report.chosen == "EatingRoot")
        #expect(report.source == "action")
        #expect(idles.fireAction("ActionActivate", on: Self.actor, target: nil) == nil)
    }

    @Test func aFoodPlaysTheIdleOfActionIdle() throws {
        let idles = try idles(food: true)
        #expect(idles.eat(Self.actor) != .noFood)
        let standing = try #require(idles.lastReport(of: Self.actor))
        #expect(standing.chosen == "EatingRoot")
        #expect(standing.source == IdleCoordinator.eatingSource)
        idles.furnitureUses[Self.actor] = FurnitureUse(
            sitState: .sitting, animationType: 1, entry: 0, furniture: Self.chair
        )
        #expect(idles.eat(Self.actor) != .noFood)
        #expect(idles.lastReport(of: Self.actor)?.source == IdleCoordinator.seatedEatingSource)
    }

    /// The graph of a seated eater first takes the entry, else it would refuse the meal.
    @Test func aSeatedMealWaitsUntilTheGraphTookTheEntry() throws {
        let idles = try idles(food: true)
        idles.furnitureUses[Self.actor] = FurnitureUse(
            sitState: .sitting, animationType: 1, entry: 0, furniture: Self.chair
        )
        var entry = try IdleCoordinator.Playing(
            clip: Self.clip(), start: 0, end: .infinity, graphEvent: "IdleChairEnterInstant"
        )
        entry.source = IdleCoordinator.instantSource
        idles.sessions[Self.actor] = IdleCoordinator.Session(playing: entry)
        world.startingGraphs = [Self.actor]
        #expect(idles.eat(Self.actor) == .waits)
        world.startingGraphs = []
        world.ownGraphs = [Self.actor]
        #expect(idles.eat(Self.actor) == .waits)
        #expect(idles.lastReport(of: Self.actor) == nil)
        entry.throughGraph = true
        idles.sessions[Self.actor]?.playing = entry
        _ = idles.eat(Self.actor)
        #expect(idles.lastReport(of: Self.actor)?.source == IdleCoordinator.seatedEatingSource)
    }

    /// The roots of `ActionIdle` also serve a reaction to the player. The fixture has none for
    /// a bump, so a bumped actor plays nothing.
    @Test func aReactionPlaysTheIdleOfActionIdleAndKeepsTheSeat() throws {
        let idles = try idles(food: false)
        idles.react(to: .bump(of: Self.actor, direction: 90, isSmall: true))
        #expect(idles.lastReport(of: Self.actor) == nil)
        idles.react(to: .empty)
        #expect(idles.lastReport(of: Self.actor) == nil)
        let swing = ReactionMomentResolution(actor: Self.actor, action: .swing)
        idles.react(to: swing)
        #expect(idles.lastReport(of: Self.actor)?.source == IdleCoordinator.reactionSource)
        idles.furnitureUses[Self.actor] = FurnitureUse(
            sitState: .sitting, animationType: 1, entry: 0, furniture: Self.chair
        )
        idles.react(to: swing)
        #expect(idles.lastReport(of: Self.actor)?.source == IdleCoordinator.seatedReactionSource)
    }

    @Test func onlyAStandingMealIsStopped() throws {
        let idles = try idles(food: true)
        let clip = try Self.clip()
        for (source, stops) in [
            (IdleCoordinator.eatingSource, true), (IdleCoordinator.seatedEatingSource, false)
        ] {
            var playing = IdleCoordinator.Playing(clip: clip, start: 0, end: 10)
            playing.source = source
            idles.sessions[Self.actor] = IdleCoordinator.Session(playing: playing)
            idles.stopEating(Self.actor)
            #expect((idles.sessions[Self.actor]?.playing == nil) == stops)
        }
    }
}
