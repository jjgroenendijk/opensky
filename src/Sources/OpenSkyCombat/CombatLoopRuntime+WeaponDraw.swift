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
    func stepHandTypes(world: any CombatLoopWorld) {
        for actor in world.combatActors() where actor.key != .player && !actor.isDead {
            let key = actor.key
            guard
                let right = world.combatActorVariable(
                    named: CombatGraphNames.rightHandType,
                    on: key
                ),
                let left = world.combatActorVariable(named: CombatGraphNames.leftHandType, on: key)
            else { continue }
            let hands = WeaponDrawGraph().handTypes(of: key, world: world)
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
    func stepWeaponDraws(world: any CombatLoopWorld) {
        let byPackage = world.combatPackageWeaponDrawnActors()
        let followers = followersMatchingPlayer(world: world)
        let keys = Set(owner.behaviors.keys).union(owner.weaponDraws.keys).union(byPackage)
            .union(followers).union(owner.scriptedAttacks.keys)
        for key in keys.sorted() where key != .player {
            // A dead actor's graph plays its death; a sheathe would pull it out.
            guard world.combatActor(key: key)?.isDead != true else {
                if owner.weaponDraws.removeValue(forKey: key) != nil {
                    WeaponDrawGraph().writeDrawnHands(of: key, drawn: false, world: world)
                }
                continue
            }
            // A weapon swap waits for the held weapon to be put away first.
            let swapping = owner.weaponChoices[key]?.pending != nil && !world
                .combatIsInKillMove(key)
            let fighting = owner.activity(of: key) != .notFighting
            // A package that uses a weapon chose it already.
            let isScripted = owner.scriptedAttacks[key] != nil
            let wantsDrawn = !swapping && (world.combatIsInKillMove(key) || isScripted
                || fighting || byPackage.contains(key) || followers.contains(key))
            var draw = owner.weaponDraws[key] ?? NPCWeaponDraw()
            let before = draw.state
            // In furniture the weapon stays as it is
            // (docs/skyrim/formats/packages.md#weapon-flags).
            guard !before.isSettled || !world.combatUsesFurniture(key) else { continue }
            if wantsDrawn, !fighting, !isScripted, before == .sheathed {
                equipBestWeapon(of: key, world: world)
            }
            draw.advance(
                wantsDrawn: wantsDrawn, by: CombatLoopRuntime.fixedStepSeconds,
                graphEquipping: draw.state == .drawing && world.combatGraphIsEquipping(key)
            )
            owner.weaponDraws[key] = draw.state == .sheathed && !wantsDrawn ? nil : draw
            WeaponDrawGraph().tellGraph(
                of: key,
                drawGoing: (before, draw.state),
                world: world
            )
        }
    }
}

extension CombatLoopRuntime.WeaponReadiness {
    /// Tells an actor's graph to draw or sheathe its weapon, and which hands are out once
    /// the draw or the sheathe completes
    /// (docs/opensky/animation/actor-state-graph.md#inputs-the-engine-writes).
    struct WeaponDrawGraph {
        func tellGraph(
            of key: ReferenceKey, drawGoing change: (from: WeaponDrawState, to: WeaponDrawState),
            world: any CombatLoopWorld
        ) {
            switch change {
            case (.sheathed, .drawing):
                writeHandTypes(of: key, world: world)
                world.raiseCombatEvent(CombatGraphNames.weapEquip, on: key)
            case (.drawn, .sheathing):
                world.raiseCombatEvent(CombatGraphNames.unequip, on: key)
            case let (from, .drawn) where from != .drawn:
                writeDrawnHands(of: key, drawn: true, world: world)
            case let (from, .sheathed) where from != .sheathed:
                writeDrawnHands(of: key, drawn: false, world: world)
            default:
                break
            }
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
            let magic = drawn && (hands.right.drawsAsMagic || hands.left?.drawsAsMagic == true)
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
    /// Where the weapon of the NPC `key` is. Nil for the player, whose melee state
    /// tracks its own draw.
    public func drawState(of key: ReferenceKey) -> WeaponDrawState? {
        key == .player ? nil : weaponDraws[key]?.state ?? .sheathed
    }
}
