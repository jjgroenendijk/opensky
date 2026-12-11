// Battle music by the threat of the fight: each fighter's cached strength, the groups,
// the fair-fight verdicts, and the switch (docs/engine/combat-strength.md). OpenSky has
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
        let step = Self.fixedStepSeconds
        refreshStrengths(world: world, seconds: step)
        noteCombatEvents(world: world, seconds: step)
        let npcFighters = behaviors.keys.filter { key in
            guard
                let target = targets[key], target != .player, commanders[key] != .player,
                behaviors[key]?.phase.isEngaged == true else { return false }
            return true
        }
        for key in npcFighters {
            let current = musicState.fairFights[key] ?? .undecided
            musicState.fairFights[key] = current.advanced(
                seconds: step, searching: behaviors[key]?.phase == .searching
            ) { [self] in
                (strength(of: key), targets[key].map { strength(of: $0, world: world) } ?? 0)
            }
        }
        musicState.fairFights = musicState.fairFights.filter { behaviors[$0.key] != nil }
        musicState.untilThreatRatio -= step
        if musicState.untilThreatRatio <= 0 {
            musicState.untilThreatRatio = max(combatAI.threatRatioUpdateSeconds, step)
            musicState.threat.threatRatio = playerGroupThreatRatio(world: world)
        }
        musicState.untilDecision -= step
        guard musicState.untilDecision <= 0 else { return }
        let settings = combatAI.music
        musicState.untilDecision = max(settings.decisionSeconds, step)
        let playerStrength = strength(of: world.combatPlayer.key, world: world)
        let groups = [playerGroup(world: world)] + npcFighters.sorted().map {
            npcGroup(of: $0, world: world)
        }
        let wanted = CombatMusicRule.wanted(
            playerStrength: playerStrength, groups: groups, musicOn: musicState.music.isOn,
            settings: settings
        )
        musicState.threat.playerStrength = playerStrength
        musicState.threat.enemyStrength = groups[0].detectedStrengths.reduce(0, +)
        musicState.threat.fairFights = groups.dropFirst().count { $0.fairFight == .yes }
        musicState.threat.wanted = wanted
        if musicState.music.decide(
            wanted: wanted, seconds: settings.decisionSeconds, settings: settings
        ) {
            world.setCombatMusicActive(musicState.music.isOn)
        }
        musicState.threat.musicOn = musicState.music.isOn
    }

    /// Ends the battle music at once, as a full combat reset does.
    func resetCombatMusic(world: any CombatLoopWorld) {
        guard musicState.music.isOn else { return }
        musicState.music.reset()
        world.setCombatMusicActive(false)
    }

    /// A fighter that lost `Health` had a combat event.
    private func noteCombatEvents(world: any CombatLoopWorld, seconds: Float) {
        var health: [ReferenceKey: Float] = [:]
        var since: [ReferenceKey: Float] = [:]
        for key in behaviors.keys where behaviors[key]?.phase.isEngaged == true {
            let now = world.combatHealth(of: key)
            health[key] = now
            let lost = musicState.lastHealth[key].map { now < $0 } ?? false
            since[key] = lost ? 0 : (musicState.sinceCombatEvent[key] ?? .infinity) + seconds
        }
        musicState.lastHealth = health
        musicState.sinceCombatEvent = since
    }

    /// The cached strength of every fighter, measured again once a second.
    private func refreshStrengths(world: any CombatLoopWorld, seconds: Float) {
        var kept: [ReferenceKey: (strength: Float, age: Float)] = [:]
        for key in behaviors.keys where behaviors[key]?.phase.isEngaged == true {
            if
                let cached = musicState.strengths[key],
                cached.age + seconds < CombatMusicState.strengthSeconds
            {
                kept[key] = (cached.strength, cached.age + seconds)
            } else {
                kept[key] = (strength(of: key, world: world), 0)
            }
        }
        musicState.strengths = kept
    }

    private func strength(of key: ReferenceKey) -> Float {
        musicState.strengths[key]?.strength ?? 0
    }

    /// A live strength: the player's, or an actor's that has no cached value.
    private func strength(of key: ReferenceKey, world: any CombatLoopWorld) -> Float {
        if key != .player, let cached = musicState.strengths[key] {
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
    private func playerGroup(world: any CombatLoopWorld) -> CombatMusicGroup {
        let player = world.combatPlayer.key
        let members = behaviors.keys.filter { key in
            behaviors[key]?.phase.isEngaged == true && commanders[key] != player
                && (targets[key] ?? player) == player
        }.sorted()
        var group = CombatMusicGroup(targetsPlayer: true)
        group.hasTargets = !members.isEmpty
        group.searching = !members.isEmpty && members
            .allSatisfy { behaviors[$0]?.phase == .searching }
        group.flees = !members.isEmpty && members.allSatisfy { behaviors[$0]?.phase == .fleeing }
        group.lostPlayer = !members.isEmpty && members.allSatisfy {
            !world.combatAwareness(of: $0, toward: player).isDetected
        }
        group.detectedStrengths = members.filter { world.combatPlayerDetects($0) }
            .map { strength(of: $0) }
        return group
    }

    /// An NPC that fights another NPC, as a group of its own.
    private func npcGroup(of key: ReferenceKey, world: any CombatLoopWorld) -> CombatMusicGroup {
        var group = CombatMusicGroup(targetsPlayer: false)
        group.searching = behaviors[key]?.phase == .searching
        group.flees = behaviors[key]?.phase == .fleeing
        group.fairFight = musicState.fairFights[key] ?? .undecided
        if let actor = world.combatActor(key: key), !actor.isDead {
            group.memberDistances = [simd_distance(actor.feet, world.combatPlayer.feet)]
        }
        group.playerDetectsMember = world.combatPlayerDetects(key)
        group.memberStrength = strength(of: key)
        return group
    }

    /// The player group's member strength over the player's. It stays 100 until both are
    /// valid and a member had a combat event in the last 120 seconds.
    private func playerGroupThreatRatio(world: any CombatLoopWorld) -> Float {
        let members = behaviors.keys.filter {
            behaviors[$0]?.phase.isEngaged == true && (targets[$0] ?? .player) == .player
                && commanders[$0] != .player
        }
        let recent = members.contains {
            (musicState.sinceCombatEvent[$0] ?? .infinity) <= CombatMusicState.combatEventSeconds
        }
        let total = members.reduce(Float(0)) { $0 + strength(of: $1) }
        let player = strength(of: world.combatPlayer.key, world: world)
        guard recent, total > 0, player > 0 else { return 100 }
        return total / player
    }
}
