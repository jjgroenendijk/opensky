// One frame of the player's melee and archery: the hands and arrow read from the
// gear, the intent handed to the runtimes, and the hits handed to the combat loop.

import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData

/// The melee and archery steps of one frame, over the shared combat state.
struct CombatFrameSteps {
    let shared: CombatShared

    /// One frame of melee. The caller drains `events` every frame, even when
    /// the player is not in control, so no backlog resolves later.
    func advanceMelee(
        events: [String], intent: MeleeIntent, isPlayerControlled: Bool
    ) -> [CombatCommand] {
        defer { shared.pendingCommands = [] }
        let gear = shared.gear
        guard let melee = shared.melee, isPlayerControlled else { return shared.pendingCommands }
        let readied = gear.readiedHands()
        let hands = CombatCore.hands(worn: gear.wornItems(), readied: readied)
        melee.weapon = hands.weapon
        melee.offHand = hands.offHand
        melee.leftWeapon = hands.leftWeapon
        let swing = melee.state.swingID
        melee.acceptFrame(CombatCore.meleeIntent(
            intent, readied: readied, staffInRight: hands.weapon.handType == .staff,
            staffInLeft: hands.offHand == .staff,
            bowAiming: shared.archery?.state.phase.isDrawing == true,
            leftArmed: hands.leftWeapon != nil
        ))
        if let draws = melee.readyOrder {
            melee.readyOrder = nil
            shared.loop?.noteReadyOrder(draws: draws)
        }
        noteHits(melee.handleGraphEvents(events))
        noteWeaponUse(.swing, changed: melee.state.swingID != swing)
        if melee.state.swingID != swing, let weapon = melee.weapon.weapon {
            shared.pendingCommands.append(.playerUsedWeapon(weapon))
        }
        return shared.pendingCommands
    }

    /// One frame of archery. Projectiles fly on outside player control, so an
    /// arrow does not freeze mid-air when the camera leaves walk mode.
    func advanceArchery(
        events: [String],
        intent: ArcheryIntent,
        isPlayerControlled: Bool,
        delta: Float
    ) -> [CombatCommand] {
        defer { shared.pendingCommands = [] }
        guard let archery = shared.archery else { return shared.pendingCommands }
        let gear = shared.gear
        if isPlayerControlled {
            archery.bow = CombatCore.bow(worn: gear.wornItems())
            archery.arrow = gear.selectedArrow(bolts: archery.bow.handType == .crossbow)
            archery.skillMultiplier = shared.strikes
                .skillMultiplier(of: .player, with: archery.bow.handType)
            archery.weaponMult = shared.weaponDamage.weaponMult
            archery.speedMultiplier = gear.weaponSpeedMultiplier()
            archery.zoomConditions = gear.bowZoomConditions(bow: archery.bow.weapon)
            var intent = intent
            intent.hasBowEquipped = archery.bow.weapon != nil
            intent.weaponDrawn = shared.melee.map { $0.state.drawState == .drawn } ?? true
            let shots = archery.state.shotCount
            archery.acceptFrame(intent)
            for _ in archery.handleGraphEvents(events) {
                shared.pendingCommands.append(.playerBowShot(
                    weapon: archery.bow.weapon, ammunition: archery.arrow?.item,
                    power: archery.lastDrawFraction
                ))
                if let bow = archery.bow.weapon {
                    shared.pendingCommands.append(.playerUsedWeapon(bow))
                }
            }
            gear.drainBowZoomStamina(bow: archery.bow.weapon, delta: delta)
            noteWeaponUse(.shot, changed: archery.state.shotCount != shots)
        }
        // Every arrow provokes, a spell only when its effects are hostile.
        let struck = archery.advanceProjectiles(by: delta).filter(\.provokes)
        if let loop = shared.loop {
            let staggered = struck.compactMap {
                ArrowReactions(shared: shared, loop: loop).land($0, bow: archery.bow)
            }
            let targets = struck.filter { $0.shooter ?? .player == .player }.compactMap(\.target)
            if !targets.isEmpty, !archery.bow.isNonHostile {
                loop.notePlayerHits(targets, staggered: Set(staggered))
            }
        }
        return shared.pendingCommands
    }

    func noteWeaponUse(_ use: CombatWeaponUse, changed: Bool) {
        guard changed, shared.loop?.isPlayerInCombat != true else { return }
        shared.pendingCommands.append(.playerAttackedOutsideCombat(use))
    }

    /// A weapon with flags-2 `0x1000` provokes no one it strikes.
    func noteHits(_ hits: [MeleeHitRecord]) {
        guard !hits.isEmpty, shared.melee?.weapon.isNonHostile != true else { return }
        shared.loop?.notePlayerHits(
            hits.map(\.target), staggered: Set(hits.filter(\.staggered).map(\.target))
        )
    }
}
