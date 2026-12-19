// The debug commands that change how an actor or the screen looks.

nonisolated extension AgentDebugCommand {
    /// The commands that change how one actor looks or moves: drunk, eyes, a paired idle.
    static func parseActorLook(
        _ name: String, _ args: AgentArguments
    ) throws(AgentFailure) -> Self {
        switch name {
        case "drunk":
            try .drunk(reference: args.string("ref"), drunk: args.bool("on", default: true))
        case "camera":
            try .camera(mode: args.string("mode"))
        case "avoidance":
            try .avoidance(on: args.bool("on", default: true))
        case "seatlook":
            try .seatedLook(
                yawDegrees: args.float("yaw"),
                cartView: args.has("cart") ? args.bool("cart", default: false) : nil
            )
        case "eyes": try .eyes(reference: args.string("ref"), textureSet: args.string("set"))
        case "paired":
            try .paired(
                reference: args.string("ref"), target: args.string("target"),
                idle: args.string("idle")
            )
        case "translate":
            try .translate(
                reference: args.string("ref"), position: args.vector("to"),
                speed: parseSpeed(args)
            )
        case "angle":
            try parseAngle(args)
        default: try parseScreen(name, args)
        }
    }

    private static func parseAngle(_ args: AgentArguments) throws(AgentFailure) -> Self {
        let degrees = try args.vector("degrees")
        guard degrees.x.isFinite, degrees.y.isFinite, degrees.z.isFinite else { throw args.invalid(
            "degrees",
            "finite"
        ) }
        return try .angle(reference: args.string("ref"), degrees: degrees)
    }

    private static func parseSpeed(_ args: AgentArguments) throws(AgentFailure) -> Float {
        let speed = try args.optionalFloat("speed") ?? 100
        guard speed.isFinite, speed > 0 else { throw args.invalid("speed", "above 0") }
        return speed
    }

    /// The commands that cover the screen: fades, the cart HUD, movies, and titles, and
    /// the sound switch.
    static func parseScreen(
        _ name: String, _ args: AgentArguments
    ) throws(AgentFailure) -> Self {
        switch name {
        case "fade": try parseFade(args)
        case "cartmode": try .cartMode(args.bool("on", default: true))
        case "playbink":
            try .playBink(
                file: args.string("file"), interruptible: args.bool("interruptible", default: false)
            )
        case "skipbink": .skipBink
        case "titles": try .titles(args.string("step"))
        case "sound": try .sound(on: args.bool("on", default: true))
        case "profile":
            try .profile(on: args.bool("on", default: true), out: args.optionalString("out"))
        case "setting":
            try .settings(args.list("values"))
        default: try parseWorldChange(name, args)
        }
    }

    static func parseWorldChange(
        _ name: String, _ args: AgentArguments
    ) throws(AgentFailure) -> Self {
        guard let change = try AgentWorldChange.parse(name, args) else {
            throw AgentFailure(.unknownCommand, "unknown debug command: \(name)")
        }
        return .world(change)
    }

    static func parseKnock(_ args: AgentArguments) throws(AgentFailure) -> Self {
        let damage = try args.float("damage")
        guard damage.isFinite, damage > 0 else { throw args.invalid("damage", "above 0") }
        return try .knock(reference: args.string("ref"), damage: damage)
    }

    static func parseKnockdown(_ args: AgentArguments) throws(AgentFailure) -> Self {
        let magnitude = try args.optionalFloat("magnitude") ?? 10
        guard magnitude.isFinite, magnitude != 0 else { throw args.invalid("magnitude", "not 0") }
        return try .knockdown(reference: args.string("ref"), magnitude: magnitude)
    }

    static func parseGamepad(_ args: AgentArguments) throws(AgentFailure) -> Self {
        let count = try args.optionalInt("count")
        if let count, !(0 ... 3).contains(count) {
            throw args.invalid("count", "0 to 3")
        }
        let press = try args.optionalString("press")?.lowercased()
            .split(separator: ",").map(String.init) ?? []
        return .gamepad(count: count, press: press)
    }

    static func parseFade(_ args: AgentArguments) throws(AgentFailure) -> Self {
        let direction = try args.string("direction").lowercased()
        guard direction == "out" || direction == "in" else {
            throw args.invalid("direction", "out or in")
        }
        return try .fade(AgentFadeRequest(
            fadingOut: direction == "out", black: !args.bool("white", default: false),
            delay: args.optionalFloat("delay") ?? 0, duration: args.optionalFloat("duration") ?? 0
        ))
    }
}
