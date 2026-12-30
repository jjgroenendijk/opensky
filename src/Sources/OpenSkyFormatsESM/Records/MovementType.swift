// MOVT record decoded into engine types: a movement type and its directional
// speeds. The player's gaits are four MOVT records, so locomotion reads their
// forward speeds instead of inventing multipliers. SPED is 11 floats in xEdit's
// order, or 10 without the last; forward sits at indices 4 and 5. Layout:
// docs/skyrim/formats/records.md.

import Foundation
public import OpenSkyFormatsCore

nonisolated public struct MovementType: Equatable, Sendable {
    /// The SPED struct: eight directional speeds in units per second followed
    /// by three rotation speeds in radians per second. Every slot is kept even
    /// where the bridge reads only the forward pair, because dropping fields at
    /// decode time is how a later consumer ends up re-parsing the record.
    public struct Speeds: Equatable, Sendable {
        public let leftWalk: Float
        public let leftRun: Float
        public let rightWalk: Float
        public let rightRun: Float
        public let forwardWalk: Float
        public let forwardRun: Float
        let backWalk: Float
        let backRun: Float
        public let rotateInPlaceWalk: Float
        public let rotateInPlaceRun: Float
        /// Nil in the 10-float form the dragon flight types use.
        public let rotateWhileMovingRun: Float?

        /// Every left and right speed is above 0: a walker may face its path while it steps
        /// aside.
        public var movesSideways: Bool {
            [leftWalk, leftRun, rightWalk, rightRun].allSatisfy { $0 > 0 }
        }

        /// The floats in file order, for round-trip tests and reporting.
        var values: [Float] {
            [
                leftWalk, leftRun, rightWalk, rightRun,
                forwardWalk, forwardRun, backWalk, backRun,
                rotateInPlaceWalk, rotateInPlaceRun
            ] + (rotateWhileMovingRun.map { [$0] } ?? [])
        }

        static let floatCount = 11
        /// `Dragon_Flying_MT` and the other dragon types end after rotate in place run.
        static let shortFloatCount = 10

        /// Decodes SPED, or nil when the field is neither 10 nor 11 finite floats. A
        /// truncated struct is dropped whole rather than zero-padded: a half-read speed
        /// would read as a legitimate "this actor cannot move".
        init?(field data: Data) {
            guard
                [Self.shortFloatCount, Self.floatCount].contains(data.count / 4),
                data.count % 4 == 0
            else { return nil }
            var reader = BinaryReader(data)
            var floats: [Float] = []
            for _ in 0 ..< data.count / 4 {
                guard
                    let value = attempt({ try reader.readFloat32() }),
                    value.isFinite else { return nil }
                floats.append(value)
            }
            self.init(values: floats)
        }

        /// Builds from 10 or 11 file-order floats; nil for any other count.
        init?(values: [Float]) {
            guard [Self.shortFloatCount, Self.floatCount].contains(values.count) else {
                return nil
            }
            leftWalk = values[0]
            leftRun = values[1]
            rightWalk = values[2]
            rightRun = values[3]
            forwardWalk = values[4]
            forwardRun = values[5]
            backWalk = values[6]
            backRun = values[7]
            rotateInPlaceWalk = values[8]
            rotateInPlaceRun = values[9]
            rotateWhileMovingRun = values.count == Self.floatCount ? values[10] : nil
        }
    }

    public let formID: FormID
    let editorID: String?
    /// MNAM — the name the behavior graph and the Creation Kit show. Distinct
    /// from EDID in vanilla (`NPC_Sneaking_MT` is named `NPCSneaking`).
    let name: String?
    /// SPED. Nil when the record carries none or carries a truncated one.
    public let speeds: Speeds?
    /// INAM anim change thresholds: directional and rotation speed in
    /// radians, movement speed in units per second.
    let animChangeThresholds: SIMD3<Float>?
    let skipped: FieldTally

    init(record: ESMRecord) throws {
        guard record.type == "MOVT" else {
            throw ESMError.malformed("expected MOVT record, got \(record.type)")
        }
        var rest = try RecordFields(record: record, type: "MOVT")
        let recordID = rest.formID
        formID = recordID
        var editorID: String?
        var name: String?
        var speeds: Speeds?
        try rest.readEach { field in
            var reader = BinaryReader(field.data)
            switch field.type {
            case "EDID":
                editorID = try reader.readZString()
            case "MNAM":
                name = try reader.readZString()
            case "SPED":
                speeds = Speeds(field: field.data)
            default:
                return false
            }
            return true
        }
        animChangeThresholds = rest.read("INAM") { try $0.readFloat3() }
        skipped = rest.finish()
        self.editorID = editorID
        self.name = name
        self.speeds = speeds
    }
}

/// MOVT records across the load order, keyed by editor ID. Later plugins win,
/// as with GMSTs. Lookup is case-insensitive, like every editor-ID lookup.
nonisolated public struct MovementTypeStore: Equatable, Sendable {
    public private(set) var types: [String: MovementType] = [:]
    /// By `MNAM` in lower case, the name a graph's `iState_*` constant carries.
    public private(set) var typesByName: [String: MovementType] = [:]
    private var typesByFormID: [FormID: MovementType] = [:]
    private(set) var skippedRecords = SkippedRecords()

    public static let empty = MovementTypeStore(types: [:])

    private init(types: [String: MovementType]) {
        self.types = types
    }

    public init(plugins: [(name: String, file: ESMFile)]) {
        for plugin in plugins {
            add(file: plugin.file)
        }
    }

    public func type(editorID: String) -> MovementType? {
        types[editorID.lowercased()]
    }

    /// The type a graph state names, such as `HorseDefault` for `iState_HorseDefault`.
    public func type(named name: String) -> MovementType? {
        typesByName[name.lowercased()]
    }

    /// The type a race's movement slot or override names.
    public func type(formID: FormID) -> MovementType? {
        typesByFormID[formID]
    }

    /// The forward speeds of one movement type, or nil when the record or its
    /// SPED is missing.
    public func forwardSpeeds(editorID: String) -> (walk: Float, run: Float)? {
        guard let speeds = type(editorID: editorID)?.speeds else { return nil }
        return (speeds.forwardWalk, speeds.forwardRun)
    }

    /// Editor IDs of the player gaits OpenSky reads, as vanilla names them.
    public enum PlayerGait: Sendable {
        public static let walking = "NPC_Default_MT"
        public static let sneaking = "NPC_Sneaking_MT"
        public static let sprinting = "NPC_Sprinting_MT"
        public static let swimming = "NPC_Swimming_MT"
    }

    private mutating func add(file: ESMFile) {
        let decoded = file.decodeRecords(of: "MOVT", skipped: &skippedRecords) {
            try MovementType(record: $0)
        }
        for type in decoded {
            if let editorID = type.editorID {
                types[editorID.lowercased()] = type
            }
            if let name = type.name {
                typesByName[name.lowercased()] = type
            }
            typesByFormID[type.formID] = type
        }
    }
}

nonisolated extension MovementType.Speeds {
    /// The speed of a move along `local`, x to the right and y forward: the four
    /// directional speeds mixed by the absolute parts
    /// (docs/skyrim/formats/movement-types.md#direction).
    public func speed(along local: SIMD2<Float>, running: Bool) -> Float {
        let weight = abs(local.x) + abs(local.y)
        let forward = running ? forwardRun : forwardWalk
        guard weight > 0, weight.isFinite else { return forward }
        let side = local.x >= 0 ? (running ? rightRun : rightWalk) : (running ? leftRun : leftWalk)
        let ahead = local.y >= 0 ? forward : (running ? backRun : backWalk)
        return (abs(local.x) * side + abs(local.y) * ahead) / weight
    }

    /// The share of the forward speed a move along `local` keeps; 1 straight ahead.
    public func directionShare(along local: SIMD2<Float>, running: Bool) -> Float {
        let forward = running ? forwardRun : forwardWalk
        guard forward > 0 else { return 1 }
        return speed(along: local, running: running) / forward
    }

    /// The turn rate in radians per second at `blend` from walk (0) to run (1), from the
    /// rotate in place speeds (docs/skyrim/formats/movement-types.md#normalized-speed).
    public func turnRate(walkRunBlend blend: Float) -> Float {
        let share = min(max(blend, 0), 1)
        return rotateInPlaceWalk + (rotateInPlaceRun - rotateInPlaceWalk) * share
    }

    /// The turn rate of a fighter, in radians per second: a normalised speed of 2.25
    /// (docs/skyrim/combat/assist.md#npc-attack-tracking).
    public var combatTurnRate: Float {
        rotateInPlaceRun * 1.25
    }
}
