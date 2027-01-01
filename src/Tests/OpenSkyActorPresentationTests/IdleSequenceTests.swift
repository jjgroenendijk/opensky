// The clips of an idle sequence, read from a synthetic tree under an action.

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
struct IdleSequenceTests {
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x500)

    /// The coordinator holds its world weakly.
    private let world = PairedIdleWorld()

    private static func idle(
        _ id: UInt32, _ event: String?, parent: UInt32, after previous: UInt32 = 0, flags: UInt8 = 0
    ) -> Data {
        ESMFixture.recordBytes("IDLE", formID: id, fields: [
            ("EDID", ESMFixture.zstring("Idle\(id)")),
            ("DNAM", ESMFixture.zstring(PairedIdleWorld.master)),
            ("ANAM", ESMFixture.u32(parent, previous)),
            ("DATA", ESMFixture.u8(0, 0, flags, 0) + ESMFixture.u16(0))
        ] + (event.map { [("ENAM", ESMFixture.zstring($0))] } ?? []))
    }

    private func idles(flags: UInt8) throws -> IdleCoordinator {
        let records = [
            ESMFixture.recordBytes("AACT", formID: 0x08, fields: [
                ("EDID", ESMFixture.zstring("ActionRightPowerAttack"))
            ]),
            Self.idle(0x10, nil, parent: 0x08, flags: flags),
            Self.idle(0x11, "Enter", parent: 0x10),
            Self.idle(0x12, "Action", parent: 0x10, after: 0x11),
            Self.idle(0x13, "Exit", parent: 0x10, after: 0x12)
        ]
        let data = try IdleSessionData(
            store: IdleStore(plugins: [("Base.esm", ESMFixture.plugin(records: records))]),
            files: InMemoryFileSource(),
            clips: ActorClipLoader(worker: ImmediateAssetLoadWorker { _ in
                let spline = try BehaviorFixture.splineClip(boneIndex: 0)
                return ActorAnimationClip(
                    skeleton: BehaviorProjectFixture.rig, animation: spline.animation,
                    binding: spline.binding
                )
            }),
            conditionFunctions: .empty
        )
        return IdleCoordinator(world: world, data: data)
    }

    @Test func aSequenceGivesAllItsClipsInOrder() throws {
        let idles = try idles(flags: 0x02)
        let clips = idles.sequenceClips(
            "ActionRightPowerAttack", for: Self.actor, target: nil, variables: [:]
        )
        #expect(clips.map(\.event) == ["Enter", "Action", "Exit"])
        #expect(clips.map(\.idle.objectID) == [0x11, 0x12, 0x13])
        #expect(idles.idlePasses(clips[1].idle, for: Self.actor, target: nil))
        #expect(!idles.idlePasses(
            ResolvedFormID(plugin: "Base.esm", objectID: 0x99), for: Self.actor, target: nil
        ))
    }

    @Test func anyOtherIdleIsNoSequence() throws {
        #expect(try idles(flags: 0).sequenceClips(
            "ActionRightPowerAttack", for: Self.actor, target: nil, variables: [:]
        ).isEmpty)
    }
}
