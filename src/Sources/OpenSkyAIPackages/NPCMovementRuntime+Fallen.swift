// The walk of an actor that is knocked down or paralysed waits until the actor is up
// (docs/skyrim/physics/ragdoll.md#the-walk-and-the-package).

public import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension NPCMovementRuntime {
    /// Takes an actor that falls. Its walk keeps its path and its stuck window.
    public mutating func takeFallen(_ start: NPCFaceStart) -> NPCRiddenHold {
        let actor = start.actor
        var walk = fallen.removeValue(forKey: actor)
        if let mover = movers.removeValue(forKey: actor) {
            moverClocks.remove(actor)
            parked[actor] = NPCParkedMovement(mover, readout: mover.readout(as: .halted))
            onDrive?(NPCMover.WalkReads(owner: mover).stillDrive())
            walk = mover
        }
        let hold = takeRidden(start)
        fallen[actor] = walk
        return hold
    }

    /// The actor is up: its walk goes on from where it stands now.
    public mutating func raiseFallen(_ actor: ReferenceKey) {
        guard
            ridden[actor] == nil, let place = transform(for: actor),
            var walk = fallen.removeValue(forKey: actor)
        else { return }
        walk.goOn(from: place)
        walk.authoredPlacement = drawnPlacement(of: actor) ?? walk.authoredPlacement
        movers[actor] = walk
        parked[actor] = nil
        facings[actor] = nil
        slides[actor] = nil
    }

    /// Parks a sliding actor where it is.
    public mutating func endSlide(of actor: ReferenceKey) {
        guard let slide = slides.removeValue(forKey: actor) else { return }
        parked[actor] = NPCParkedMovement(
            readout: slide.readout(as: .halted), transform: slide.transform,
            formID: slide.formID, scale: slide.scale, drawnPlacement: slide.authoredPlacement
        )
    }

    /// Ends the walk of an actor that lies. True when it had one.
    mutating func stopFallen(_ actor: ReferenceKey) -> Bool {
        guard fallen.removeValue(forKey: actor) != nil else { return false }
        if let hold = ridden[actor] {
            onPersist?(hold.persistence(reason: .halt))
        }
        return true
    }
}

extension NPCMover {
    /// Stands the walker at `place` with its old path. The way it was thrown counts in its next
    /// stuck check.
    mutating func goOn(from place: ReferenceTransformOverride) {
        let feet = place.placement.position
        thrown = followsStaticPath ? .zero : feet - controller.feetPosition
        yaw = NPCYawMath.yaw(fromHeading: place.placement.rotation.z)
        controller = WalkController(
            cameraPosition: feet + SIMD3(0, 0, capsule.eyeHeight), capsule: capsule,
            longBody: longBody, configuration: configuration
        )
        raceRamp = NPCRaceRamp()
        hop = nil
        startMove = nil
        (lastStretchStart, endMove) = (nil, nil)
    }
}
