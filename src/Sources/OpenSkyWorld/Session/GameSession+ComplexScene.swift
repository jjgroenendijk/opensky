// The complex scene count of the session (ComplexSceneCount).

extension GameSession {
    /// The command changes the frame that runs next, because commands run between frames.
    public func changeComplexScene(_ argument: Int) {
        complexScene.command(argument)
    }

    public var isSceneComplex: Bool {
        complexScene.isComplex
    }
}
