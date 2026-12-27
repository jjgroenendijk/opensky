// The player's numbers in the bar under an item menu, sent as one object. The movie
// writes every text and meter itself. See docs/skyrim/ui/item-menu-bar.md.

import Foundation
public import OpenSkyFormatsSWF
public import OpenSkyGameData

nonisolated public struct ItemMenuBar: Equatable, Sendable {
    /// Health, magicka, or stamina.
    public struct Meter: Equatable, Sendable {
        public var current: Float
        public var full: Float
        /// The base value, which a fortify or a drain moves `full` away from.
        public var base: Float

        public init(current: Float, full: Float, base: Float) {
            self.current = current
            self.full = full
            self.base = base
        }

        var colour: String {
            if full - base > 0.001 { return "#189515" }
            return base - full > 0.001 ? "#FF0000" : "#FFFFFF"
        }
    }

    public var gear = WornGear.none
    public var armour: Float = 0
    /// Nil outside Survival Mode, which hides the line.
    public var warmth: Float?
    public var carried: Float = 0
    public var capacity: Float = 0
    public var gold: Int32 = 0
    public var meters: [ActorValueKind: Meter] = [:]
    public var voicePoints: Float = 0
    public var fullVoicePoints: Float = 0
    /// Such as "2 Dragon Souls".
    public var dragonSouls = ""

    public init(gold: Int32 = 0, carried: Float = 0) {
        self.gold = gold
        self.carried = carried
    }

    var fields: [String: AS2Value] {
        var fields: [String: AS2Value] = [
            "damage": .integer(gear.damage),
            "armor": .number(Double(armour)),
            "encumbrance": .integer(Self.halfUp(carried)),
            "maxEncumbrance": .integer(Self.halfUp(capacity)),
            "gold": .integer(Int(gold)),
            "shoutPoints": .number(Double(voicePoints)),
            "maxShoutPoints": .number(Double(fullVoicePoints)),
            "dragonSoulText": .string(dragonSouls)
        ]
        if let warmth {
            fields["warmth"] = .number(Double(warmth))
        }
        for (kind, meter) in meters {
            let name = kind.rawValue
            fields[name] = .number(Double(meter.current))
            fields["max\(name.prefix(1).uppercased())\(name.dropFirst())"] = .number(
                Double(meter.full)
            )
            fields["\(name)Color"] = .string(meter.colour)
        }
        return fields
    }

    static let callback = "UpdatePlayerInfo"

    /// The inventory, container, and magic menus take the object alone.
    public func publish(runtime: SWFMovieRuntime) {
        runtime.callMovie(Self.callback, arguments: [object(in: runtime)])
    }

    /// The barter menu also shows both purses.
    public func publish(for model: ContainerMenuModel, runtime: SWFMovieRuntime) {
        guard model.mode == .barter else {
            publish(runtime: runtime)
            return
        }
        runtime.callMovie(Self.callback, arguments: [
            .integer(Int(gold)), .integer(Int(model.containerGold)),
            .string(model.containerName), object(in: runtime)
        ])
    }

    private func object(in runtime: SWFMovieRuntime) -> AS2Value {
        let object = runtime.runtime.makeObject()
        for (name, value) in fields.sorted(by: { $0.key < $1.key }) {
            object.assign(value, for: name)
        }
        return .object(object)
    }

    private static func halfUp(_ value: Float) -> Int {
        value.isFinite ? Int((value + 0.5).rounded(.down)) : 0
    }
}
