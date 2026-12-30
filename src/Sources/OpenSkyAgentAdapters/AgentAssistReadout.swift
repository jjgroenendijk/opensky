// `state assist`: what the combat and AI helper rules do now.
// docs/skyrim/combat/assist.md, danger-avoidance.md, ai-process-levels.md, hit-reactions.md.

import OpenSkyAgentControl
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkySessionInterface
import OpenSkyWorldInterface

struct AgentAssistReadout {
    let hub: AgentHub

    func assistState() -> AgentJSON {
        let readout = hub.hosts.combat.assistReadout
        func key(_ key: ReferenceKey) -> AgentJSON {
            .string(key.description)
        }
        let tracks = readout.tracks.map { track -> AgentJSON in
            [
                "attacker": key(track.attacker), "target": key(track.target),
                "aim": .init(track.aim), "refreshes": .init(track.refreshes)
            ]
        }
        let picks = readout.attackPicks.map { pick -> AgentJSON in
            [
                "attacker": key(pick.attacker), "event": .string(pick.event),
                "power": .bool(pick.isPowerAttack), "knockdown": .init(pick.knockdown)
            ]
        }
        let guards = readout.guards.map { guards -> AgentJSON in
            [
                "actor": key(guards.actor),
                "current": guards.current.map(AgentJSON.string) ?? .null,
                "raised": .init(guards.raised), "bashes": .init(guards.bashes)
            ]
        }
        func id(_ id: DangerThreat.ThreatID) -> AgentJSON {
            switch id {
            case let .shot(number): .init(number)
            case let .flame(shooter): key(shooter)
            case let .object(object): key(object)
            }
        }
        let threats = readout.threats.map { threat -> AgentJSON in
            [
                "id": id(threat.id), "source": threat.source.map(key) ?? .null,
                "position": .init(threat.position), "velocity": .init(threat.velocity),
                "damage": .init(threat.damage), "radius": .init(threat.radius)
            ]
        }
        let watches = readout.watches.keys.sorted().map { actor -> AgentJSON in
            Self.watchJSON(readout.watches[actor] ?? CombatDangerWatch(), of: actor)
        }
        return [
            "attackTracks": .array(tracks),
            "attackPicks": .array(picks),
            "closeMoves": .array(readout.closeMoves.map(Self.closeMovesJSON)),
            "guards": .array(guards),
            "magic": .array(readout.magic.map(Self.magicJSON)),
            "autoAim": readout.autoAim.map {
                ["target": key($0.key)]
            } ?? .null,
            "magnetism": magnetismJSON(),
            "danger": ["threats": .array(threats), "watches": .array(watches)],
            "hitReactions": .array(readout.reactions.map(Self.reactionJSON)),
            "processLevels": .object(
                hub.hosts.packages.processReadout.mapValues { AgentJSON.number($0) }
            )
        ]
    }

    private static func watchJSON(_ watch: CombatDangerWatch, of actor: ReferenceKey) -> AgentJSON {
        [
            "actor": .string(actor.description), "score": .init(watch.score),
            "dodgeSeconds": .init(max(0, watch.dodgeSeconds)),
            "dodges": .init(watch.dodgeCount), "stands": .init(watch.standCount),
            "dodgePoint": watch.dodge.map { .init($0.point) } ?? .null
        ]
    }

    private static func closeMovesJSON(_ moves: CombatAssistReadout.CloseMoves) -> AgentJSON {
        [
            "actor": .string(moves.actor.description),
            "current": moves.current.map(AgentJSON.string) ?? .null,
            "started": .init(moves.started),
            "place": moves.placeDegrees.map { AgentJSON($0) } ?? .null,
            "branch": moves.branch.map(AgentJSON.string) ?? .null
        ]
    }

    private static func magicJSON(_ magic: CombatAssistReadout.Magic) -> AgentJSON {
        [
            "actor": .string(magic.actor.description),
            "place": .string(magic.place),
            "spell": .string(magic.spell.description),
            "use": .string(magic.use),
            "casting": .bool(magic.isCasting)
        ]
    }

    /// The melee magnetism switch, and the target and turn of the last frame that turned.
    private func magnetismJSON() -> AgentJSON {
        guard let tracker = hub.hosts.gameSession?.motion.magnetism else { return .null }
        return [
            "enabled": .bool(tracker.isEnabled),
            "turning": .bool(tracker.isTurning),
            "target": tracker.lastTarget.map { .string($0.actor?.description ?? "object") }
                ?? .null,
            "heading": .init(tracker.lastChange.heading),
            "pitch": .init(tracker.lastChange.pitch)
        ]
    }

    private static func reactionJSON(_ report: HitReactionReport) -> AgentJSON {
        let facts = report.hit.facts
        return [
            "attacker": .string(report.attacker.description),
            "target": .string(report.target.description),
            "bash": .bool(report.hit.isBash),
            "weaponStagger": .init(facts.weaponStagger),
            "attackStagger": .init(facts.attackStagger),
            "attackerBlock": .init(facts.attackerBlock),
            "targetMass": .init(facts.targetMass),
            "targetRuns": .bool(facts.targetRuns),
            "targetRecoils": .bool(facts.targetRecoils),
            "targetAttacks": .bool(facts.targetAttacks),
            "targetBlocks": .bool(facts.targetBlocks),
            "weaponFactor": .init(HitReactionRule.weaponFactor(report.hit)),
            "staggerMagnitude": report.reaction.staggerMagnitude.map { .init($0) } ?? .null,
            "staggerDirection": .init(facts.direction),
            "largeRecoil": .bool(report.reaction.largeRecoil),
            "blockHit": .bool(report.reaction.blockHit),
            "attackerRecoils": .bool(report.reaction.attackerRecoils)
        ]
    }
}

extension AgentAssistReadout {
    /// `state projectiles`: docs/skyrim/combat/projectiles.md.
    func projectilesState() -> AgentJSON {
        let readout = hub.hosts.combat.projectileReadout
        return [
            "inFlight": .init(readout.inFlight),
            "stuck": .array(readout.stuck.map { .string($0.description) }),
            "bounced": .array(readout.bounced.map { .string($0.description) }),
            "hung": .array(readout.hung.map { arrow in
                [
                    "actor": .string(arrow.actor.description), "node": .string(arrow.node),
                    "age": .init(arrow.age)
                ]
            }),
            "placedRunes": .array(readout.placedRunes.map { rune in
                [
                    "ref": .string(rune.key.description), "position": .init(rune.position),
                    "burning": .bool(rune.burning)
                ]
            }),
            "lastKillCamCheck": readout.lastKillCamCheck.map(killCamCheckJSON) ?? .null,
            "landings": .array(readout.landings.map { landing in
                [
                    "outcome": .string(landing.outcome), "position": .init(landing.position),
                    "target": landing.target.map { .string($0.description) } ?? .null,
                    "material": landing.material.map { .string($0.description) } ?? .null,
                    "stuck": .bool(landing.stuck), "bounced": .bool(landing.bounced),
                    "damage": .init(landing.damage),
                    "spellTargets": landing.spellTargets.map { .init($0) } ?? .null,
                    "spellEntries": landing.spellEntries.map { .init($0) } ?? .null,
                    "spellRefusals": landing.spellRefusals.map { .init($0) } ?? .null,
                    "spellMagnitudes": .array(landing.spellMagnitudes.map { .init($0) }),
                    "spellLanded": landing.spellLanded.map { .init($0) } ?? .null,
                    "spellSkipped": landing.spellSkipped.map { .init($0) } ?? .null,
                    "spellHealthTaken": landing.spellHealthTaken.map { .init($0) } ?? .null,
                    "spellOutcomes": .array(landing.spellOutcomes.map { .string($0) })
                ]
            })
        ]
    }

    private func killCamCheckJSON(_ check: ProjectileReadout.KillCamCheck) -> AgentJSON {
        [
            "target": .string(check.target.description),
            "enemiesInCombat": .init(check.enemiesInCombat),
            "targetAlive": .bool(check.targetAlive), "hitKills": .bool(check.hitKills),
            "damage": .init(check.damage), "clearLine": .bool(check.clearLine),
            "distance": .init(check.distance),
            "chance": check.chance.map { .init($0) } ?? .null,
            "roll": .init(check.roll), "plays": .bool(check.plays)
        ]
    }
}
