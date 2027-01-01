// The magic items of an NPC fighter, rated against its combat target
// (docs/skyrim/combat/magic-choice.md).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

/// Who rates, and against whom.
nonisolated struct CombatMagicPair: Equatable, Sendable {
    let caster: ReferenceKey
    let target: ReferenceKey
}

struct CombatMagicItemReads {
    unowned let owner: CombatLoopWorldPart
    let pair: CombatMagicPair

    private var port: any CombatMagicPort {
        owner.shared.world.magic
    }

    func facts() -> CombatMagicFacts {
        var facts = CombatMagicFacts()
        guard owner.shared.allowsActorCasting, let caster = port.caster(of: pair.caster)
        else { return facts }
        facts.magicka = caster.magicka
        facts.magickaMaximum = caster.magickaMaximum
        facts.magickaRegeneration = caster.magickaRegeneration
        facts.staffCharge = caster.staffCharge
        facts.isReanimated = caster.isReanimated
        let rule = owner.shared.world.gearReads.weaponRule(of: pair.caster)
        let loss = targetLoss()
        facts.items = port.magicSources(of: pair.caster, heldOnly: false).compactMap { source in
            guard
                isAllowed(source, by: rule, voice: caster.voice),
                let slots = Self.slots(of: source, rule: rule) else { return nil }
            return item(source, in: slots, loss: loss)
        }
        return facts
    }

    /// A staff that the caster does not carry, as it could use it.
    func found(_ staff: NPCMagicSource) -> CombatMagicItem? {
        let rule = owner.shared.world.gearReads.weaponRule(of: pair.caster)
        guard
            isAllowed(staff, by: rule, voice: CombatVoice()),
            let slots = Self.slots(of: staff, rule: rule) else { return nil }
        return item(staff, in: slots, loss: targetLoss())
    }

    /// A shout counts only while the recovery left is short.
    static let longestRecovery: Float = 5

    private func isAllowed(
        _ source: NPCMagicSource, by rule: RaceWeaponRule, voice: CombatVoice
    ) -> Bool {
        switch source.origin {
        case .shout:
            return voice.recovery <= Self.longestRecovery
        case let .staff(item):
            guard let weapon = owner.shared.items?.weapon(item) else { return false }
            return !weapon.moreFlags.contains(.playerOnly) && rule.allows(type: .staff, hands: [])
        default:
            return true
        }
    }

    /// The slots a source takes on a race, or nil when the race lacks them.
    static func slots(of source: NPCMagicSource, rule: RaceWeaponRule) -> CombatMagicSlots? {
        switch source.origin {
        case .shout: return rule.hasVoice ? .fixed(.voice) : nil
        case .potion: return rule.hasPotionSlot ? .fixed(.potion) : nil
        case .spell, .scroll, .staff: break
        }
        guard var hands = source.hands else { return nil }
        if case .staff = source.origin, rule.staffsInEitherHand, hands == .fixed(.rightHand) {
            hands = .choice([.rightHand, .leftHand])
        }
        guard let allowed = rule.allowed(hands) else { return nil }
        let open = CombatEquipmentSlots(allowed.candidates)
        if case .choice = allowed, open == .bothHands {
            return .eitherHand
        }
        return .fixed(open)
    }

    private func item(
        _ source: NPCMagicSource, in slots: CombatMagicSlots, loss: NPCSpellRating.Target
    ) -> CombatMagicItem? {
        let target = target(of: source, loss: loss)
        guard let rating = NPCSpellRating.rating(of: source, against: target) else { return nil }
        var made = CombatMagicItem(
            item: source.equipmentItem, spell: source.key, slots: slots, use: rating.use,
            rating: rating.score
        )
        let deciding = source.effects[rating.effect]
        made.targetsSelf = source.delivery == .selfTarget
        made.needsAim = source.delivery == .aimed || source.delivery == .targetActor
        made.isConcentration = source.castingType == .concentration
        made.chargeSeconds = source.chargeSeconds
        made.cost = source.cost
        made.copies = source.copies
        made.heldIn = source.heldIn.reduce(into: []) { $0.formUnion(CombatEquipmentSlots($1)) }
        made.range = range(of: source)
        made.order = source.order
        made.deciding = CombatDecidingEffect(effect: deciding)
        made.scriptDelay = source.scriptDelay
        if made.use.kind.isRestore {
            made.restores = max(deciding.item.magnitude, 0) * max(made.use.duration, 1)
        }
        if made.use.kind == .boundWeapon {
            addBoundWeapon(of: deciding, to: &made)
        }
        return refreshed(made)
    }

    /// Whether the item runs on its receiver already, and whether its conditions pass there.
    func refreshed(_ item: CombatMagicItem) -> CombatMagicItem {
        guard let deciding = item.deciding?.effect else { return item }
        let receiver = item.targetsSelf ? pair.caster : pair.target
        var item = item
        item.isActive = port.isRunning(item.spell, on: receiver)
        guard item.use.kind == .reanimate else {
            item.conditionsPass = port.allows(deciding, on: receiver, by: pair.caster)
            return item
        }
        item.corpse = body(for: deciding)
        item.conditionsPass = item.corpse != nil
        return item
    }

    // MARK: - The target's side of the rating

    /// Losing `Magicka` hurts an actor that holds magic, and losing `Stamina` one that swings
    /// a melee weapon or its bare hand.
    private func targetLoss() -> NPCSpellRating.Target {
        let reads = CombatLoopWorldPart.ActorReads(owner: owner)
        let caster = port.caster(of: pair.target)
        let casts = caster.map { !$0.readied.isEmpty || !$0.staffCharge.isEmpty } ?? false
        let right = reads.handWeapon(of: pair.target, \.right)?.handType
        let swings = right.map { !$0.isRanged && $0 != .staff && $0 != .spell }
            ?? (caster?.readied[.right] == nil)
        var target = NPCSpellRating.Target()
        target.losesMagicka = casts && isAboveDrainShare("Magicka")
        target.losesStamina = swings && isAboveDrainShare("Stamina")
        return target
    }

    private func target(
        of source: NPCMagicSource, loss: NPCSpellRating.Target
    ) -> NPCSpellRating.Target {
        var target = loss
        for (index, effect) in source.effects.enumerated() {
            guard let data = effect.effect?.effect.data, data.flags.contains(.hostile)
            else { continue }
            target.resistance[index] = resistance(to: data, isPoison: source.isPoison)
        }
        return target
    }

    /// The general resistance counts, and the one the effect names when that is another one.
    private func resistance(to data: MagicEffectData, isPoison: Bool) -> Float {
        let general = ActorValueIdentity.index(named: isPoison ? "Poison Resist" : "Resist Magic")
        let own = data.resistanceActorValue
        let second = own >= 0 && own != general ? value(own) : nil
        return NPCSpellRating.Target.factor(
            general.map(value) ?? 0, second, isPlayer: pair.target == .player
        )
    }

    private func value(_ index: Int32) -> Float {
        owner.shared.world.actorValues(of: pair.target)?(index) ?? 0
    }

    private func isAboveDrainShare(_ name: String) -> Bool {
        ActorValueIdentity.index(named: name)
            .flatMap { port.share(of: $0, of: pair.target) }
            .map { $0 > NPCSpellRating.Target.drainShare } ?? false
    }

    // MARK: - The range

    /// The delivery decides it; only an aimed item asks its projectile
    /// (docs/skyrim/combat/magic-choice.md#ranges).
    private func range(of source: NPCMagicSource) -> CombatEquipmentRange? {
        switch source.delivery {
        case .targetActor, .targetLocation:
            return CombatMagicRange.placed
        case .aimed:
            guard
                let id = source.projectile,
                let record = owner.shared.items?.projectiles[id.rawValue]
            else { return nil }
            let profile = ProjectileProfile(record: record)
            return CombatMagicRange.aimed(
                reach: Self.reach(of: profile),
                blastRadius: owner.shared.explosions.spec(itemLink: profile.explosion)?.radius ?? 0
            )
        default:
            return nil
        }
    }

    /// The longest range of the hostile magic that `pair.caster` holds.
    func heldRange() -> Float? {
        port.magicSources(of: pair.caster, heldOnly: true).filter { source in
            source.effects.contains {
                $0.effect?.effect.data?.flags.contains(.hostile) == true
            }
        }.compactMap { range(of: $0)?.maximum }.max()
    }

    static func reach(of profile: ProjectileProfile) -> Float {
        let fliesStraight = profile.isHitscan || profile.kind == .flame || profile.aimGravity == 0
        return fliesStraight ? profile.range : NPCArcheryRange.ballisticRange(
            speed: profile.speed, gravity: profile.aimGravity
        )
    }

    // MARK: - Bodies and bound weapons

    /// How far a reanimation looks for a body.
    static let bodyDistance: Float = 1024

    /// The body of the highest level that `effect` can raise.
    func body(for effect: ResolvedSpellEffect) -> ReferenceKey? {
        let bodies = owner.shared.world.residentActors()
        guard let caster = bodies.first(where: { $0.key == pair.caster }) else { return nil }
        return bodies.filter {
            $0.isDead && distance($0.feet, caster.feet) <= Self.bodyDistance
                && port.allows(effect, on: $0.key, by: pair.caster)
        }.max {
            let levels = (
                owner.shared.world.level(of: $0.key) ?? 0,
                owner.shared.world.level(of: $1.key) ?? 0
            )
            return levels.0 == levels.1 ? $0.key > $1.key : levels.0 < levels.1
        }?.key
    }

    private func addBoundWeapon(
        of effect: ResolvedSpellEffect, to item: inout CombatMagicItem
    ) {
        guard
            let id = port.boundWeapon(of: effect),
            let made = CombatEquipmentReads(owner: owner).weapon(id, of: pair.caster)
        else { return }
        item.boundWeapon = made
    }
}

nonisolated extension NPCMagicSource {
    var equipmentItem: CombatEquipmentItem {
        switch origin {
        case .spell: .spell(key)
        case let .scroll(item): .scroll(item)
        case let .staff(item): .staff(item)
        case let .shout(shout): .shout(shout)
        case let .potion(item): .potion(item)
        }
    }

    /// The longest time a Script effect asks for before the next cast.
    var scriptDelay: Float? {
        effects.compactMap(\.effect?.effect.data).filter { $0.archetype == .script }
            .map(\.scriptAIDelay).max()
    }
}
