// `CasterRuntime` as the seam scripts cast through.

public import OpenSkyFormatsESM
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
            cancel(hand, on: caster, losesPayment: true)
        }
        return held.count
    }

    public func interruptCasts(of spell: ReferenceKey, on caster: ActorValueHolder) {
        for hand in SpellHand.allCases where state(of: hand, on: caster.key).spell == spell {
            cancel(hand, on: caster)
        }
    }
}
