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
}
