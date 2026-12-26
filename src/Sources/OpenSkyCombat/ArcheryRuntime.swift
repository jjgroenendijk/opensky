// Archery: a held button becomes raised graph events, and a projectile fires on the
// graph's `arrowRelease`. Each frame: `acceptFrame(_:)` raises, fixed steps advance the
// graph, `handleGraphEvents(_:)` reacts. A refused draw costs one ignored event. Only the
// hold time is measured, because UESP's draw damage depends on it.
// See docs/skyrim/combat/archery.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyBehavior
public import OpenSkyCombatInterface
import OpenSkyFormatsESM
public import OpenSkyGameData

@MainActor
public final class ArcheryRuntime {
    public let settings: ArcherySettings
    /// The projectile side, which owns everything already in the air.
    public let projectiles: ProjectileRuntime

    public private(set) var state = ArcheryState()
    /// How long the attack button has been held on the current draw, seconds.
    public private(set) var heldSeconds: Float = 0
    /// The hold time of the last shot that was loosed, so a readout can explain
    /// a damage number after the button has already come back up.
    public private(set) var lastHeldSeconds: Float = 0
    /// The draw share of the last shot, below 1 for a dud: Papyrus `OnPlayerBowShot`'s power.
    public private(set) var lastDrawFraction: Float = 1
    /// Draws the engine asked for, and shots the graph actually loosed. The two
    /// differ by every draw that was cancelled.
    private(set) var drawRequestCount = 0

    /// The bow the player is holding, as a swing profile — the same value melee
    /// resolves, because a bow is a WEAP and its `damage` and `speed` are the
    /// two numbers the archery formulas need. The unarmed profile until
    /// equipment resolves, and then no shot can be taken.
    public var bow = MeleeWeaponProfile.unarmed
    /// The arrow the player has selected: its AMMO damage, the PROJ it
    /// launches, and the FormID the inventory consumes. Nil with an empty
    /// quiver, and then a press shows `sNoArrows` instead of drawing.
    public var arrow: ArcheryAmmunition?
    /// The shooter's fortify multiplier, `ArcheryDamage`'s `bonusMultiplier`. Written by
    /// the session on the same frame as `bow` and `arrow`; 1 until then.
    public var attackMultiplier: Float = 1
    /// The shooter's Weapon Speed Mult actor value; 0 or less counts as 1.
    public var speedMultiplier: Float = 1
    /// What the zoom reads besides the keys: the perk's amount, stamina, and Slow Time.
    /// Written by the session each frame, like `attackMultiplier`.
    public var zoomConditions = BowZoomInput()
    public private(set) var zoom = BowZoom()

    private weak var world: (any ProjectileWorld)?
    private var presses = DrawPresses()
    private var wasDrawing = false
    private var wasPressed = false
    /// A press made with the bow away only draws it, so it aims nothing until let go.
    private var pressedWhileAway = false

    init(
        settings: ArcherySettings,
        projectiles: ProjectileRuntime,
        world: (any ProjectileWorld)? = nil
    ) {
        self.settings = settings
        self.projectiles = projectiles
        self.world = world
    }

    // MARK: - Intent

    /// Takes one frame of archery intent and raises the events its edges imply.
    public func acceptFrame(_ intent: ArcheryIntent) {
        let held = intent.drawing && intent.hasBowEquipped
        pressedWhileAway = held && (pressedWhileAway || !intent.weaponDrawn)
        let pressed = held && !pressedWhileAway
        if pressed, !wasPressed, arrow == nil {
            let arrows = projectiles.arrows
            world?.showArcheryNotice(
                bow.handType == .crossbow ? arrows.noBoltsText : arrows.noArrowsText
            )
        }
        wasPressed = pressed
        let drawing = pressed && arrow != nil
        let step = max(0, intent.deltaTime.isFinite ? intent.deltaTime : 0)
        presses.advance(by: step)
        if drawing {
            heldSeconds = (wasDrawing ? heldSeconds : 0) + step
        } else if wasDrawing {
            presses.release(heldSeconds: heldSeconds)
        }
        raiseIntentEvents(drawing: drawing)
        wasDrawing = drawing
        var conditions = zoomConditions
        conditions.blockHeld = intent.zooming && intent.hasBowEquipped
        conditions.aiming = drawing || state.phase.isDrawing
        zoom.update(conditions, dt: step)
    }

    /// Abandons the draw in progress. The graph hears nothing: a sheathe or a stagger
    /// already takes it out of the draw, as in the game. What a sheath or a stagger
    /// calls, and what the readout's cancel control calls.
    func cancelDraw() {
        guard state.phase.isDrawing || wasDrawing else { return }
        wasDrawing = false
        heldSeconds = 0
        state.handle(ArcheryGraphNames.bowReset)
    }

    // MARK: - Graph events

    /// Advances the shot state by one frame's drained graph events, firing a
    /// projectile on every release among them.
    ///
    /// - Returns: the projectiles this frame launched, in the order the graph
    ///   released them.
    @discardableResult
    public func handleGraphEvents(_ names: [String]) -> [LiveProjectile] {
        var launched: [LiveProjectile] = []
        let stop = ArcheryGraphNames.bowZoomStop
        if names.contains(where: { $0.caseInsensitiveCompare(stop) == .orderedSame }) {
            zoom.stop()
        }
        for change in state.handle(names) where change.loosedArrow {
            if let projectile = loose() {
                launched.append(projectile)
            }
        }
        state.endFrame()
        return launched
    }

    /// Assembles and fires the shot the current draw earned. Public, so the dev spawn
    /// uses the same path. `consumesArrow` false skips the quiver; real shots never do.
    @discardableResult
    public func loose(consumesArrow: Bool = true) -> LiveProjectile? {
        guard let arrow else { return nil }
        lastHeldSeconds = presses.take()
        let multiplier = speedMultiplier.isFinite && speedMultiplier > 0 ? speedMultiplier : 1
        lastDrawFraction = bow.handType == .crossbow ? 1 : ArcheryDamage.drawFraction(
            heldSeconds: lastHeldSeconds, speed: bow.speed * multiplier
        )
        var shot = ProjectileShot.arrow(
            profile: arrow.profile,
            damage: ArcheryDamage.resolve(
                bowDamage: bow.damage,
                arrowDamage: arrow.damage,
                drawFraction: lastDrawFraction,
                // The hit's strike applies the live Archery term, so the shot adds none.
                skill: 0,
                bonusMultiplier: attackMultiplier
            ),
            weapon: bow.weapon,
            ammunition: consumesArrow ? arrow.item : nil,
            enchantment: bow.enchantment,
            impactDataSet: bow.impactDataSet
        )
        shot.isBolt = arrow.isBolt
        heldSeconds = 0
        return projectiles.fire(shot)
    }

    /// One frame of flight for everything already in the air.
    @discardableResult
    public func advanceProjectiles(by frameTime: Float) -> [ProjectileTrace] {
        projectiles.advance(by: frameTime)
    }

    /// Forgets the draw and everything in the air. Called when the bridge
    /// resets, so a teleport cannot land an arrow fired in the cell that was
    /// just left.
    func reset() {
        state.reset()
        heldSeconds = 0
        lastHeldSeconds = 0
        drawRequestCount = 0
        presses = DrawPresses()
        wasDrawing = false
        wasPressed = false
        pressedWhileAway = false
        zoom = BowZoom()
        projectiles.despawnAll()
    }

    // MARK: - Private

    /// Raises the events this frame's intent edges imply.
    private func raiseIntentEvents(drawing: Bool) {
        guard let world, drawing != wasDrawing else { return }
        if drawing {
            drawRequestCount += 1
            world.raiseArcheryEvent(
                bow.handType == .crossbow
                    ? ArcheryGraphNames.crossbowAttackStart : ArcheryGraphNames.bowAttackStart
            )
        } else {
            world.raiseArcheryEvent(ArcheryGraphNames.attackRelease)
        }
    }
}
