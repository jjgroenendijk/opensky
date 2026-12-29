// Battle music by the threat of the fight: each fighter's cached strength, the groups,
// the fair-fight verdicts, and the switch (docs/skyrim/combat/strength.md).

import OpenSkyActorsInterface
public import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import simd

/// The music decision's state between steps.
struct CombatMusicState {
    /// What the rule keeps of one fighter.
    struct Fighter {
        /// The cached strength and its age in seconds.
        var strength: Float
        var age: Float
        /// Its `Health` at the last step, and the seconds since its last combat event.
        var health: Float
        var sinceCombatEvent: Float
    }

    var fighters: [ReferenceKey: Fighter] = [:]
    /// Fighters that another actor struck since the last step.
    var struck: Set<ReferenceKey> = []
    var music = CombatMusicSwitch()
    /// Seconds until the next decision; the first comes at the first step.
    var untilDecision: Float = 0
    var threat = CombatMusicThreat()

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
            refreshFighters(world: world, seconds: step)
            for group in owner.groups.ordered {
                owner.groups[group.id]?.fairFight = group.fairFight.advanced(
                    seconds: step, searching: group.isSearching
                ) { strengths(of: group, world: world) }
            }
            owner.musicState.untilDecision -= step
            guard owner.musicState.untilDecision <= 0 else { return }
            let settings = owner.combatAI.music
            owner.musicState.untilDecision = max(settings.decisionSeconds, step)
            let playerStrength = strength(of: world.combatPlayer.key, world: world)
            let groups = owner.groups.ordered.map { musicGroup($0, world: world) }
            let hunters = groups.filter(\.targetsPlayer)
            let wanted = CombatMusicRule.wanted(
                playerStrength: playerStrength, groups: groups,
                musicOn: owner.musicState.music.isOn,
                settings: settings
            )
            owner.musicState.threat.playerStrength = playerStrength
            owner.musicState.threat.enemyStrength = hunters.flatMap(\.detectedStrengths)
                .reduce(0, +)
            owner.musicState.threat.fairFights = groups
                .count { !$0.targetsPlayer && $0.fairFight == .yes }
            owner.musicState.threat.threatRatio = owner.groups.groups(listing: .player)
                .flatMap(\.fighters).compactMap { owner.nerves[$0]?.ratio }.first
                ?? CombatNerve.untouchedRatio
            owner.musicState.threat.wanted = wanted
            if owner.musicState.music.decide(
                wanted: wanted, seconds: settings.decisionSeconds, settings: settings
            ) {
                world.setCombatMusicActive(owner.musicState.music.isOn)
            }
            owner.musicState.threat.musicOn = owner.musicState.music.isOn
        }

        /// Ages each fighter's cached strength, which is read again once a second. A fighter
        /// that was struck or lost `Health` had a combat event.
        func refreshFighters(world: any CombatLoopWorld, seconds: Float) {
            let members = owner.groups.ordered.flatMap(\.fighters)
            var kept = [ReferenceKey: CombatMusicState.Fighter](minimumCapacity: members.count)
            for key in members {
                let known = owner.musicState.fighters[key]
                var fighter = CombatMusicState.Fighter(
                    strength: 0, age: 0, health: world.combatHealth(of: key),
                    sinceCombatEvent: .infinity
                )
                if let known, known.age + seconds < CombatMusicState.strengthSeconds {
                    fighter.strength = known.strength
                    fighter.age = known.age + seconds
                } else {
                    fighter.strength = measuredStrength(of: key, world: world)
                }
                if let known {
                    let isHurt = fighter.health < known.health
                    fighter.sinceCombatEvent = isHurt ? 0 : known.sinceCombatEvent + seconds
                }
                if owner.musicState.struck.contains(key) {
                    fighter.sinceCombatEvent = 0
                }
                kept[key] = fighter
            }
            owner.musicState.fighters = kept
            owner.musicState.struck = []
        }

        func strength(of key: ReferenceKey) -> Float {
            owner.musicState.fighters[key]?.strength ?? 0
        }

        /// A live strength: the player's, or an actor's that has no cached value.
        func strength(of key: ReferenceKey, world: any CombatLoopWorld) -> Float {
            if key != .player, let cached = owner.musicState.fighters[key] {
                return cached.strength
            }
            return measuredStrength(of: key, world: world)
        }

        private func measuredStrength(
            of key: ReferenceKey, world: any CombatLoopWorld
        ) -> Float {
            guard let facts = world.combatStrengthFacts(
                of: key, best: owner.weaponChoices[key]?.bestAttack?.item
            ) else { return 0 }
            let factors = world.combatArmourFactors
            let value = CombatStrength.strength(
                facts, armourScaling: factors.scaling, armourBase: factors.base
            )
            return value.isFinite ? max(value, 0) : 0
        }

        /// One combat group as the music rule sees it.
        func musicGroup(_ group: CombatGroup, world: any CombatLoopWorld) -> CombatMusicGroup {
            let fighters = group.fighters
            var music = CombatMusicGroup(targetsPlayer: group.targets.contains(.player))
            music.hasTargets = !group.targets.isEmpty
            music.searching = group.isSearching
            music.flees = !fighters.isEmpty && fighters
                .allSatisfy { owner.machines[$0]?.phase == .fleeing }
            music.fairFight = group.fairFight
            if music.targetsPlayer {
                music.lostPlayer = world.combatGroups.record(of: .player, group: group.id)
                    .phase != .noticed
            }
            let detected = fighters.filter { world.combatGroups.playerDetects($0) }
            music.playerDetectsMember = !detected.isEmpty
            music.detectedStrengths = detected.map { strength(of: $0) }
            music.memberDistances = fighters.filter { !owner.bystanders.contains($0) }.compactMap {
                guard let actor = world.combatActor(key: $0), !actor.isDead else { return nil }
                return simd_distance(actor.feet, world.combatPlayer.feet)
            }
            music.memberStrength = strengths(of: group, world: world).members
            return music
        }

        /// The summed strengths of the members and of the targets, without those that flee.
        func strengths(
            of group: CombatGroup, world: any CombatLoopWorld
        ) -> (members: Float, targets: Float) {
            let sum = { (keys: [ReferenceKey]) in
                keys.filter { owner.machines[$0]?.phase != .fleeing }
                    .reduce(Float(0)) { $0 + strength(of: $1, world: world) }
            }
            return (sum(group.members), sum(group.targets))
        }
    }
}
