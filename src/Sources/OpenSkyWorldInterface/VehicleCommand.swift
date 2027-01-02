public import OpenSkyFormatsESM
public import OpenSkyWorldState
public import simd

/// One change to the session outside the vehicle rules.
nonisolated public enum VehicleCommand: Equatable, Sendable {
    /// Placements by FormID; the renderer turns them into deltas against its build.
    /// `unscaled` riders draw at scale 1, as `SetVehicle` sets a rider's root scale.
    case publishVehiclePoses([UInt32: float4x4], unscaled: Set<UInt32> = [])
    /// Every follower but the player, so other systems read where it rides.
    case publishCarriedPoses([ReferenceKey: ReferenceTransformOverride])
    /// The riders and the actors linked to a towed cart, each with the FormIDs of the carts
    /// of its own group, whose moving collision it does not collide with.
    case publishLinks([ReferenceKey: Set<UInt32>])
    case placePlayer(ReferenceTransformOverride)
    /// A follower that is not the player is at the pose this frame.
    case followerMoved(ReferenceKey, to: ReferenceTransformOverride)
    /// A follower left its carrier and now rests at the pose.
    case followerRests(ReferenceKey, at: ReferenceTransformOverride)
    /// The follower rests in the air: normal movement drops it onto the ground below.
    case followerFalls(ReferenceKey)
    /// The mount of this rider died: it falls as a ragdoll with no push.
    case riderDrops(ReferenceKey)
    /// The player's view faces the way its body does, in radians clockwise from north.
    case turnPlayerView(heading: Float)
    /// `TetherToHorse` puts the standing horse at the pose, ahead of its cart.
    case carrierHitched(ReferenceKey, at: ReferenceTransformOverride)
    /// Where the cart's parts are now: their moves from the model's places, by lowercased
    /// node name.
    case movePartsOfCart(ReferenceKey, moves: [String: float4x4])
    /// Where the harness bones of the horse that pulls a cart are, in the horse's root frame.
    case hangHarness(ReferenceKey, bones: [String: float4x4])
}
