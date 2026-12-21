// A world without movers gives no walk and run speed.

public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import simd

extension CombatLoopWorld {
    @discardableResult
    public func moveCombatActor(
        _ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace?, within _: Float
    ) -> Bool {
        moveCombatActor(key, to: point, pace: pace)
    }

    public func combatWalkRunSpeeds(of _: ReferenceKey) -> CombatWalkRunSpeeds? {
        nil
    }
}
