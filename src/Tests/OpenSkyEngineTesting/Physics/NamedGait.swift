// A gait by its name, for a test target that has no other use for OpenSkyPhysics.

public import OpenSkyPhysics

public enum NamedGait {
    public static func gait(_ name: String) -> LocomotionGait? {
        LocomotionGait(rawValue: name)
    }
}
