// A world without movers gives no walk and run speed.

public import OpenSkyCombatInterface
public import OpenSkyFormatsESM

extension CombatLoopWorld {
    public func combatWalkRunSpeeds(of _: ReferenceKey) -> CombatWalkRunSpeeds? {
        nil
    }
}
