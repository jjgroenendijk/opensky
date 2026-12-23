// The debug commands that change the world the way a script or a console line would:
// image space modifiers, spells, enable state, deletion, locks, activation, hit decals,
// and placed objects. Each takes the load-order FormID the reference game's console takes.

/// Starts or removes an image space modifier, as the `ImageSpaceModifier` natives do.
nonisolated public struct AgentModifierRequest: Equatable, Sendable {
    public let modifier: String
    public let strength: Float
    /// Seconds the modifier fades in, or out with `remove`.
    public let fadeSeconds: Float
    /// Held at full strength until removed, as `ApplyCrossFade` does.
    public let crossFade: Bool
    public let remove: Bool

    public init(
        modifier: String, strength: Float, fadeSeconds: Float, crossFade: Bool, remove: Bool
    ) {
        self.modifier = modifier
        self.strength = strength
        self.fadeSeconds = fadeSeconds
        self.crossFade = crossFade
        self.remove = remove
    }
}

nonisolated public enum AgentWorldChange: Equatable, Sendable {
    case imageSpaceModifier(AgentModifierRequest)
    /// Casts a spell from a caster at a target, as `Spell.Cast` does.
    case cast(spell: String, caster: String, target: String?)
    /// Adds or removes a spell, as `Actor.AddSpell` and `RemoveSpell` do.
    case spell(spell: String, reference: String, known: Bool)
    /// Readies a spell in a hand, or clears the hand, as `Actor.EquipSpell` and
    /// `UnequipSpell` do. `hands` holds `left`, `right`, or both.
    case equipSpell(spell: String, reference: String, hands: [String], equipped: Bool)
    /// Gives the player a shout, teaches and unlocks its first `words`, and readies it, as
    /// `AddShout`, `UnlockWord`, and `EquipShout` do.
    case shout(shout: String, words: Int)
    /// Enables or disables a reference, as `ObjectReference.Enable` and `Disable` do.
    case enable(reference: String, enabled: Bool)
    /// Deletes a reference, as `ObjectReference.Delete` does.
    case delete(reference: String)
    /// Locks or unlocks a reference, as `ObjectReference.Lock` does.
    case lock(reference: String, locked: Bool)
    /// Lets a looping sound finish its pass and end, as a `SoundRelease` event does.
    case release(sound: Int)
    /// Grabs a loose object or a dead body as holding Activate does; nil lets go.
    case grab(reference: String?)
    /// Activates a reference, as `ObjectReference.Activate` does.
    case activate(reference: String, activator: String)
    /// Places a blood hit decal on an actor, `height` units above its feet.
    case decal(reference: String, height: Float)
    /// Places a new reference of a base object at another reference, as `PlaceAtMe` does.
    case spawn(base: String, anchor: String)
    /// Damages a destructible object through its stages, as `DamageObject` does.
    case damage(reference: String, amount: Float)
    /// Plays an impact data set where a pick from a reference meets a surface, as
    /// `PlayImpactEffect` does.
    case impact(
        reference: String, impacts: String, node: String, direction: SIMD3<Float>, length: Float
    )
    /// Sets the combat style of one placed actor, as the console's `SetCombatStyle` does.
    /// Nil removes it.
    case combatStyle(reference: String, style: String?)
    /// A sound event of the player at the player's feet, as `CreateDetectionEvent` makes.
    case detectionEvent(level: Float)
    /// Changes the complex scene count of the next frame: 0 takes 1 away, another adds 1.
    case complexScene(argument: Int)

    static func parse(_ name: String, _ args: AgentArguments) throws(AgentFailure) -> Self? {
        switch name {
        case "imod": try parseModifier(args)
        case "cast":
            try .cast(
                spell: args.string("spell"), caster: args.optionalString("ref") ?? "player",
                target: args.optionalString("target")
            )
        case "spell", "equipspell": try parseSpell(name, args)
        case "enable", "disable":
            try .enable(reference: args.string("ref"), enabled: name == "enable")
        case "delete": try .delete(reference: args.string("ref"))
        case "lock":
            try .lock(reference: args.string("ref"), locked: args.bool("on", default: true))
        case "release": try .release(sound: args.int("id"))
        case "grab": try .grab(reference: args.optionalString("ref"))
        case "activate":
            try .activate(
                reference: args.string("ref"), activator: args.optionalString("by") ?? "player"
            )
        default: try parseObjectChange(name, args)
        }
    }

    /// The changes that strike, damage, or place an object, and the detection event.
    private static func parseObjectChange(
        _ name: String, _ args: AgentArguments
    ) throws(AgentFailure) -> Self? {
        switch name {
        case "decal": try parseDecal(args)
        case "damage": try parseDamage(args)
        case "impact": try parseImpact(args)
        case "spawn":
            try .spawn(base: args.string("base"), anchor: args.optionalString("at") ?? "player")
        case "detectionevent": try parseDetectionEvent(args)
        case "shout": try parseShout(args)
        case "combatstyle":
            try .combatStyle(
                reference: args.string("ref"), style: args.optionalString("style")
            )
        case "complexscene": try .complexScene(argument: args.int("value"))
        default: nil
        }
    }

    private static func parseShout(_ args: AgentArguments) throws(AgentFailure) -> Self {
        let words = try args.optionalInt("words") ?? 3
        guard (1 ... 3).contains(words) else { throw args.invalid("words", "1 to 3") }
        return try .shout(shout: args.string("shout"), words: words)
    }

    private static func parseDetectionEvent(
        _ args: AgentArguments
    ) throws(AgentFailure) -> Self {
        let level = try args.float("level")
        guard level >= 0 else {
            throw AgentFailure(.invalidArgument, "level must be 0 or more")
        }
        return .detectionEvent(level: level)
    }

    private static func parseModifier(_ args: AgentArguments) throws(AgentFailure) -> Self {
        let strength = try args.optionalFloat("strength") ?? 1
        guard strength.isFinite, strength >= 0 else { throw args.invalid("strength", "0 or more") }
        let fade = try args.optionalFloat("fade") ?? 0
        guard fade.isFinite, fade >= 0 else { throw args.invalid("fade", "0 or more seconds") }
        return try .imageSpaceModifier(AgentModifierRequest(
            modifier: args.string("modifier"), strength: strength, fadeSeconds: fade,
            crossFade: args.bool("crossfade", default: false),
            remove: args.bool("off", default: false)
        ))
    }

    private static func parseSpell(
        _ name: String, _ args: AgentArguments
    ) throws(AgentFailure) -> Self {
        guard name == "spell" else { return try parseEquipSpell(args) }
        return try .spell(
            spell: args.string("spell"), reference: args.optionalString("ref") ?? "player",
            known: args.bool("on", default: true)
        )
    }

    private static func parseEquipSpell(_ args: AgentArguments) throws(AgentFailure) -> Self {
        let hand = try args.optionalString("hand") ?? "right"
        let hands: [String]
        switch hand {
        case "left", "right": hands = [hand]
        case "both": hands = ["left", "right"]
        default: throw args.invalid("hand", "left, right, or both")
        }
        return try .equipSpell(
            spell: args.string("spell"), reference: args.optionalString("ref") ?? "player",
            hands: hands, equipped: !args.bool("off", default: false)
        )
    }

    private static func parseDamage(_ args: AgentArguments) throws(AgentFailure) -> Self {
        let amount = try args.float("amount")
        guard amount.isFinite else { throw args.invalid("amount", "a finite number") }
        return try .damage(reference: args.string("ref"), amount: amount)
    }

    private static func parseImpact(_ args: AgentArguments) throws(AgentFailure) -> Self {
        let direction = try SIMD3(
            args.optionalFloat("dx") ?? 0, args.optionalFloat("dy") ?? 0,
            args.optionalFloat("dz") ?? -1
        )
        guard
            direction.x.isFinite, direction.y.isFinite, direction.z.isFinite,
            direction != .zero
        else { throw args.invalid("dz", "a finite direction that is not zero") }
        let length = try args.optionalFloat("length") ?? 512
        guard length.isFinite, length > 0 else { throw args.invalid("length", "above 0") }
        return try .impact(
            reference: args.string("ref"), impacts: args.string("impacts"),
            node: args.optionalString("node") ?? "", direction: direction, length: length
        )
    }

    private static func parseDecal(_ args: AgentArguments) throws(AgentFailure) -> Self {
        let height = try args.optionalFloat("height") ?? 100
        guard height.isFinite, height >= 0 else { throw args.invalid("height", "0 or more") }
        return try .decal(reference: args.string("ref"), height: height)
    }
}
