public import OpenSkyBehavior
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

/// What the world adapters use of `ActorGraphWorldAdapter`.
public protocol ActorGraphWorldPort: AnyObject {
    func drive(_ update: NPCLocomotionDriveUpdate)
    func graphVariableResolution() -> GraphVariableResolution
    var graphs: any ActorGraphPort { get }
    /// Whether the loaded actor can run a graph of its own, dead or alive.
    func canRunGraph(_ actor: ReferenceKey) -> Bool
    /// The root behaviour file of a loaded NPC's race, relative to `meshes` and lowercased.
    func rootBehavior(of actor: ReferenceKey) -> String?
    /// The project whose animation data moves a loaded NPC, such as `defaultmale`.
    func animationProject(of actor: ReferenceKey) -> String?
}

extension ActorGraphWorldPort {
    public func graphInstance(of actor: ReferenceKey) -> BehaviorGraphInstance? {
        graphs.instance(of: actor)
    }

    /// Sets number variables of the actor's graph. A name the graph lacks is left out.
    public func setNumbers(_ values: [String: Float], of actor: ReferenceKey) {
        for (name, value) in values.sorted(by: { $0.key < $1.key }) {
            graphs.setVariable(.real(value), named: name, on: actor)
        }
    }
}
