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

/// A clip file of a set, as the CRC-32 of its folder and of its name without the extension.
nonisolated public struct AnimationSetFile: Hashable, Sendable {
    public let folder: UInt32
    public let name: UInt32

    public init(folder: UInt32, name: UInt32) {
        self.folder = folder
        self.name = name
    }

    /// The file at an archive path, such as `meshes\\actors\\wolf\\animations\\walk.hkx`.
    public init(path: String) {
        let parts = path.lowercased().split(separator: "\\")
        let file = parts.last ?? ""
        folder = Self.crc(parts.dropLast().joined(separator: "\\"))
        name = Self.crc(file.hasSuffix(".hkx") ? String(file.dropLast(4)) : String(file))
    }

    /// CRC-32 that starts at 0 and is not inverted at the end.
    static func crc(_ text: String) -> UInt32 {
        text.utf8.reduce(0) { crc, byte in
            (0 ..< 8).reduce(crc ^ UInt32(byte)) { value, _ in
                value & 1 == 1 ? value >> 1 ^ 0xEDB8_8320 : value >> 1
            }
        }
    }
}

nonisolated public struct AnimationSet: Equatable, Sendable {
    public let name: String
    public let triggers: [String]
    public let conditions: [AnimationSetCondition]
    public let attacks: [AnimationSetAttack]
    /// The clip files the set loads.
    public let files: [AnimationSetFile]

    public init(
        name: String,
        triggers: [String],
        conditions: [AnimationSetCondition],
        attacks: [AnimationSetAttack],
        files: [AnimationSetFile] = []
    ) {
        self.name = name
        self.triggers = triggers
        self.conditions = conditions
        self.attacks = attacks
        self.files = files
    }

    /// Whether every condition holds. `value` gives a variable; one it does not know fails.
    public func passes(_ value: (String) -> Int?) -> Bool {
        conditions.allSatisfy { condition in
            guard let value = value(condition.variable) else { return false }
            return value >= condition.minimum && value <= condition.maximum
        }
    }

    /// The set of `sets` that gives an actor its attacks for these hand types, or nil
    /// (docs/skyrim/combat/attack-data.md#the-attack-set-of-a-pair-of-hands).
    public static func attackSet(
        in sets: [AnimationSet], hands: AnimationHandTypes, equipmentFlags: UInt32?
    ) -> AnimationSet? {
        guard hands.areAllowed(by: equipmentFlags) else { return nil }
        let chosen = sets.first { set in
            !set.conditions.isEmpty && set.conditions.allSatisfy { condition in
                guard let value = hands.value(of: condition.variable) else {
                    return !set.attacks.isEmpty
                }
                return value >= condition.minimum && value <= condition.maximum
            }
        } ?? (sets.count == 1 ? sets.first : nil)
        return chosen.flatMap { $0.attacks.isEmpty ? nil : $0 }
    }
}

/// What the two hands hold, in the numbers of `iRightHandType` and `iLeftHandType`.
nonisolated public struct AnimationHandTypes: Hashable, Sendable {
    public static let rightVariable = "iRightHandType"
    public static let leftVariable = "iLeftHandType"

    public var right: Int
    public var left: Int

    public init(right: Int, left: Int) {
        self.right = right
        self.left = left
    }

    /// The hand type a condition on `variable` tests, or nil for another variable.
    public func value(of variable: String) -> Int? {
        switch variable {
        case Self.rightVariable: right
        case Self.leftVariable: left
        default: nil
        }
    }

    /// Whether a race with these flags has an attack set for the pair: each hand's type is
    /// allowed, and a type that fills both hands is in both.
    func areAllowed(by equipmentFlags: UInt32?) -> Bool {
        let fillsBoth = [5, 6, 7, 12]
        if fillsBoth.contains(right) || fillsBoth.contains(left), right != left {
            return false
        }
        guard let equipmentFlags else { return true }
        return [right, left].allSatisfy {
            (0 ..< 32).contains($0) && equipmentFlags & (1 << UInt32($0)) != 0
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
        var files: [AnimationSetFile] = []
        for _ in try 0 ..< (lines.count("file count")) {
            try files.append(AnimationSetFile(
                folder: UInt32(truncatingIfNeeded: lines.integer("folder CRC")),
                name: UInt32(truncatingIfNeeded: lines.integer("file CRC"))
            ))
            _ = try lines.integer("file extension")
        }
        return AnimationSet(
            name: name, triggers: triggers, conditions: conditions, attacks: attacks, files: files
        )
    }
}
