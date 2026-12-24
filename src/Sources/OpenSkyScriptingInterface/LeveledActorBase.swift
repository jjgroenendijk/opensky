// What a script reads from the temporary base of a leveled actor: a copy of the placed
// record, with the groups its template flags take from the picked record. See
// docs/skyrim/actors/actor-resolution.md.

public import OpenSkyFormatsESM

nonisolated public struct LeveledActorBase: Equatable, Sendable {
    /// The record the actor was placed with. It gives what no template flag governs.
    public var placed: FormID
    /// 0 male, 1 female.
    public var sex: Int?
    public var race: FormID?
    public var voiceType: FormID?
    /// The name and the flags of "use base data": from the picked record, or the placed one's.
    public var baseData: BaseData

    public struct BaseData: Equatable, Sendable {
        public var name: String?
        public var isPicked: Bool

        public init(name: String?, isPicked: Bool) {
            self.name = name
            self.isPicked = isPicked
        }
    }

    public init(
        placed: FormID, sex: Int?, race: FormID?, voiceType: FormID?, baseData: BaseData
    ) {
        self.placed = placed
        self.sex = sex
        self.race = race
        self.voiceType = voiceType
        self.baseData = baseData
    }
}
