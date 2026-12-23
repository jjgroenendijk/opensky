// A world without movers and packages gives no walk and run speed and no area to hold.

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

    public func combatHoldPlace(of _: ReferenceKey) -> CombatHoldPlace? {
        nil
    }

    public func combatWalkRunSpeeds(of _: ReferenceKey) -> CombatWalkRunSpeeds? {
        nil
    }
}
