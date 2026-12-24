// Battle music by the threat of the fight: each fighter's cached strength, the groups,
// the fair-fight verdicts, and the switch (docs/skyrim/combat/strength.md). OpenSky has
// no combat group object, so the actors that fight the player form one group, and each
// NPC that fights another NPC forms a group of its own.

import OpenSkyActorsInterface
public import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd

/// The music decision's state between steps.
struct CombatMusicState {
    /// Each fighter's cached strength and its age in seconds.
    var strengths: [ReferenceKey: (strength: Float, age: Float)] = [:]
    /// The fair-fight verdict of each NPC that fights another NPC.
    var fairFights: [ReferenceKey: CombatFairFight] = [:]
    var music = CombatMusicSwitch()
    /// Seconds until the next decision; the first comes at the first step.
    var untilDecision: Float = 0
    /// Seconds until the player group's threat ratio is measured again.
    var untilThreatRatio: Float = 0
    var threat = CombatMusicThreat()
    /// Each fighter's `Health` at the last step, and the seconds since it last fell.
    var lastHealth: [ReferenceKey: Float] = [:]
    var sinceCombatEvent: [ReferenceKey: Float] = [:]

    /// The cached strength is measured again after this many seconds.
    static let strengthSeconds: Float = 1
    /// The threat ratio is measured only after a combat event this recent.
    static let combatEventSeconds: Float = 120
}

extension CombatLoopRuntime {
    /// What the last music decision saw, for `state music`.
    public var musicThreat: CombatMusicThreat {
        musicState.threat
    }

    /// One fixed step of the music rule. Decides once a second, and tells the world only
    /// when the music starts or stops.
    func stepCombatMusic(world: any CombatLoopWorld) {
        BattleMusic(owner: self).step(world: world)
    }

    /// The battle music rule over the fighters' strengths and groups.
    struct BattleMusic {
        unowned let owner: CombatLoopRuntime

        func step(world: any CombatLoopWorld) {
            let step = CombatLoopRuntime.fixedStepSeconds
            refreshStrengths(world: world, seconds: step)
            noteCombatEvents(world: world, seconds: step)
            let npcFighters = owner.behaviors.keys.filter { key in
                guard
                    let target = owner.targets[key], target != .player,
                    owner.commanders[key] != .player,
                    owner.behaviors[key]?.phase.isEngaged == true else { return false }
                return true
            }
            for key in npcFighters {
                let current = owner.musicState.fairFights[key] ?? .undecided
                owner.musicState.fairFights[key] = current.advanced(
                    seconds: step, searching: owner.behaviors[key]?.phase == .searching
                ) { [self] in
                    (
                        strength(of: key),
                        owner.targets[key].map { strength(of: $0, world: world) } ?? 0
                    )
                }
            }
            owner.musicState.fairFights = owner.musicState.fairFights
                .filter { owner.behaviors[$0.key] != nil }
            owner.musicState.untilThreatRatio -= step
            if owner.musicState.untilThreatRatio <= 0 {
                owner.musicState.untilThreatRatio = max(
                    owner.combatAI.threatRatioUpdateSeconds,
                    step
                )
                owner.musicState.threat.threatRatio = playerGroupThreatRatio(world: world)
            }
            owner.musicState.untilDecision -= step
            guard owner.musicState.untilDecision <= 0 else { return }
            let settings = owner.combatAI.music
            owner.musicState.untilDecision = max(settings.decisionSeconds, step)
            let playerStrength = strength(of: world.combatPlayer.key, world: world)
            let groups = [playerGroup(world: world)] + npcFighters.sorted().map {
                npcGroup(of: $0, world: world)
            }
            let wanted = CombatMusicRule.wanted(
                playerStrength: playerStrength, groups: groups,
                musicOn: owner.musicState.music.isOn,
                settings: settings
            )
            owner.musicState.threat.playerStrength = playerStrength
            owner.musicState.threat.enemyStrength = groups[0].detectedStrengths.reduce(0, +)
            owner.musicState.threat.fairFights = groups.dropFirst().count { $0.fairFight == .yes }
            owner.musicState.threat.wanted = wanted
            if owner.musicState.music.decide(
                wanted: wanted, seconds: settings.decisionSeconds, settings: settings
            ) {
                world.setCombatMusicActive(owner.musicState.music.isOn)
            }
            owner.musicState.threat.musicOn = owner.musicState.music.isOn
        }

        /// A fighter that lost `Health` had a combat event.
        func noteCombatEvents(world: any CombatLoopWorld, seconds: Float) {
            let count = owner.behaviors.count
            var health = [ReferenceKey: Float](minimumCapacity: count)
            var since = [ReferenceKey: Float](minimumCapacity: count)
            for (key, machine) in owner.behaviors where machine.phase.isEngaged {
                let now = world.combatHealth(of: key)
                health[key] = now
                let lost = owner.musicState.lastHealth[key].map { now < $0 } ?? false
                since[key] = lost ? 0 : (owner.musicState.sinceCombatEvent[key] ?? .infinity) +
                    seconds
            }
            owner.musicState.lastHealth = health
            owner.musicState.sinceCombatEvent = since
        }

        /// The cached strength of every fighter, measured again once a second.
        func refreshStrengths(world: any CombatLoopWorld, seconds: Float) {
            var kept = [ReferenceKey: (strength: Float, age: Float)](
                minimumCapacity: owner.behaviors.count
            )
            for (key, machine) in owner.behaviors where machine.phase.isEngaged {
                if
                    let cached = owner.musicState.strengths[key],
                    cached.age + seconds < CombatMusicState.strengthSeconds
                {
                    kept[key] = (cached.strength, cached.age + seconds)
                } else {
                    kept[key] = (strength(of: key, world: world), 0)
                }
            }
            owner.musicState.strengths = kept
        }

        func strength(of key: ReferenceKey) -> Float {
            owner.musicState.strengths[key]?.strength ?? 0
        }

        /// A live strength: the player's, or an actor's that has no cached value.
        func strength(of key: ReferenceKey, world: any CombatLoopWorld) -> Float {
            if key != .player, let cached = owner.musicState.strengths[key] {
                return cached.strength
            }
            guard let facts = world.combatStrengthFacts(of: key) else { return 0 }
            let factors = world.combatArmourFactors
            let value = CombatStrength.strength(
                facts, armourScaling: factors.scaling, armourBase: factors.base
            )
            return value.isFinite ? max(value, 0) : 0
        }

        /// The actors that fight the player, as one group.
        func playerGroup(world: any CombatLoopWorld) -> CombatMusicGroup {
            let player = world.combatPlayer.key
            let members = owner.behaviors.keys.filter { key in
                owner.behaviors[key]?.phase.isEngaged == true && owner.commanders[key] != player
                    && (owner.targets[key] ?? player) == player
            }.sorted()
            var group = CombatMusicGroup(targetsPlayer: true)
            group.hasTargets = !members.isEmpty
            group.searching = !members.isEmpty && members
                .allSatisfy { owner.behaviors[$0]?.phase == .searching }
            group.flees = !members.isEmpty && members
                .allSatisfy { owner.behaviors[$0]?.phase == .fleeing }
            group.lostPlayer = !members.isEmpty && members.allSatisfy {
                !world.combatAwareness(of: $0, toward: player).isDetected
            }
            group.detectedStrengths = members.filter { world.combatPlayerDetects($0) }
                .map { strength(of: $0) }
            return group
        }

        /// An NPC that fights another NPC, as a group of its own.
        func npcGroup(of key: ReferenceKey, world: any CombatLoopWorld) -> CombatMusicGroup {
            var group = CombatMusicGroup(targetsPlayer: false)
            group.searching = owner.behaviors[key]?.phase == .searching
            group.flees = owner.behaviors[key]?.phase == .fleeing
            group.fairFight = owner.musicState.fairFights[key] ?? .undecided
            if let actor = world.combatActor(key: key), !actor.isDead {
                group.memberDistances = [simd_distance(actor.feet, world.combatPlayer.feet)]
            }
            group.playerDetectsMember = world.combatPlayerDetects(key)
            group.memberStrength = strength(of: key)
            return group
        }

        /// The player group's member strength over the player's. It stays 100 until both are
        /// valid and a member had a combat event in the last 120 seconds.
        func playerGroupThreatRatio(world: any CombatLoopWorld) -> Float {
            let members = owner.behaviors.keys.filter {
                owner.behaviors[$0]?.phase
                    .isEngaged == true && (owner.targets[$0] ?? .player) == .player
                    && owner.commanders[$0] != .player
            }
            let recent = members.contains {
                (owner.musicState.sinceCombatEvent[$0] ?? .infinity) <= CombatMusicState
                    .combatEventSeconds
            }
            let total = members.reduce(Float(0)) { $0 + strength(of: $1) }
            let player = strength(of: world.combatPlayer.key, world: world)
            guard recent, total > 0, player > 0 else { return 100 }
            return total / player
        }
    }
}
