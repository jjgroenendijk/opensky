// What the fake world records of the approach's pace.

public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import simd

extension FakeCombatWorld {
    @discardableResult
    public func repaceCombatActor(
        _ key: ReferenceKey, to _: SIMD3<Float>, pace: CombatPace
    ) -> Bool {
        repaces.append((key, pace))
        return movementSucceeds
    }

    public func combatPathPoint(of key: ReferenceKey) -> SIMD3<Float>? {
        pathPoints[key]
    }

    public func combatPathEnd(of key: ReferenceKey, to _: SIMD3<Float>) -> SIMD3<Float>? {
        pathEnds[key]
    }

    public func combatStandsOnNavmesh(_ key: ReferenceKey) -> Bool {
        !offNavmesh.contains(key)
    }
}
