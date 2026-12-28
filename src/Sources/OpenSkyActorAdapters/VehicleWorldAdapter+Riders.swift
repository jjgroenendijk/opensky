// An NPC gets on and off its mount, for `VehicleWorldAdapter`.

public import OpenSkyFormatsESM
import OpenSkySessionInterface
public import OpenSkyWorldState
import simd

extension VehicleWorldAdapter {
    public func boardingPlace(on mount: ReferenceKey) -> ReferenceTransformOverride? {
        vehiclePose(of: mount).map { boardings.place(on: mount, at: $0) }
    }

    public func getOn(
        _ rider: ReferenceKey, mount: ReferenceKey, bone: String, from place: SIMD3<Float>
    ) {
        boardings.start(rider, on: mount, bone: bone, from: place)
    }

    public func isGettingOn(_ rider: ReferenceKey) -> Bool {
        boardings.isGettingOn(rider)
    }

    /// An NPC that is getting on goes on with that, unless it has to be off at once.
    @discardableResult
    public func dismount(_ rider: ReferenceKey, atOnce: Bool) -> Bool {
        if boardings.isGettingOn(rider) {
            guard atOnce else { return false }
            boardings.cancel(rider)
        }
        guard let commands = dismounts.start(rider, atOnce: atOnce) else { return false }
        run(commands)
        return true
    }

    public func isGettingOff(_ rider: ReferenceKey) -> Bool {
        dismounts.isGettingOff(rider)
    }
}
