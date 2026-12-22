// An eating actor plays what `ActionIdle` picks for a random food.

import Foundation
@testable import OpenSkyActorPresentation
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

    private func idles(food: Bool) throws -> IdleCoordinator {
        var records = [
            ESMFixture.recordBytes("AACT", formID: 0x08, fields: [
                ("EDID", ESMFixture.zstring("ActionIdle"))
            ]),
            ESMFixture.recordBytes("IDLE", formID: 0x10, fields: [
                ("EDID", ESMFixture.zstring("EatingRoot")),
                ("ENAM", ESMFixture.zstring("idleEatingStandingStart")),
                ("ANAM", ESMFixture.u32(0x08, 0)),
                ("DATA", ESMFixture.u8(0, 0, 0, 0) + ESMFixture.u16(0))
            ])
        ]
        if food {
            records.append(ESMFixture.recordBytes("DOBJ", formID: 0x31, fields: [
                ("DNAM", Data("EPDF".utf8) + ESMFixture.u32(0x41))
            ]))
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
        #expect(!idles.eat(Self.actor))
        #expect(idles.lastReport(of: Self.actor) == nil)
    }

    @Test func aFoodPlaysTheIdleOfActionIdle() throws {
        let idles = try idles(food: true)
        #expect(idles.eat(Self.actor))
        let standing = try #require(idles.lastReport(of: Self.actor))
        #expect(standing.chosen == "EatingRoot")
        #expect(standing.source == IdleCoordinator.eatingSource)
        idles.furnitureUses[Self.actor] = FurnitureUse(
            sitState: .sitting, animationType: 1, entry: 0, furniture: Self.chair
        )
        #expect(idles.eat(Self.actor))
        #expect(idles.lastReport(of: Self.actor)?.source == IdleCoordinator.seatedEatingSource)
    }

    @Test func onlyAStandingMealIsStopped() throws {
        let idles = try idles(food: true)
        let clip = try Self.clip()
        for (source, stops) in [
            (IdleCoordinator.eatingSource, true), (IdleCoordinator.seatedEatingSource, false)
        ] {
            var playing = IdleCoordinator.Playing(clip: clip, start: 0, end: 10, hasProp: false)
            playing.source = source
            idles.sessions[Self.actor] = IdleCoordinator.Session(playing: playing)
            idles.stopEating(Self.actor)
            #expect((idles.sessions[Self.actor]?.playing == nil) == stops)
        }
    }
}
