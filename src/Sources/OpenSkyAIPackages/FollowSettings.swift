// How followers share the space behind their leader: `fFollowSpaceBetweenFollowers` and
// `fFollowRunMinSlowdownMultiplier`. The CK wiki table names both without a use, so each
// use is OpenSky's reading (docs/skyrim/ai/package-schedules.md).

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface
import simd

extension PackageCoordinator {
    /// Where the other actors that follow `leader` stand.
    func fellowFollowers(of leader: ReferenceKey, excluding actor: ReferenceKey) -> [SIMD3<Float>] {
        followers(of: leader).filter { $0 != actor }.compactMap {
            world?.packageActorPosition($0)
        }
    }

    public func followers(of leader: ReferenceKey) -> [ReferenceKey] {
        executions.filter { $0.value.follows(leader) }.keys.sorted()
    }

    /// The running slowdown floor for a follower's walk, or nil for an actor with no pace.
    public func followsPlayer(_ actor: ReferenceKey) -> Bool {
        executions[actor]?.follows(.player) == true
    }

    public func followRunSlowdown(for actor: ReferenceKey) -> FollowSettings? {
        movement.paces[actor] == nil ? nil : settings.follow
    }
}
