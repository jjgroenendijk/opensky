// A sandbox moves its actor on when an activity's time runs out. The actor leaves its
// idle marker, and takes a marker away from it next. See docs/skyrim/animation/idle-runtime.md.

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface

extension IdleCoordinator {
    /// The free markers in `area` that have an idle whose conditions pass for `actor`.
    public func sandboxMarkers(
        for actor: ReferenceKey, in area: IdleSearchArea
    ) -> [SandboxOffer] {
        guard usesIdleMarkers, let store else { return [] }
        let now = world?.idleAnimationTime ?? 0
        let choice = selector(for: actor)
        return markerClaims.open(for: actor, in: area, sessions: sessions, now: now)
            .filter { marker in
                choice.select(
                    entries: store.idles(of: marker.marker), order: (.sequence, 0), played: [],
                    random: { _ in 0 }
                ).chosen != nil
            }.map { .idleMarker($0.reference, position: $0.position) }
    }

    /// Ends the actor's idle and frees its marker. Its next marker is another one.
    public func leaveMarker(_ actor: ReferenceKey) {
        guard let marker = sessions[actor]?.marker else { return }
        endIdle(of: actor)
        sessions[actor] = nil
        markerClaims.leave(marker, actor: actor, now: world?.idleAnimationTime ?? 0)
    }

    /// Whether the actor still keeps the marker it left, for a sandbox that sends it back.
    public func keepsMarker(_ marker: ReferenceKey, actor: ReferenceKey) -> Bool {
        markerClaims.keeps(marker, actor: actor, now: world?.idleAnimationTime ?? 0)
    }

    /// After an activity away from markers, the last marker may be taken again.
    public func allowPreviousMarker(_ actor: ReferenceKey) {
        markerClaims.previous[actor] = nil
    }
}
