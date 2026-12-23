// Whether the scene is complex, which holds back blood, projectile marks, and trees
// (docs/skyrim/formats/body-parts.md#blood-around-a-hit). A save does not keep the count.

nonisolated public struct ComplexSceneCount: Equatable, Sendable {
    public private(set) var value = 0
    /// What the console added since the last count.
    private var change = 0

    public init() {}

    public var isComplex: Bool {
        value != 0
    }

    /// Counts again for a new frame. The console's changes hold for this one frame.
    public mutating func startFrame(objects: Int) {
        value = objects + change
        change = 0
    }

    /// The console command: 0 takes 1 away, and any other number adds 1.
    public mutating func command(_ argument: Int) {
        change += argument == 0 ? -1 : 1
    }
}

extension GameSession {
    /// The command changes the frame that runs next, because commands run between frames.
    public func changeComplexScene(_ argument: Int) {
        complexScene.command(argument)
    }

    public var isSceneComplex: Bool {
        complexScene.isComplex
    }
}
