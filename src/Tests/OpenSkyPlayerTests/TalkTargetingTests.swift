// Talk targeting: which actor a view ray picks. Pure geometry over the melee
// narrowphase.

@testable import OpenSkyFormatsESM
import OpenSkyPhysics
@testable import OpenSkyPlayer
@testable import OpenSkyWorldInterface
import simd
import Testing

struct TalkTargetingTests {
    /// One actor standing at `position`, with the standard player capsule.
    private func candidate(_ id: UInt32, at position: SIMD3<Float>) -> TalkCandidate {
        TalkCandidate(
            key: ReferenceKey(resolved: ResolvedFormID(plugin: "Skyrim.esm", objectID: id)),
            reference: FormID(id),
            base: FormID(id + 0x1000),
            feet: position,
            name: "Actor \(id)"
        )
    }

    /// A ray from the origin looking down +X at roughly eye height.
    private func ray(distance: Float = InteractionRay.defaultMaximumDistance) -> InteractionRay? {
        InteractionRay(
            origin: SIMD3(0, 0, 64),
            direction: SIMD3(1, 0, 0),
            maximumDistance: distance
        )
    }

    @Test
    func onlyActorsWithinTheRaysReachAreWorthBuilding() throws {
        let view = try #require(ray())
        #expect(TalkTargetPicker.mayReach(SIMD3(100, 0, 0), along: view))
        #expect(!TalkTargetPicker.mayReach(SIMD3(1000, 0, 0), along: view))
        // The farthest actor `nearest` can pick still counts as reachable.
        let edge = SIMD3<Float>(InteractionRay.defaultMaximumDistance + 10, 0, 0)
        #expect(TalkTargetPicker.nearest(ray: view, candidates: [candidate(1, at: edge)]) != nil)
        #expect(TalkTargetPicker.mayReach(edge, along: view))
    }

    @Test
    func picksTheActorUnderTheCrosshair() throws {
        let view = try #require(ray())
        let hit = try #require(
            TalkTargetPicker.nearest(
                ray: view, candidates: [candidate(1, at: SIMD3(100, 0, 0))]
            )
        )
        #expect(hit.candidate.reference == FormID(1))
        // The closest approach is straight ahead, so the travel is the actor's
        // own distance along the ray.
        #expect(abs(hit.distance - 100) < 1)
    }

    @Test
    func missesAnActorTheRayPassesBeside() throws {
        let view = try #require(ray())
        // Well outside the capsule radius, which `PlayerCapsule.standard`
        // carries; a near miss must not become a prompt.
        let far = candidate(1, at: SIMD3(100, 200, 0))
        #expect(TalkTargetPicker.nearest(ray: view, candidates: [far]) == nil)
    }

    @Test
    func missesAnActorBehindTheEye() throws {
        let view = try #require(ray())
        #expect(
            TalkTargetPicker.nearest(
                ray: view, candidates: [candidate(1, at: SIMD3(-200, 0, 0))]
            ) == nil
        )
    }

    @Test
    func missesAnActorPastTheTalkDistance() throws {
        let view = try #require(ray(distance: 4096))
        let actor = candidate(1, at: SIMD3(1000, 0, 0))
        // The ray reaches far enough; the talk distance does not.
        #expect(TalkTargetPicker.nearest(ray: view, candidates: [actor]) == nil)
        #expect(
            TalkTargetPicker.nearest(
                ray: view, candidates: [actor], maximumDistance: 2000
            ) != nil
        )
    }

    @Test
    func picksTheNearestOfTwoInLine() throws {
        let view = try #require(ray())
        let hit = try #require(
            TalkTargetPicker.nearest(
                ray: view,
                candidates: [
                    candidate(2, at: SIMD3(150, 0, 0)),
                    candidate(1, at: SIMD3(60, 0, 0))
                ]
            )
        )
        #expect(hit.candidate.reference == FormID(1))
    }

    @Test
    func breaksTiesOnTheLowerReferenceSoThePromptDoesNotFlicker() throws {
        let view = try #require(ray())
        let coincident = [
            candidate(7, at: SIMD3(100, 0, 0)),
            candidate(3, at: SIMD3(100, 0, 0))
        ]
        let first = try #require(TalkTargetPicker.nearest(ray: view, candidates: coincident))
        let second = try #require(
            TalkTargetPicker.nearest(ray: view, candidates: coincident.reversed())
        )
        #expect(first.candidate.reference == FormID(3))
        #expect(second.candidate.reference == FormID(3))
    }

    @Test
    func noCandidatesIsNoTarget() throws {
        let view = try #require(ray())
        #expect(TalkTargetPicker.nearest(ray: view, candidates: []) == nil)
    }

    @Test
    func theTalkActionPromptNamesTheActor() {
        // The crosshair composes label plus name for every action, so this is
        // what a player reads under the crosshair.
        #expect(InteractionAction.talk.defaultLabel == "Talk to")
    }

    @Test func theRaceAndTeammateDecideTalkOrPickpocket() {
        func rule(sneaking: Bool, teammate: Bool = false, pockets: Bool = true, talk: Bool = true)
            -> TalkActivationRule
        {
            TalkActivationRule(
                isPlayerSneaking: sneaking, isTeammate: teammate,
                raceAllowsPickpocket: pockets, mayTalk: talk
            )
        }
        #expect(rule(sneaking: true).offersPrompt && rule(sneaking: true).opensPockets)
        // A sneaking player gets no prompt on a race without the flag, even one that talks.
        #expect(!rule(sneaking: true, pockets: false).offersPrompt)
        // A teammate is talked to; a race that cannot talk shows nothing when not sneaking.
        #expect(rule(sneaking: true, teammate: true).offersPrompt)
        #expect(!rule(sneaking: true, teammate: true).opensPockets)
        #expect(!rule(sneaking: false, talk: false).offersPrompt)
        // A race that cannot talk can still be pickpocketed.
        #expect(rule(sneaking: true, talk: false).offersPrompt)
    }

    /// A horse stands across the ray, its centre 60 units to the side: the upright
    /// capsule misses, and its body along its length is picked.
    @Test
    func picksALongBodyAlongItsLength() throws {
        let view = try #require(InteractionRay(
            origin: SIMD3(0, 0, 90), direction: SIMD3(1, 0, 0), maximumDistance: 192
        ))
        var horse = candidate(1, at: SIMD3(100, 60, 0))
        #expect(TalkTargetPicker.nearest(ray: view, candidates: [horse]) == nil)
        let shape = try #require(LongBodyShape(halfExtents: SIMD3(25, 100, 60)))
        horse.bodyParts = TalkBodyPart.parts(of: shape, feet: horse.feet, yaw: .pi / 2)
        #expect(horse.bodyParts.count == 3)
        let hit = try #require(TalkTargetPicker.nearest(ray: view, candidates: [horse]))
        #expect(hit.candidate.reference == FormID(1))
        #expect(abs(hit.distance - 100) < 1)
    }
}
