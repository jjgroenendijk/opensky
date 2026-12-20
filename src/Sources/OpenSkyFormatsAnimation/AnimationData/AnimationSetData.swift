// The animation sets of `meshes\animationsetdatasinglefile.txt`: per project, which
// attack clips each set of hand types plays.
// Layout: docs/skyrim/formats/animation-data.md#animation-set-data.

import Foundation

/// A behaviour variable range a set needs, such as `iRightHandType` 1 to 4.
nonisolated public struct AnimationSetCondition: Equatable, Sendable {
    public let variable: String
    public let minimum: Int
    public let maximum: Int

    public init(variable: String, minimum: Int, maximum: Int) {
        self.variable = variable
        self.minimum = minimum
        self.maximum = maximum
    }
}

/// One attack event of a set and the clips it can play.
nonisolated public struct AnimationSetAttack: Equatable, Sendable {
    public let event: String
    /// The entry's flag: a set flag gives the attack no travel.
    public let hasNoTravel: Bool
    public let clips: [String]

    public init(event: String, hasNoTravel: Bool, clips: [String]) {
        self.event = event
        self.hasNoTravel = hasNoTravel
        self.clips = clips
    }
}

nonisolated public struct AnimationSet: Equatable, Sendable {
    public let name: String
    public let triggers: [String]
    public let conditions: [AnimationSetCondition]
    public let attacks: [AnimationSetAttack]

    public init(
        name: String,
        triggers: [String],
        conditions: [AnimationSetCondition],
        attacks: [AnimationSetAttack]
    ) {
        self.name = name
        self.triggers = triggers
        self.conditions = conditions
        self.attacks = attacks
    }

    /// Whether every condition holds for `variables`; a missing variable reads 0.
    public func matches(_ variables: [String: Int]) -> Bool {
        conditions.allSatisfy { condition in
            let value = variables[condition.variable] ?? 0
            return value >= condition.minimum && value <= condition.maximum
        }
    }
}

nonisolated public struct AnimationSetData: Equatable, Sendable {
    /// The sets of each project, keyed by the lowercased project name, such as
    /// `defaultmale`.
    public let projects: [String: [AnimationSet]]

    public init(text: String) throws {
        var lines = AnimationDataLines(text)
        let projectCount = try lines.count("project count")
        var names: [String] = []
        for _ in 0 ..< projectCount {
            try names.append(Self.projectName(lines.text("project file")))
        }
        var projects: [String: [AnimationSet]] = [:]
        for name in names {
            let setCount = try lines.count("set count")
            var setNames: [String] = []
            for _ in 0 ..< setCount {
                try setNames.append(lines.text("set file"))
            }
            var sets: [AnimationSet] = []
            for setName in setNames {
                try sets.append(Self.set(named: setName, &lines))
            }
            projects[name] = sets
        }
        self.projects = projects
    }

    /// The first set of `project` whose conditions hold and that has attacks.
    public func attackSet(project: String, variables: [String: Int]) -> AnimationSet? {
        projects[project.lowercased()]?.first { !$0.attacks.isEmpty && $0.matches(variables) }
    }

    /// `DefaultMaleData\DefaultMale.txt` is the project `defaultmale`.
    static func projectName(_ path: String) -> String {
        let file = path.split(separator: "\\").last.map(String.init) ?? path
        let stem = file.lowercased().hasSuffix(".txt") ? String(file.dropLast(4)) : file
        return stem.lowercased()
    }

    private static func set(named name: String, _ lines: inout AnimationDataLines) throws
        -> AnimationSet
    {
        guard try lines.text("set version") == "V3" else { throw lines.failure("V3") }
        var triggers: [String] = []
        for _ in try 0 ..< (lines.count("trigger count")) {
            try triggers.append(lines.text("trigger"))
        }
        var conditions: [AnimationSetCondition] = []
        for _ in try 0 ..< (lines.count("condition count")) {
            try conditions.append(AnimationSetCondition(
                variable: lines.text("condition variable"),
                minimum: lines.integer("condition minimum"),
                maximum: lines.integer("condition maximum")
            ))
        }
        var attacks: [AnimationSetAttack] = []
        for _ in try 0 ..< (lines.count("attack count")) {
            let event = try lines.text("attack event")
            let flag = try lines.integer("attack flag")
            var clips: [String] = []
            for _ in try 0 ..< (lines.count("attack clip count")) {
                try clips.append(lines.text("attack clip"))
            }
            attacks.append(AnimationSetAttack(event: event, hasNoTravel: flag != 0, clips: clips))
        }
        // Each animation file of the set: folder CRC, file CRC, and extension.
        for _ in try 0 ..< (lines.count("file count")) * 3 {
            _ = try lines.integer("file entry")
        }
        return AnimationSet(
            name: name, triggers: triggers, conditions: conditions, attacks: attacks
        )
    }
}
