// `CasterRuntime` as the seam scripts cast through.

public import OpenSkyGameData
public import OpenSkyMagicInterface

extension CasterRuntime: SpellCasting {
    public var spellbookAccess: any SpellbookAccess {
        spellbook
    }

    @discardableResult
    public func interruptCasts(on caster: ActorValueHolder) -> Int {
        let held = SpellHand.allCases.filter { state(of: $0, on: caster.key).spell != nil }
        for hand in held {
            cancel(hand, on: caster)
        }
        return held.count
    }
}
