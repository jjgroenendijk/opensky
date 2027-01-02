// A graph world with one actor in it.

import OpenSkyActorPresentation
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

@MainActor
final class OneActorGraphWorld: ActorGraphWorld {
    let candidate: ActorGraphCandidate

    init(_ candidate: ActorGraphCandidate) {
        self.candidate = candidate
    }

    var actorGraphViewer: SIMD3<Float>? {
        nil
    }

    func actorGraphCandidates() -> [ActorGraphCandidate] {
        [candidate]
    }

    var isActorGraphWorldCovered = false

    func locomotionEvent(
        _ action: LocomotionAction, of _: ReferenceKey, facts: LocomotionActionFacts
    ) -> String? {
        facts.plainEvent(for: action)
    }

    func actorGraphFired(_: String, from _: ReferenceKey) {}
    func actorGraphSentObjectEvents(_: [String], from _: ReferenceKey) {}

    private(set) var loadedWithoutGraph: [ReferenceKey] = []

    func actorLoadedWithoutGraph(_ actor: ReferenceKey, hasNode _: (String) -> Bool) {
        loadedWithoutGraph.append(actor)
    }

    func animationWaitFinished(token _: UInt64, fired _: Bool) {}

    func applyRootMotion(_: ActorRootMotionStep, to _: ReferenceKey) {}
}
