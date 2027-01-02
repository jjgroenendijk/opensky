// The session's magic as plain values, for the suites over `FakeCoordinatorWorld`.

@testable import OpenSkyCombat
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicInterface

@MainActor
final class FakeCombatMagicPort: CombatMagicPort {
    var sources: [ReferenceKey: [NPCMagicSource]] = [:]
    var held: [ReferenceKey: [NPCMagicSource]] = [:]
    var casters: [ReferenceKey: CombatCaster] = [:]
    /// The spells that run already, and the actors no effect's conditions pass on.
    var running: Set<ReferenceKey> = []
    var refusing: Set<ReferenceKey> = []
    var shares: [Int32: Float] = [:]
    var boundWeapon: FormID?
    var isDark = false
    var finishesCasts = true
    private(set) var stops: [ReferenceKey] = []

    func magicSources(of key: ReferenceKey, heldOnly: Bool) -> [NPCMagicSource] {
        (heldOnly ? held : sources)[key] ?? []
    }

    func readiedSpell(in hand: SpellHand, of key: ReferenceKey) -> ReferenceKey? {
        casters[key]?.readied[hand]
    }

    func caster(of key: ReferenceKey) -> CombatCaster? {
        casters[key]
    }

    func isRunning(_ spell: ReferenceKey, on _: ReferenceKey) -> Bool {
        running.contains(spell)
    }

    func allows(_: ResolvedSpellEffect, on key: ReferenceKey, by _: ReferenceKey) -> Bool {
        !refusing.contains(key)
    }

    /// Conditions pass about an object, and fail with no subject.
    func holds(_: ConditionList, subject: ReferenceKey?, target _: ReferenceKey?) -> Bool {
        subject.map { !refusing.contains($0) } ?? false
    }

    func share(of index: Int32, of _: ReferenceKey) -> Float? {
        shares[index]
    }

    func boundWeapon(of _: ResolvedSpellEffect) -> FormID? {
        boundWeapon
    }

    func isDark(for _: ReferenceKey) -> Bool {
        isDark
    }

    func isInPlainBleedout(_: ReferenceKey) -> Bool {
        false
    }

    func shoutAim(of _: ReferenceKey, with _: ReferenceKey) -> CombatShoutAim {
        CombatShoutAim()
    }

    func begin(in _: SpellHand, dual _: Bool, by _: ReferenceKey) -> Bool {
        true
    }

    func release(in _: SpellHand, by _: ReferenceKey) -> Bool {
        finishesCasts
    }

    func stop(in _: SpellHand, by key: ReferenceKey, losesPayment _: Bool) {
        stops.append(key)
    }

    func shout(_: ReferenceKey, by _: ReferenceKey) -> Bool {
        finishesCasts
    }

    func drink(_: FormID, by _: ReferenceKey) -> Bool {
        true
    }
}
