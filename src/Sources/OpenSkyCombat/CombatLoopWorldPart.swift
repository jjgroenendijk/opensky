// The combat loop's world over the shared combat state. An NPC swings or shoots the
// weapon it has equipped (docs/skyrim/combat/loop.md).

import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

/// What the combat loop reads and changes, over the shared combat state.
final class CombatLoopWorldPart: CombatSharedPart, CombatLoopWorld {
    var combatPlayer: MeleeAttacker {
        shared.meleeAttacker
    }

    func combatActors() -> [CombatActorObservation] {
        shared.world.residentActors()
    }

    func combatActor(key: ReferenceKey) -> CombatActorObservation? {
        shared.world.residentActor(key: key)
    }

    /// The actor the player last hurt, while it lives and stands within
    /// `enemyBarRange` of `playerFeet`. The HUD names it under the compass.
    func engagedEnemy(playerFeet: SIMD3<Float>) -> CombatActorObservation? {
        guard
            let key = shared.playerStruckTarget,
            let actor = combatActor(key: key),
            !actor.isDead,
            simd_distance(actor.feet, playerFeet) <= Self.enemyBarRange
        else { return nil }
        return actor
    }

    /// About the distance at which a fight breaks off.
    static let enemyBarRange: Float = 4096

    func combatHostility(of key: ReferenceKey) -> ActorHostility {
        shared.world.hostility(of: key)
    }

    @discardableResult
    func setCombatHostility(_ hostility: ActorHostility, on key: ReferenceKey) -> Bool {
        shared.world.setHostility(hostility, on: key)
    }

    @discardableResult
    func applyCombatDamage(_ amount: Float, to key: ReferenceKey) -> Bool {
        SharedCalls(owner: self).applyDamage(amount, to: key)
    }

    /// An NPC's blow keeps its attacker, so its death push points away from it.
    @discardableResult
    func applyCombatBlow(_ amount: Float, to key: ReferenceKey, blow: CombatBlow) -> Bool {
        CombatSteps(owner: self).applyCombatBlow(amount, to: key, blow: blow)
    }

    func combatInfluence(of key: ReferenceKey) -> ActorMagicInfluence {
        ActorReads(owner: self).combatInfluence(of: key)
    }

    /// A package that ignores combat, a knockdown, or a kill move holds the actor out of
    /// the fight.
    func combatIgnoredByPackage(_ key: ReferenceKey) -> Bool {
        WorldReads(owner: self).combatIgnoredByPackage(key)
    }

    /// `Confidence` is actor value 1 (UESP "Actor Value Indices").
    func combatTemperament(
        of key: ReferenceKey, toward target: ReferenceKey
    ) -> CombatTemperament? {
        CombatSteps(owner: self).combatTemperament(of: key, toward: target)
    }

    /// `Assistance` is actor value 5 and `Aggression` 0 (UESP "Actor Value Indices").
    func combatAssists(_ helper: ReferenceKey, ally: ReferenceKey) -> Bool {
        ActorReads(owner: self).combatAssists(helper, ally: ally)
    }

    static let aggressionIndex: Int32 = 0
    static let confidenceIndex: Int32 = 1
    static let moralityIndex: Int32 = 3
    static let assistanceIndex: Int32 = 5

    func combatBlock(of key: ReferenceKey) -> MeleeBlockKind? {
        WorldReads(owner: self).combatBlock(of: key)
    }

    func combatWearsShield(_ key: ReferenceKey) -> Bool {
        WorldReads(owner: self).combatWearsShield(key)
    }

    func combatLeftHandItem(of key: ReferenceKey) -> CombatHandType? {
        ActorReads(owner: self).combatLeftHandItem(of: key)
    }

    func combatShieldRating(of key: ReferenceKey) -> Float? {
        WorldReads(owner: self).combatShieldRating(of: key)
    }

    func combatPlayerMelee() -> CombatPlayerMelee? {
        WorldReads(owner: self).combatPlayerMelee()
    }

    /// The same blocker's term the player's swing resolves, so both directions
    /// reduce a blow through one implementation.
    func combatBlockMultiplier(of key: ReferenceKey) -> Float {
        WorldReads(owner: self).combatBlockMultiplier(of: key)
    }

    func applyCombatBlockStamina(_ damage: MeleeDamageResult, to blocker: ReferenceKey) {
        WorldReads(owner: self).applyCombatBlockStamina(damage, to: blocker)
    }

    func combatStrike(_ blow: CombatBlow, on target: ReferenceKey) -> WeaponStrike {
        WorldReads(owner: self).combatStrike(blow, on: target)
    }

    func applyCombatHitSpell(_ blow: CombatBlow, on target: ReferenceKey) {
        WorldReads(owner: self).applyCombatHitSpell(blow, on: target)
    }

    func combatSweeps(_ blow: CombatBlow) -> Bool {
        shared.perks.perkSweeps(blow)
    }

    func applyCombatSwingSpell(_ blow: CombatBlow, at target: ReferenceKey) {
        WorldReads(owner: self).applyCombatSwingSpell(blow, at: target)
    }

    func combatHitFacts(
        from attacker: ReferenceKey, on target: ReferenceKey, event: String, weaponStagger: Float
    ) -> HitReactionFacts {
        ActorReads(owner: self).combatHitFacts(
            from: attacker, on: target, event: event, weaponStagger: weaponStagger
        )
    }

    func combatAttacks(of attacker: ReferenceKey) -> [RaceAttack] {
        shared.world.attacks(of: attacker)
    }

    func combatStamina(of key: ReferenceKey) -> Float? {
        WorldReads(owner: self).combatStamina(of: key)
    }

    func knockDownCombatTarget(
        _ target: ReferenceKey, from source: SIMD3<Float>, magnitude: Float, staggerMult: Float
    ) {
        WorldReads(owner: self).knockDownCombatTarget(
            target,
            from: source,
            magnitude: magnitude,
            staggerMult: staggerMult
        )
    }

    func noteCombatHitReaction(_ report: HitReactionReport) {
        shared.note(report)
    }

    func combatAttackDisease(of attacker: ReferenceKey, event: String) -> ReferenceKey? {
        shared.world.attackDisease(of: attacker, event: event)
    }

    func combatDiseaseResist(of target: ReferenceKey) -> Float? {
        ActorReads(owner: self).combatDiseaseResist(of: target)
    }

    @discardableResult
    func contractCombatDisease(_ disease: ReferenceKey, on target: ReferenceKey) -> Bool {
        shared.world.contractDisease(disease, on: target)
    }

    func combatAwareness(
        of observer: ReferenceKey, toward target: ReferenceKey
    ) -> CombatAwareness {
        CombatSteps(owner: self).combatAwareness(of: observer, toward: target)
    }

    func combatHealthFraction(of key: ReferenceKey) -> Float {
        WorldReads(owner: self).combatHealthFraction(of: key)
    }

    func combatHealth(of key: ReferenceKey) -> Float {
        shared.world.health(of: key)?.current ?? 100
    }

    func combatDangerThreats() -> [DangerThreat] {
        CombatSteps(owner: self).combatDangerThreats()
    }

    /// The weapon in `key`'s right hand, with its tempering; unarmed without one.
    func combatWeapon(of key: ReferenceKey) -> MeleeWeaponProfile {
        WorldReads(owner: self).combatWeapon(of: key)
    }

    func combatLeftWeapon(of key: ReferenceKey) -> MeleeWeaponProfile? {
        ActorReads(owner: self).combatLeftWeapon(of: key)
    }

    func combatCarriedWeapons(of key: ReferenceKey) -> [CombatCarriedWeapon] {
        ActorReads(owner: self).carriedWeapons(of: key)
    }

    func equipCombatWeapon(_ item: FormID, on key: ReferenceKey) -> Bool {
        WorldReads(owner: self).equipCombatWeapon(item, on: key)
    }

    func combatAttackEvents(
        of key: ReferenceKey, right: CombatHandType, left: CombatHandType
    ) -> Set<String>? {
        shared.world.attackEvents(of: key, right: right, left: left)
    }

    func combatAttackTravel(
        of key: ReferenceKey, right: CombatHandType, left: CombatHandType
    ) -> Float {
        shared.world.attackTravel(of: key, right: right, left: left)
    }

    func combatBodyRadius(of key: ReferenceKey) -> Float {
        WorldReads(owner: self).combatBodyRadius(of: key)
    }

    func combatStyle(of key: ReferenceKey) -> CombatStyleTuning? {
        shared.world.combatStyle(of: key)
    }

    var combatInInterior: Bool {
        shared.world.isInInterior
    }

    func combatCasting(of key: ReferenceKey) -> CombatCastingProfile {
        WorldReads(owner: self).combatCasting(of: key)
    }

    /// A shout takes no hand, so there is nothing to ready.
    @discardableResult
    func beginCombatCast(_ option: CombatSpellOption, by key: ReferenceKey) -> Bool {
        option.purpose == .shout || shared.world.beginCast(option.spell, by: key)
    }

    @discardableResult
    func releaseCombatCast(_ option: CombatSpellOption, by key: ReferenceKey) -> Bool {
        let finished = option.purpose == .shout
            ? shared.world.shout(option.spell, by: key) : shared.world.releaseCast(by: key)
        shared.actorCastCount += finished ? 1 : 0
        if finished, let delay = option.scriptDelay, delay > 0 {
            shared.scriptSpellWaits[key] = delay
        }
        return finished
    }

    func cancelCombatCast(by key: ReferenceKey) {
        shared.world.cancelCast(by: key)
    }

    @discardableResult
    func moveCombatActor(_ key: ReferenceKey, to point: SIMD3<Float>) -> Bool {
        WorldReads(owner: self).moveCombatActor(key, to: point)
    }

    @discardableResult
    func moveCombatActor(
        _ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace?
    ) -> Bool {
        WorldReads(owner: self).moveCombatActor(key, to: point, pace: pace)
    }

    func turnCombatActor(_ key: ReferenceKey, toward point: SIMD3<Float>) {
        WorldReads(owner: self).turnCombatActor(key, toward: point)
    }

    func lookCombatActor(_ key: ReferenceKey, at target: ReferenceKey?, seconds: Float?) {
        WorldReads(owner: self).lookCombatActor(key, at: target, seconds: seconds)
    }

    func stopCombatMovement(of key: ReferenceKey) {
        WorldReads(owner: self).stopCombatMovement(of: key)
    }

    func resumeCombatPackage(for key: ReferenceKey) {
        WorldReads(owner: self).resumeCombatPackage(for: key)
    }

    /// Single-clip playback, because NPCs carry no behavior graph.
    @discardableResult
    func playCombatClip(_ clip: CombatActorClip, on key: ReferenceKey) -> Bool {
        shared.world.playReaction(clip, on: key)
    }

    var combatTransients: CombatTransientCounts {
        CombatSteps(owner: self).combatTransients
    }

    @discardableResult
    func trimCombatTransients(to limits: CombatTransientLimits) -> CombatTransientCounts {
        CombatSteps(owner: self).trimCombatTransients(to: limits)
    }

    func despawnCombatTransients() {
        CombatSteps(owner: self).despawnCombatTransients()
    }

    func setCombatMusicActive(_ active: Bool) {
        CombatSteps(owner: self).setCombatMusicActive(active)
    }

    func combatBlockSkill(of key: ReferenceKey) -> Float {
        WorldReads(owner: self).combatBlockSkill(of: key)
    }

    func startCombatKillMove(
        by actor: ReferenceKey, on target: ReferenceKey, damage: Float, action: String
    ) -> Bool {
        SharedCalls(owner: self)
            .startKillMove(by: actor, on: target, damage: damage, action: action)
    }
}

extension CombatLoopWorldPart {
    func combatDestructibles(within radius: Float, of center: SIMD3<Float>) -> [MeleeTarget] {
        WorldReads(owner: self).combatDestructibles(within: radius, of: center)
    }

    func damageCombatDestructible(_ object: ReferenceKey, amount: Float) {
        WorldReads(owner: self).damageCombatDestructible(object, amount: amount)
    }

    func combatFlies(_ key: ReferenceKey) -> Bool {
        shared.world.actorFlies(key)
    }

    func combatIsChild(_ key: ReferenceKey) -> Bool {
        shared.world.actorIsChild(key)
    }

    func writeCombatActorVariable(
        _ value: BehaviorVariableValue, named name: String, on actor: ReferenceKey
    ) {
        WorldReads(owner: self).writeCombatActorVariable(value, named: name, on: actor)
    }

    func combatActorVariable(named name: String, on actor: ReferenceKey) -> BehaviorVariableValue? {
        WorldReads(owner: self).combatActorVariable(named: name, on: actor)
    }

    func combatGraphIsAttackReady(_ actor: ReferenceKey) -> Bool? {
        WorldReads(owner: self).combatGraphIsAttackReady(actor)
    }

    func combatIsInKillMove(_ actor: ReferenceKey) -> Bool {
        shared.world.isInKillMove(actor)
    }

    func combatUsesFurniture(_ actor: ReferenceKey) -> Bool {
        shared.world.usesFurniture(actor)
    }

    func combatPackageWeaponDrawnActors() -> Set<ReferenceKey> {
        WorldReads(owner: self).combatPackageWeaponDrawnActors()
    }

    func combatPackageWeaponsAwayActors() -> Set<ReferenceKey> {
        SharedCalls(owner: self).packageWeaponsAwayActors()
    }

    func combatGraphIsEquipping(_ actor: ReferenceKey) -> Bool {
        WorldReads(owner: self).combatGraphIsEquipping(actor)
    }

    func combatReaction(toPlayerOf key: ReferenceKey) -> ActorReaction? {
        shared.world.reaction(of: key, toward: .player)
    }

    func combatReaction(of observer: ReferenceKey, toward target: ReferenceKey) -> ActorReaction? {
        shared.world.reaction(of: observer, toward: target)
    }

    func combatIsHostile(_ observer: ReferenceKey, toward target: ReferenceKey) -> Bool {
        shared.world.isHostile(observer, toward: target)
    }

    func combatAggroRadius(of key: ReferenceKey) -> AggroRadius? {
        shared.world.aggroRadius(of: key)
    }

    func sayCombatWarning(by key: ReferenceKey, to target: ReferenceKey) {
        shared.world.sayWarning(by: key, to: target)
    }

    func sayCombatBash(by key: ReferenceKey, to target: ReferenceKey) {
        shared.world.sayBash(by: key, to: target)
    }
}

extension CombatLoopWorldPart {
    /// Calls that reach the shared damage, movement, and weapon damage parts.
    struct SharedCalls {
        unowned let owner: CombatLoopWorldPart

        func applyDamage(_ amount: Float, to key: ReferenceKey) -> Bool {
            owner.shared.damage.applyHealthDamage(amount, to: key, attacker: nil)
        }

        func startKillMove(
            by actor: ReferenceKey, on target: ReferenceKey, damage: Float, action: String
        ) -> Bool {
            owner.shared.damage
                .startCombatKillMove(by: actor, on: target, damage: damage, action: action)
        }

        func packageWeaponsAwayActors() -> Set<ReferenceKey> {
            owner.shared.world.movement.packageWeaponsAwayActors()
        }

        var armourFactors: (scaling: Float, base: Float) {
            let damage = owner.shared.weaponDamage
            return (damage.armorScalingFactor, damage.armorBaseFactor)
        }
    }
}

extension CombatLoopWorldPart {
    func combatIsTeammate(_ key: ReferenceKey) -> Bool {
        shared.world.isPlayerTeammate(key)
    }

    /// `Morality` is actor value 3 (UESP "Actor Value Indices").
    func combatMorality(of key: ReferenceKey) -> Float {
        guard shared.usesTemperament else { return 0 }
        return shared.world.actorValues(of: key)?(Self.moralityIndex) ?? 0
    }

    func combatCrimeStanding(
        of actor: ReferenceKey, judgedBy helper: ReferenceKey
    ) -> CombatCrimeStanding {
        CombatSteps(owner: self).combatCrimeStanding(of: actor, judgedBy: helper)
    }

    func combatIsGuard(_ key: ReferenceKey) -> Bool {
        shared.world.isGuard(key)
    }

    func combatAttacksPlayerOnSightForCrimes(_ key: ReferenceKey) -> Bool {
        shared.world.attacksPlayerOnSightForCrimes(key)
    }
}

extension CombatLoopWorldPart {
    /// Reads the combat facts of one actor: its influence, temperament, awareness, hands, and crime
    /// standing.
    struct ActorReads {
        unowned let owner: CombatLoopWorldPart

        func combatInfluence(of key: ReferenceKey) -> ActorMagicInfluence {
            owner.shared.world.gearReads.magicInfluence(of: key)
        }

        func combatTemperament(
            of key: ReferenceKey, toward target: ReferenceKey
        ) -> CombatTemperament? {
            guard
                owner.shared.usesTemperament,
                let confidence = owner.shared.world
                    .actorValues(of: key)?(CombatLoopWorldPart.confidenceIndex)
            else { return nil }
            return CombatTemperament(
                confidence: confidence,
                modifier: CombatTemperament.modifier(
                    for: key, range: owner.shared.combatAI.confidenceModifierRange
                ),
                strengthRatio: CombatTemperament.strengthRatio(
                    level: owner.shared.world.level(of: key) ?? 1,
                    healthFraction: owner.combatHealthFraction(of: key),
                    targetLevel: owner.shared.world.level(of: target) ?? 1,
                    targetHealthFraction: owner.combatHealthFraction(of: target)
                ),
                settings: owner.shared.combatAI
            )
        }

        func combatAssists(_ helper: ReferenceKey, ally: ReferenceKey) -> Bool {
            guard
                owner.shared.usesTemperament,
                let value = owner.shared.world
                    .actorValues(of: helper)?(CombatLoopWorldPart.assistanceIndex),
                let reaction = owner.shared.world.reaction(of: helper, toward: ally)
            else { return false }
            return CombatAssistance(value: value)
                .helps(reaction, allyAggression: owner.combatAggression(of: ally))
        }

        func combatHitFacts(
            from attacker: ReferenceKey, on target: ReferenceKey, event: String,
            weaponStagger: Float
        ) -> HitReactionFacts {
            owner.shared.strikes.hitFacts(
                attacker: attacker, target: target, event: event,
                weaponStagger: weaponStagger
            )
        }

        func combatDiseaseResist(of target: ReferenceKey) -> Float? {
            DiseaseContraction.resistIndex
                .flatMap { owner.shared.world.actorValues(of: target)?($0) }
        }

        func combatAwareness(
            of observer: ReferenceKey, toward target: ReferenceKey
        ) -> CombatAwareness {
            owner.shared.world.awareness(of: observer, toward: target)
        }

        func combatLeftHandItem(of key: ReferenceKey) -> CombatHandType? {
            guard let items = owner.shared.items else { return nil }
            let reads = owner.shared.world.gearReads
            var found: CombatHandType?
            for worn in reads.equippedItems(of: key)
                where items.weapon(worn.item) == nil
                && reads.equipment?.occupancy(of: worn.item).hands.contains(.leftHand) == true
            {
                if items.armor[worn.item.rawValue] != nil {
                    return .shield
                }
                found = .torch
            }
            return found
        }

        func combatLeftWeapon(of key: ReferenceKey) -> MeleeWeaponProfile? {
            handWeapon(of: key, \.left).flatMap { $0.handType.isOneHandedMelee ? $0 : nil }
        }

        /// Melee weapons and bows with arrows; no staff, and nothing kept for the player.
        func carriedWeapons(of key: ReferenceKey) -> [CombatCarriedWeapon] {
            guard let items = owner.shared.items else { return [] }
            let reads = owner.shared.world.gearReads
            let carried = reads.carriedItems(of: key)
            let equipped = Set(reads.equippedItems(of: key).map(\.item))
            var seen = Set<FormID>()
            return carried.compactMap { item in
                guard
                    seen.insert(item).inserted, let weapon = items.weapon(item),
                    !weapon.moreFlags.contains(.playerOnly)
                else { return nil }
                let profile = MeleeWeaponProfile(weapon: weapon)
                switch profile.handType {
                case .staff, .spell, .shield, .torch:
                    return nil
                case .bow, .crossbow:
                    let arrow = CombatCore.arrow(
                        carried: carried, bolts: profile.handType == .crossbow,
                        resolve: items.archeryAmmunition
                    )
                    guard arrow != nil else { return nil }
                default:
                    break
                }
                return CombatCarriedWeapon(
                    item: item, profile: profile, flags: weapon.moreFlags,
                    isEquipped: equipped.contains(item), value: Int64(weapon.itemValue.value)
                )
            }
        }

        func handWeapon(
            of key: ReferenceKey, _ hand: KeyPath<WornWeapons, FormID?>
        ) -> MeleeWeaponProfile? {
            guard let items = owner.shared.items else { return nil }
            let reads = owner.shared.world.gearReads
            let worn = reads.equippedItems(of: key)
            let hands = WornWeapons.resolve(
                in: worn.map(\.item),
                leftHand: reads.leftHand(of: key)
            ) {
                items.weapon($0) == nil ? nil : reads.equipment?.occupancy(of: $0)
                    .hands ?? .rightHand
            }
            guard
                let item = hands[keyPath: hand],
                let weapon = items.weapon(item) else { return nil }
            let level = worn.first { $0.item == item }?.temperLevel ?? 0
            return MeleeWeaponProfile(weapon: weapon).tempered(level: level)
        }

        func combatCrimeStanding(
            of actor: ReferenceKey, judgedBy helper: ReferenceKey
        ) -> CombatCrimeStanding {
            owner.shared.world.crimeStanding(of: actor, judgedBy: helper)
        }
    }
}
