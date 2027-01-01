// A `CombatWorld` over plain dictionaries, for `CombatCoordinatorTests`. Each
// write is recorded so a test can check what the coordinator asked for.

@testable import OpenSkyActorsInterface
@testable import OpenSkyBehavior
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import OpenSkyConditions
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyInventoryInterface
@testable import OpenSkyMagicInterface
@testable import OpenSkyPhysics
@testable import OpenSkyProgressionInterface
import OpenSkyRenderCore
@testable import OpenSkyWorldState
import simd

@MainActor
final class FakeCoordinatorWorld: CombatWorld, CombatActorMotion, CombatReporting, CombatPerkReads,
    CombatGearReads
{
    var actors: [CombatActorObservation] = []
    var selected: ReferenceKey?
    var playerViewFOVYRadians: Float?
    var playerViewAspect: Float?
    var playerMount: ReferenceKey?
    var hostilities: [ReferenceKey: ActorHostility] = [:]
    /// The members of each faction.
    var factionMembers: [ReferenceKey: Set<ReferenceKey>] = [:]
    var values: [ReferenceKey: [Int32: Float]] = [:]
    var perkMultipliers: [ReferenceKey: Float] = [:]
    /// Every actor's perks at an entry point: `value * factor + addend`.
    var perkFactors: [PerkEntryPoint: Float] = [:]
    var perkAddends: [PerkEntryPoint: Float] = [:]
    /// The spell each picking entry point chooses.
    var perkSpells: [PerkEntryPoint: ResolvedSpell] = [:]
    var perkTexts: [PerkEntryPoint: [String]] = [:]
    /// The owner and subjects of the last question at each entry point.
    private(set) var perkQuestions: [PerkEntryPoint: PerkEvaluationSubjects] = [:]
    private(set) var spellHits: [SpellHit] = []
    var healths: [ReferenceKey: (current: Float, maximum: Float)] = [:]
    var raceFlags: [ReferenceKey: RaceProperties.Flags2] = [:]
    var perkEntriesOwned: Set<PerkEntryPoint> = []
    var equipped: [ReferenceKey: [(item: FormID, temperLevel: Int32)]] = [:]
    var leftHands: [ReferenceKey: LeftHandHold] = [:]
    var carried: [ReferenceKey: [FormID]] = [:]
    var unkillable: Set<ReferenceKey> = []
    var inKillMove: Set<ReferenceKey> = []
    var painless: Set<ReferenceKey> = []
    /// Actors no hit costs health.
    var unhurt: Set<ReferenceKey> = []
    /// The race attack data of each actor, by its graph event.
    var attackDatas: [ReferenceKey: [String: RaceAttack.Properties]] = [:]
    var referenceScales: [ReferenceKey: Float] = [:]
    var knockedDown: Set<ReferenceKey> = []
    var flyers: Set<ReferenceKey> = []
    /// Actors whose package ignores combat.
    var combatIgnorers: Set<ReferenceKey> = []
    var playsKillMoves = true
    private(set) var killMoves: [KillMoveAttempt] = []
    let magicPort = FakeCombatMagicPort()
    var magic: any CombatMagicPort {
        magicPort
    }

    var styles: [ReferenceKey: CombatStyleTuning] = [:]
    /// Who each observer has detected; everyone else is unaware.
    var detects: [ReferenceKey: Set<ReferenceKey>] = [:]
    var bodyTransients = CombatTransientCounts.none
    var trimmedBodies = CombatTransientCounts.none

    private(set) var damage: [(key: ReferenceKey, amount: Float)] = []
    private(set) var staminaDamage: [(key: ReferenceKey, amount: Float)] = []
    private(set) var attackStamina: [(key: ReferenceKey, amount: Float)] = []
    private(set) var warnings: [[ReferenceKey]] = []
    private(set) var raisedEvents: [String] = []
    private(set) var spawned: [ReferenceSpawnState] = []
    private var nextKey: UInt64 = 100

    var playerAttacker: MeleeAttacker? = MeleeAttacker(key: .player, feet: SIMD3(), facing: 0)
    var pickups: any CombatPickupPort = NoCombatPickups()

    var playerShooter: ProjectileShooter?
    var teammates: Set<ReferenceKey> = []

    func isPlayerTeammate(_ key: ReferenceKey) -> Bool {
        teammates.contains(key)
    }

    var equipment: (any EquipmentAccess)? {
        nil
    }

    func residentActors() -> [CombatActorObservation] {
        actors
    }

    func selectedActor() -> ReferenceKey? {
        selected
    }

    func combatStyle(of key: ReferenceKey) -> CombatStyleTuning? {
        styles[key]
    }

    /// The health every spell takes, for the kill cam's release check.
    var spellDamage: Float = 0

    func spellHealthDamage(_: SpellPayload) -> Float {
        spellDamage
    }

    func hostility(of key: ReferenceKey) -> ActorHostility {
        hostilities[key] ?? .neutral
    }

    func setHostility(_ hostility: ActorHostility, on key: ReferenceKey) -> Bool {
        hostilities[key] = hostility
        return true
    }

    func awareness(of observer: ReferenceKey, toward target: ReferenceKey) -> CombatAwareness {
        detects[observer]?.contains(target) == true ? .detected(at: SIMD3()) : .unaware
    }

    func actorValues(of key: ReferenceKey) -> ((Int32) -> Float?)? {
        guard let entries = values[key] else { return nil }
        return { entries[$0] }
    }

    func perkModified(
        _ value: Float,
        at entryPoint: PerkEntryPoint,
        on _: ReferenceKey,
        given conditions: (subjects: PerkEvaluationSubjects, seams: ConditionContext)
    ) -> Float {
        perkQuestions[entryPoint] = conditions.subjects
        return value * (perkFactors[entryPoint] ?? 1) + (perkAddends[entryPoint] ?? 0)
    }

    func perkChoices(
        at entryPoint: PerkEntryPoint,
        on _: ReferenceKey,
        subjects: PerkEvaluationSubjects,
        seams _: ConditionContext
    ) -> [PerkEntryPointChoice] {
        perkQuestions[entryPoint] = subjects
        if let texts = perkTexts[entryPoint] {
            return texts.map { PerkEntryPointChoice(text: $0) }
        }
        guard let spell = perkSpells[entryPoint] else { return [] }
        return [PerkEntryPointChoice(spell: spell)]
    }

    func ownsPerkEntry(at entryPoint: PerkEntryPoint, on _: ReferenceKey) -> Bool {
        perkEntriesOwned.contains(entryPoint)
    }

    func health(of key: ReferenceKey) -> (current: Float, maximum: Float)? {
        healths[key]
    }

    func actorName(of key: ReferenceKey) -> String? {
        key == .player ? nil : "Bandit"
    }

    func canBeKilled(_ target: ReferenceKey, by _: ReferenceKey) -> Bool {
        !unkillable.contains(target)
    }

    func startKillMove(_ attempt: KillMoveAttempt) -> Bool {
        killMoves.append(attempt)
        return playsKillMoves
    }

    func isInKillMove(_ key: ReferenceKey) -> Bool {
        inKillMove.contains(key)
    }

    func damageHealth(by amount: Float, of key: ReferenceKey) -> Bool {
        damage.append((key, amount))
        return true
    }

    func damageStamina(by amount: Float, of key: ReferenceKey) {
        staminaDamage.append((key, amount))
    }

    func leftHand(of key: ReferenceKey) -> LeftHandHold? {
        leftHands[key]
    }

    func temperLevel(of _: FormID) -> Int32 {
        0
    }

    func hasReadiedSpell(in _: SpellHand) -> Bool {
        false
    }

    func playerCarriedItems() -> [FormID] {
        []
    }

    func removeOneFromPlayer(_: FormID) -> Bool {
        false
    }

    private(set) var spentAmmunition: [(item: FormID, key: ReferenceKey)] = []
    /// Ammunition an actor has none of.
    var emptyQuivers: Set<ReferenceKey> = []

    func removeOne(_ item: FormID, from key: ReferenceKey) -> Bool {
        guard !emptyQuivers.contains(key) else { return false }
        spentAmmunition.append((item, key))
        return true
    }

    func sayWarning(by key: ReferenceKey, to target: ReferenceKey) {
        warnings.append([key, target])
    }

    func moveActor(_: ReferenceKey, to _: SIMD3<Float>) -> Bool {
        true
    }

    var calls = CoordinatorCallLog()

    func stopActor(_: ReferenceKey) {}

    var looks: [ReferenceKey: (target: ReferenceKey?, seconds: Float?)] = [:]
    func lookActor(_ key: ReferenceKey, at target: ReferenceKey?, seconds: Float?) {
        looks[key] = (target, seconds)
    }

    func resumePackage(for _: ReferenceKey) {}

    func raisePlayerGraphEvent(_ name: String) -> Bool {
        raisedEvents.append(name)
        return true
    }

    func writePlayerGraphVariable(_: BehaviorVariableValue, named _: String) {}

    private(set) var actorGraphEvents: [ReferenceKey: [String]] = [:]
    private(set) var actorGraphVariables: [ReferenceKey: [String: BehaviorVariableValue]] = [:]

    func raiseActorGraphEvent(_ name: String, on key: ReferenceKey) -> Bool {
        actorGraphEvents[key, default: []].append(name)
        return true
    }

    func writeActorGraphVariable(
        _ value: BehaviorVariableValue, named name: String, on key: ReferenceKey
    ) {
        actorGraphVariables[key, default: [:]][name] = value
    }

    func actorGraphVariable(named name: String, on key: ReferenceKey) -> BehaviorVariableValue? {
        actorGraphVariables[key]?[name]
    }

    var graphHandled: Bool?

    func playReaction(_: CombatActorClip, on _: ReferenceKey) -> Bool {
        false
    }

    var bloodless: Set<ReferenceKey> = []
    var unarmedSet: FormID?

    var sweepHit: ShapeSweepHit?
    private(set) var sweeps: [ShapeSweepQuery] = []

    func sweep(_ query: ShapeSweepQuery, meeting _: Set<UInt8>?) -> ShapeSweepHit? {
        sweep(query)
    }

    func sweep(_ query: ShapeSweepQuery) -> ShapeSweepHit? {
        sweeps.append(query)
        return sweepHit
    }

    var groundHitResult: TerrainRayHit?

    func groundHit(
        from _: SIMD3<Float>, along _: SIMD3<Float>, within _: Float
    ) -> TerrainRayHit? {
        groundHitResult
    }

    var struckParts: [ReferenceKey: StruckBodyPart] = [:]
    var struckAims: [SIMD3<Float>] = []
    /// Every actor's posed nodes by name.
    var nodePoints: [String: SIMD3<Float>] = [:]
    var aimPoints: [ReferenceKey: SIMD3<Float>] = [:]
    var aimDrifts: [ReferenceKey: [SIMD3<Float>]] = [:]
    private(set) var limbDamage: [LimbDamageCall] = []

    func baseActorValue(at index: Int32, of key: ReferenceKey) -> Float? {
        values[key]?[index]
    }

    func damageActorValue(at index: Int32, by amount: Float, of key: ReferenceKey) {
        limbDamage.append(LimbDamageCall(key: key, index: index, amount: amount))
    }

    func throwSpawned(_: ReferenceKey, velocity _: SIMD3<Float>) -> ThrownArrowState {
        .thrown
    }

    func spawn(
        _ reference: ReferenceSpawnState, in _: CellSceneLocation, isLoose _: Bool
    ) -> ReferenceKey? {
        spawned.append(reference)
        nextKey += 1
        return .generated(nextKey)
    }

    func trimBodyTransients(to _: CombatTransientLimits) -> CombatTransientCounts {
        trimmedBodies
    }

    func applySpellHit(_ hit: SpellHit) -> SpellHitReport {
        spellHits.append(hit)
        return .none
    }

    func applyWeaponEnchantment(_: WeaponEnchantmentHit) -> WeaponEnchantmentReport? {
        nil
    }

    private(set) var skillUses: [SkillUseEvent] = []

    func reportSkillUse(_ use: SkillUseEvent) -> Float {
        skillUses.append(use)
        return use.amount
    }
}

extension FakeCoordinatorWorld {
    func carriedItems(of key: ReferenceKey) -> [FormID] {
        carried[key] ?? []
    }

    func equippedItems(of key: ReferenceKey) -> [(item: FormID, temperLevel: Int32)] {
        equipped[key] ?? []
    }
}

struct PaceCall {
    let key: ReferenceKey
    let point: SIMD3<Float>
    let pace: CombatPace
}

/// The pace and charge calls, and the speeds the mover answers.
struct CoordinatorCallLog {
    var bodyLines: [RaySegment] = []
    var bodyStrike: ActorBodyStrike?
    var repaced: [PaceCall] = []
    var walkRunSpeeds: [ReferenceKey: CombatWalkRunSpeeds] = [:]
    var presentSpeeds: [ReferenceKey: Float] = [:]
    var enchantmentPayers: [ReferenceKey] = []
    /// What a swing at a surface meets, the placed objects by record, and what it asked for.
    var surfaceHit: ShapeSweepHit?
    var objectKeys: [FormID: ReferenceKey] = [:]
    var ghosts: Set<ReferenceKey> = []
    var spellLaunches: [ReferenceKey: SpellLaunch] = [:]
    var surfaceQueries: [ShapeSweepQuery] = []
    var objectHits: [ScriptHitEvent] = []
    var motions: [ReferenceKey: TargetMotion] = [:]
    var turnSpeed: Float = 0
    /// Where a straight walk over the navmesh ends; nil has no navmesh.
    var straightPlace: SIMD3<Float>?
    /// The time from an event to a mark of its clip, by the mark.
    var graphSeconds: [String: Float] = [:]
}

extension FakeCoordinatorWorld {
    func targetMotion(of key: ReferenceKey) -> TargetMotion {
        calls.motions[key] ?? TargetMotion()
    }

    func turnSpeed(of _: ReferenceKey) -> Float {
        calls.turnSpeed
    }

    func straightPlace(
        from _: SIMD3<Float>, to _: SIMD3<Float>, radius _: Float
    ) -> SIMD3<Float>? {
        calls.straightPlace
    }

    func graphSeconds(until mark: String, after _: String, on _: ReferenceKey) -> Float? {
        calls.graphSeconds[mark]
    }
}

extension FakeCoordinatorWorld {
    func strikeSurface(_ query: ShapeSweepQuery) -> ShapeSweepHit? {
        calls.surfaceQueries.append(query)
        return calls.surfaceHit
    }

    func objectWasHit(_ hit: ScriptHitEvent) {
        calls.objectHits.append(hit)
    }

    func isGhost(_ key: ReferenceKey) -> Bool {
        calls.ghosts.contains(key)
    }

    func destructibleKey(reference: FormID) -> ReferenceKey? {
        calls.objectKeys[reference]
    }
}

extension FakeCoordinatorWorld {
    func struckBodyPart(
        of target: ReferenceKey, closestTo point: SIMD3<Float>
    ) -> StruckBodyPart? {
        struckAims.append(point)
        return struckParts[target]
    }

    func bodyStrike(on _: ReferenceKey, along line: RaySegment) -> ActorBodyStrike? {
        calls.bodyLines.append(line)
        return calls.bodyStrike
    }

    func combatAimPoint(
        at target: ReferenceKey, by _: ReferenceKey, aimsLow: Bool
    ) -> SIMD3<Float>? {
        aimPoints[target].map { aimsLow ? SIMD3($0.x, $0.y, 0) : $0 }
    }

    func combatAimDrifts(at target: ReferenceKey, by _: ReferenceKey) -> [SIMD3<Float>] {
        aimDrifts[target] ?? []
    }

    func spellLaunch(of spell: ReferenceKey, by _: ReferenceKey) -> SpellLaunch? {
        calls.spellLaunches[spell]
    }

    func launchNodePoint(of _: ReferenceKey, named name: String) -> SIMD3<Float>? {
        nodePoints[name]
    }

    func feelsNoPain(_ key: ReferenceKey) -> Bool {
        painless.contains(key)
    }

    func enchantmentProfile(of _: FormID) -> ItemEnchantmentProfile? {
        nil
    }

    func takesDamage(_ key: ReferenceKey) -> Bool {
        !unhurt.contains(key)
    }

    func attackData(of key: ReferenceKey, event: String) -> RaceAttack.Properties? {
        attackDatas[key]?[event]
    }

    func referenceScale(of key: ReferenceKey) -> Float {
        referenceScales[key] ?? 1
    }

    func isKnockedDown(_ key: ReferenceKey) -> Bool {
        knockedDown.contains(key)
    }
}

struct LimbDamageCall {
    let key: ReferenceKey
    let index: Int32
    let amount: Float
}

extension FakeCoordinatorWorld {
    func perkMultiplier(at _: PerkEntryPoint, on key: ReferenceKey) -> Float {
        perkMultipliers[key] ?? 1
    }

    func isMember(_ key: ReferenceKey, of faction: ReferenceKey) -> Bool {
        factionMembers[faction]?.contains(key) ?? false
    }
}

extension FakeCoordinatorWorld {
    func repaceActor(_ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace) -> Bool {
        calls.repaced.append(PaceCall(key: key, point: point, pace: pace))
        return true
    }

    func walkRunSpeeds(of key: ReferenceKey) -> CombatWalkRunSpeeds? {
        calls.walkRunSpeeds[key]
    }

    func presentSpeed(of key: ReferenceKey) -> Float {
        calls.presentSpeeds[key] ?? 0
    }

    /// This world's weapons never hold enough charge.
    func payWeaponEnchantment(_: ItemEnchantmentProfile, by attacker: ReferenceKey) -> Bool {
        calls.enchantmentPayers.append(attacker)
        return false
    }
}

extension FakeCoordinatorWorld {
    func impactMaterial(of _: ReferenceKey) -> FormID? {
        nil
    }

    func unarmedImpactDataSet(of _: ReferenceKey) -> FormID? {
        unarmedSet
    }

    func bleeds(
        _ actor: ReferenceKey, struckBy _: ReferenceKey?, at _: SIMD3<Float>?
    ) -> Bool {
        !bloodless.contains(actor)
    }
}

extension FakeCoordinatorWorld {
    func actorGraphHandled(_: String, on _: ReferenceKey) -> Bool? {
        graphHandled
    }
}

extension FakeCoordinatorWorld {
    func actorFlies(_ key: ReferenceKey) -> Bool {
        flyers.contains(key)
    }
}

extension FakeCoordinatorWorld {
    func packageIgnoresCombat(_ key: ReferenceKey) -> Bool {
        combatIgnorers.contains(key)
    }
}

extension FakeCoordinatorWorld {
    func payAttackStamina(_ cost: Float, of key: ReferenceKey) {
        attackStamina.append((key, cost))
    }
}

extension FakeCoordinatorWorld {
    func residentCells() -> Set<CellSceneLocation> {
        []
    }
}
