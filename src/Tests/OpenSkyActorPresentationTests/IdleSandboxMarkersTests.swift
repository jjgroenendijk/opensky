// The idle markers a sandbox is offered: free, inside its area, and with an idle to play.

import Foundation
@testable import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldInterface
import Testing

@MainActor
struct IdleSandboxMarkersTests {
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let near = ReferenceKey.plugin(name: "base.esm", objectID: 0x100)
    private static let far = ReferenceKey.plugin(name: "base.esm", objectID: 0x101)
    private static let empty = ReferenceKey.plugin(name: "base.esm", objectID: 0x102)
    private static let area = IdleSearchArea(
        center: .zero, radius: 500, height: -50 ... 50, minimumStep: 0
    )

    /// The coordinator holds its world weakly.
    private let world = PairedIdleWorld()

    private func idles() throws -> IdleCoordinator {
        let records = [
            ESMFixture.recordBytes("IDLE", formID: 0x11, fields: [
                ("EDID", ESMFixture.zstring("IdleWarmHands")),
                ("ENAM", ESMFixture.zstring("IdleWarmHands")),
                ("DNAM", ESMFixture.zstring(PairedIdleWorld.master)),
                ("DATA", ESMFixture.u8(0, 0, 1, 0) + ESMFixture.u16(0))
            ]),
            ESMFixture.recordBytes("IDLM", formID: 0x30, fields: [
                ("EDID", ESMFixture.zstring("FireMarker")),
                ("IDLC", ESMFixture.u8(1)),
                ("IDLA", ESMFixture.u32(0x11))
            ]),
            ESMFixture.recordBytes("IDLM", formID: 0x31, fields: [
                ("EDID", ESMFixture.zstring("BareMarker"))
            ])
        ]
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
            conditionFunctions: .empty
        )
        let idles = IdleCoordinator(world: world, data: data)
        idles.markerClaims.refresh(now: 0, store: store) {
            [
                Self.placement(Self.near, base: 0x30, x: 100),
                Self.placement(Self.far, base: 0x30, x: 900),
                Self.placement(Self.empty, base: 0x31, x: 50)
            ]
        }
        return idles
    }

    private static func placement(
        _ reference: ReferenceKey, base: UInt32, x: Float
    ) -> IdleReferencePlacement {
        IdleReferencePlacement(
            reference: reference, base: FormID(base), plugin: "Base.esm",
            position: SIMD3(x, 0, 0)
        )
    }

    @Test func onlyAMarkerInTheAreaWithAnIdleIsOffered() throws {
        let idles = try idles()

        #expect(idles.sandboxMarkers(for: Self.actor, in: Self.area)
            == [.idleMarker(Self.near, position: SIMD3(100, 0, 0))])
        idles.usesIdleMarkers = false
        #expect(idles.sandboxMarkers(for: Self.actor, in: Self.area).isEmpty)
    }

    @Test func aSandboxingActorClaimsTheMarkerNextToIt() throws {
        let idles = try idles()
        var presence = IdleActorPresence(
            key: Self.actor, feet: SIMD3(100, 0, 0), procedure: .sandbox, isDead: false
        )
        presence.area = Self.area
        world.actors = [presence]
        idles.usesIdleMarkers = false
        idles.advance()
        #expect(idles.sessions[Self.actor]?.marker == nil)
        idles.usesIdleMarkers = true
        idles.advance()
        #expect(idles.sessions[Self.actor]?.marker?.reference == Self.near)
    }

    /// The walk goes on to the exact place of the marker, and only its end is the arrival. An
    /// actor that stands within the radius does not walk.
    @Test func anActorWalksToTheExactPlaceOfItsMarker() throws {
        let idles = try idles()
        func stand(at x: Float) -> IdleActorPresence {
            var presence = IdleActorPresence(
                key: Self.actor, feet: SIMD3(x, 0, 0), procedure: .sandbox, isDead: false
            )
            presence.area = Self.area
            return presence
        }
        world.actors = [stand(at: 300)]
        idles.advance()
        let walk = try #require(world.markerWalks.first)
        #expect(walk.point == SIMD3(100, 0, 0) && walk.radius == 50 && walk.heading == 0)
        #expect(world.markerWalks.count == 1)
        #expect(idles.sessions[Self.actor]?.arrived == false)

        world.actors = [stand(at: 140)]
        world.actors[0].isWalking = true
        idles.advance()
        #expect(idles.sessions[Self.actor]?.arrived == false, "inside the radius it walks on")
        world.actors[0].isWalking = false
        idles.advance()
        #expect(idles.sessions[Self.actor]?.arrived == true)

        let near = try self.idles()
        near.advance()
        #expect(near.sessions[Self.actor]?.arrived == true)
        #expect(world.markerWalks.count == 1)
    }

    @Test func aMarkerThatWasLeftIsKeptForFiveSeconds() throws {
        let idles = try idles()
        let other = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
        let left = try #require(idles.markers.first { $0.reference == Self.near })
        var session = IdleCoordinator.Session()
        session.marker = left
        idles.sessions[Self.actor] = session
        idles.leaveMarker(Self.actor)
        #expect(idles.keepsMarker(Self.near, actor: Self.actor))
        #expect(!idles.keepsMarker(Self.far, actor: Self.actor))
        #expect(!idles.keepsMarker(Self.near, actor: other))
        #expect(idles.sandboxMarkers(for: other, in: Self.area).isEmpty)
        let claims = idles.markerClaims
        #expect(claims.open(for: other, in: Self.area, sessions: [:], now: 100).count == 2)
        #expect(!claims.keeps(Self.near, actor: Self.actor, now: 100))
    }

    @Test func theMarkerJustLeftIsNotOfferedUntilAllowedAgain() throws {
        let idles = try idles()
        let left = try #require(idles.markers.first { $0.reference == Self.near })
        idles.markerClaims.previous[Self.actor] = left

        #expect(idles.sandboxMarkers(for: Self.actor, in: Self.area).isEmpty)
        idles.allowPreviousMarker(Self.actor)
        #expect(idles.sandboxMarkers(for: Self.actor, in: Self.area).count == 1)
    }
}
