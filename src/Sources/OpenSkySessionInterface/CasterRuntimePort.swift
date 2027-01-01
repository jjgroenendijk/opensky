public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
public import OpenSkyProgressionInterface

/// What the world adapters use of `CasterRuntime`.
public protocol CasterRuntimePort: SpellCasting {
    associatedtype SpellCastState: SpellCastStatePort
    associatedtype SpellbookRuntime: SpellbookRuntimePort
    @discardableResult func begin(
        _ hand: SpellHand,
        on caster: ActorValueHolder
    ) -> SpellCastOutcome
    /// Starts one cast with both hands of an NPC, led by the left one.
    @discardableResult func beginDual(on caster: ActorValueHolder) -> SpellCastOutcome
    /// Breaks the cast off. The paid part comes back unless `losesPayment`.
    func cancel(_ hand: SpellHand, on caster: ActorValueHolder, losesPayment: Bool)
    func isCasting(_ caster: ReferenceKey) -> Bool
    var perks: (any PerkAccess)? { get set }
    func phase(of hand: SpellHand, on caster: ReferenceKey) -> SpellCastPhase
    @discardableResult func release(
        _ hand: SpellHand,
        on caster: ActorValueHolder
    ) -> SpellCastOutcome
    var spellbook: SpellbookRuntime { get }
    /// The staff in `hand` of `caster`, as a spell, and the charge it has left.
    func heldStaff(
        of caster: ActorValueHolder, in hand: SpellHand
    ) -> (spell: ResolvedSpell, charge: Float)?
    func state(of hand: SpellHand, on caster: ReferenceKey) -> SpellCastState
    /// Every hand that holds a concentration spell now, with the seconds it has been held.
    var concentratingHands: [ConcentratingHand] { get }
}

/// The default arguments a protocol requirement cannot carry.
extension CasterRuntimePort {
    @discardableResult public func state(of hand: SpellHand) -> SpellCastState {
        state(of: hand, on: .player)
    }

    @discardableResult public func phase(of hand: SpellHand) -> SpellCastPhase {
        phase(of: hand, on: .player)
    }
}
