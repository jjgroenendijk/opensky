// Each NPC's weapon draw state: drawing when its fight starts or its package holds the
// weapon drawn, sheathing when that ends. See
// docs/skyrim/scripting/condition-functions-world.md#combat-actions and
// docs/skyrim/formats/packages.md#flags.

public import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
public import OpenSkyFormatsESM

extension CombatLoopRuntime.WeaponReadiness {
    /// Keeps each resident NPC's `iRightHandType` and `iLeftHandType` equal to what its hands
    /// hold, sheathed or drawn: a new graph, a loaded 3D, and an equipment change all show as
    /// a difference from the graph's own value
    /// (docs/skyrim/animation/actor-state-graph.md#drawn-hands).
    func stepHandTypes(of actors: [CombatActorObservation], world: any CombatLoopWorld) {
        var replaced = [ReferenceKey: ReplacedHandTypes](minimumCapacity: actors.count)
        defer { owner.replacedHands = replaced }
        for actor in actors where actor.key != .player && !actor.isDead {
            let key = actor.key
            guard
                let right = world.combatActorVariable(
                    named: CombatGraphNames.rightHandType,
                    on: key
                ),
                let left = world.combatActorVariable(named: CombatGraphNames.leftHandType, on: key)
            else { continue }
            let hands = WeaponDrawGraph().handTypes(of: key, world: world)
            var noted = owner.replacedHands[key] ?? ReplacedHandTypes()
            noted.note(
                left: hands.left ?? .handToHand, right: hands.right,
                isOut: owner.drawState(of: key)?.isWeaponInHand == true
            )
            replaced[key] = noted
            guard
                right.intValue != hands.right.rawValue
                || left.intValue != (hands.left?.rawValue ?? 0)
            else { continue }
            WeaponDrawGraph().writeHandTypes(of: key, world: world)
        }
    }

    /// One fixed step of every tracked draw. An actor with its weapon away, no fight, no
    /// package that holds it drawn, and no player to match is forgotten. The actor's graph
    /// hears each draw and sheathe, so it enters the weapon states a kill move starts from. A
    /// kill move keeps the weapon out to its end, because a sheathe would pull the graph out
    /// of the paired clip.
    func stepWeaponDraws(
        among actors: [ReferenceKey: CombatActorObservation], world: any CombatLoopWorld
    ) {
        let byPackage = world.combatPackageWeaponDrawnActors()
        let followers = followersMatchingPlayer(world: world)
        var others = Set(byPackage).union(followers).union(owner.scriptedAttacks.keys)
        for key in owner.weaponDraws.keys where owner.machines[key] == nil {
            others.insert(key)
        }
        let keys = Array(owner.machines.keys) + others.filter { owner.machines[$0] == nil }
        for key in owner.drawOrder.sorted(keys) where key != .player {
            // A dead actor's graph plays its death; a sheathe would pull it out.
            guard actors[key]?.isDead != true else {
                if owner.weaponDraws.removeValue(forKey: key) != nil {
                    WeaponDrawGraph().writeDrawnHands(of: key, drawn: false, world: world)
                }
                continue
            }
            let fighting = owner.actsInFight(key)
            // A package that uses a weapon chose it already.
            let isScripted = owner.scriptedAttacks[key] != nil
            // It draws again during the wait before the clip.
            let putsAway = owner.pickups[key]?.run?.stage == .putAway
            let wantsDrawn = world.combatIsInKillMove(key) || !putsAway
                && (isScripted || fighting || byPackage.contains(key) || followers.contains(key))
            var draw = owner.weaponDraws[key] ?? NPCWeaponDraw()
            let before = draw.state
            // In furniture the weapon stays as it is
            // (docs/skyrim/formats/packages.md#weapon-flags).
            guard
                !before.isSettled || !world.combatUsesFurniture(key),
                before != .sheathed || actors[key]?.refusesDraw != true
            else { continue }
            if wantsDrawn, !fighting, !isScripted, before == .sheathed {
                equipBestWeapon(of: key, world: world)
            }
            let clip = before == .drawing || before == .sheathing
                ? world.combatDrawClip(
                    of: key, isSheathing: before == .sheathing, after: draw.event
                ) : .playing
            let asksGraph = draw.advance(wantsDrawn: wantsDrawn, clip: clip)
            owner.weaponDraws[key] = draw.state == .sheathed && !wantsDrawn ? nil : draw
            if asksGraph {
                owner.replacedHands[key]?.equipChangeSent()
                let event = WeaponDrawGraph().ask(of: key, to: draw.state, world: world)
                owner.weaponDraws[key]?.event = event
            } else if draw.state != before {
                WeaponDrawGraph()
                    .writeDrawnHands(of: key, drawn: draw.state == .drawn, world: world)
            }
        }
    }
}

extension CombatLoopRuntime.WeaponReadiness {
    /// Tells an actor's graph to draw or sheathe its weapon, and which hands are out once
    /// the draw or the sheathe completes
    /// (docs/opensky/animation/actor-state-graph.md#inputs-the-engine-writes).
    struct WeaponDrawGraph {
        /// Sends the graph the draw or the sheathe that the idles of the action pick, and
        /// returns it.
        func ask(
            of key: ReferenceKey, to state: WeaponDrawState, world: any CombatLoopWorld
        ) -> String? {
            let draws = state == .drawing
            if draws {
                writeHandTypes(of: key, world: world)
            }
            let event = world.combatActionEvent(
                draws ? CombatGraphNames.drawAction : CombatGraphNames.sheatheAction, of: key
            )
            if let event {
                world.raiseCombatEvent(event, on: key)
            }
            return event
        }

        /// What each hand holds. A weapon that fills both hands reports its type on the
        /// left hand too, so a bow picks the bow's readied state.
        func handTypes(
            of key: ReferenceKey, world: any CombatLoopWorld
        ) -> (right: CombatHandType, left: CombatHandType?) {
            let right = world.combatWeapon(of: key).handType
            let left = right.occupiesBothHands ? right
                : world.combatLeftWeapon(of: key)?.handType
                ?? world.combatLeftHandItem(of: key)
            return (right, left)
        }

        func writeHandTypes(of key: ReferenceKey, world: any CombatLoopWorld) {
            let hands = handTypes(of: key, world: world)
            world.writeCombatActorVariable(
                hands.right.graphValue, named: CombatGraphNames.rightHandType, on: key
            )
            world.writeCombatActorVariable(
                hands.left?.graphValue ?? .int(0), named: CombatGraphNames.leftHandType, on: key
            )
        }

        /// The hands' types once a draw completes, and 0 once a sheathe completes.
        func writeDrawnHands(of key: ReferenceKey, drawn: Bool, world: any CombatLoopWorld) {
            let hands = handTypes(of: key, world: world)
            let magic = drawn && (
                world.combatWeapon(of: key).isReadyToCast
                    || world.combatLeftWeapon(of: key)?.isReadyToCast == true
                    || hands.left == .spell
            )
            let writes: [(BehaviorVariableValue, String)] = [
                (drawn ? hands.right.graphValue : .int(0), CombatGraphNames.rightHandEquipped),
                (
                    drawn ? hands.left?.graphValue ?? .int(0) : .int(0),
                    CombatGraphNames.leftHandEquipped
                ),
                (.int(magic ? 1 : 0), CombatGraphNames.magicEquipped)
            ]
            for (value, name) in writes {
                world.writeCombatActorVariable(value, named: name, on: key)
            }
        }
    }
}

extension CombatLoopRuntime {
    func hearWeaponDraw(_ event: String, from actor: ReferenceKey) {
        weaponDraws[actor]?.hear(event)
    }

    /// Where the weapon of the NPC `key` is. Nil for the player, whose melee state
    /// tracks its own draw.
    public func drawState(of key: ReferenceKey) -> WeaponDrawState? {
        key == .player ? nil : weaponDraws[key]?.state ?? .sheathed
    }
}
