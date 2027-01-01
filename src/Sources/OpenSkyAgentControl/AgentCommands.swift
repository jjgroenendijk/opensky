// The typed commands the router hands the game. Parsing lives here, so a
// malformed argument is caught and tested without the app.

import Foundation

/// A read of game state. Each case answers with one JSON object.
nonisolated public enum AgentStateQuery: Equatable, Sendable {
    case player
    case target
    case actors(radius: Float, detailed: Int = AgentStateQuery.defaultDetailedActors)
    case menu
    case quest(String)
    case scenes
    /// With a reference, also its script instances and their variables.
    case scripts(reference: String?)
    /// The actor's package, its procedure progress, and its newest move result.
    case packages(reference: String)
    /// An actor's seat, or a piece of furniture's markers and who holds them.
    case furniture(reference: String)
    /// Each running object graph, such as a trap's, with its state and bone positions.
    case objects(reference: String?)
    /// Each running effect or armour addon graph, with its actor, state, and last event taken.
    case effects(reference: String?)
    /// The placed meshes that play node controllers; with a reference, its driven nodes.
    case nodes(reference: String?)
    /// Each actor in the air, or one actor's flight, with the player's dragon.
    case flight(reference: String?)
    /// The player's mount: its kind, phase, motion, and a dragon's flight and orders.
    case mount(reference: String?)
    /// The cape cloth switch and how many capes stepped in the last frame.
    case cloth
    /// The frame profile recording: on or off, its file, and the frames in it.
    case profile
    /// The player's grab: its switch, the Activate phase, and what is held.
    case grab
    /// Each paired animation playing, with both actors' graph roles and paired clips.
    case paired
    /// Follower command mode: its phase, the follower, and the last decision and outcome.
    case favor
    /// The alarms a seen crime raised: each witness's role, the fights, and the theft mark.
    case alarm
    /// The push and splash settings, and the newest knocks, pushes, and splashes.
    case impulses
    /// The newest world-state writes, and whether the streamer is loading or rebuilding.
    case changes(limit: Int)
    case actorValue(reference: String, name: String)
    case global(String)
    case time
    case frame
    /// The view in the values the reference game's console takes.
    case view
    /// The last new game started at a chosen place.
    case newGame
    /// The playing music type and track.
    case music
    /// The playing sounds and the newest ones started.
    case sounds
    /// The voice lines said now, their lips against their audio, and how lines ended.
    case speech
    /// The story-manager events fired this session, by code, and the newest ones.
    case story
    /// NPC conversations, walks, watchers, checked bodies, and social timers.
    case social
    /// The journal's misc stats counted so far.
    case stats
    /// The combat and AI helper rules: tracking, auto-aim, danger, reactions, levels.
    case assist
    /// The shots in the air, the arrows standing, and how the newest shots ended.
    case projectiles
    /// The destructible objects near the player, the newest explosions, and the runes.
    case destruction
    /// What one condition function returns now, run on a reference.
    case condition(AgentConditionProbe)
    /// The static collision shapes whose bounds reach within `radius` of a point.
    case collision(position: SIMD3<Float>, radius: Float)
    /// Loose rigid bodies: counts, last step's contacts, and each awake body.
    case physics
    /// The steps from Play to the game window, with their times.
    case load

    public static let defaultActorRadius: Float = 4096
    /// A full row is about 2,500 characters, and one reply line holds 128 KiB.
    public static let defaultDetailedActors = 8

    public static func parse(_ name: String, _ args: AgentArguments) throws(AgentFailure) -> Self {
        switch name {
        case "player": return .player
        case "target": return .target
        case "actors": return try .actors(
                radius: args.optionalFloat("radius") ?? defaultActorRadius,
                detailed: args.optionalInt("detailed") ?? defaultDetailedActors
            )
        case "menu": return .menu
        case "quest": return try .quest(args.string("id"))
        case "av": return try .actorValue(reference: args.string("ref"), name: args.string("name"))
        case "global": return try .global(args.string("id"))
        case "time": return .time
        case "frame": return .frame
        case "view": return .view
        default:
            guard let query = try inspection(name, args) else {
                throw AgentFailure(.unknownCommand, "unknown state query: \(name)")
            }
            return query
        }
    }

    /// The reads that look inside the scripts, scenes, and packages.
    private static func inspection(
        _ name: String, _ args: AgentArguments
    ) throws(AgentFailure) -> Self? {
        switch name {
        case "scenes": .scenes
        case "scripts": try .scripts(reference: args.optionalString("ref"))
        case "packages": try .packages(reference: args.string("ref"))
        case "furniture": try .furniture(reference: args.optionalString("ref") ?? "player")
        case "objects": try .objects(reference: args.optionalString("ref"))
        case "effects": try .effects(reference: args.optionalString("ref"))
        case "nodes": try .nodes(reference: args.optionalString("ref"))
        case "changes": try .changes(limit: args.optionalInt("limit") ?? 20)
        case "collision":
            try .collision(
                position: args.vector("pos"),
                radius: args.optionalFloat("radius") ?? 128
            )
        case "condition":
            try .condition(AgentConditionProbe(
                function: args.string("function"),
                reference: args.optionalString("ref") ?? "player",
                parameter: args.optionalString("param"),
                parameter2: args.optionalString("param2"),
                target: args.optionalString("target")
            ))
        default: try riding(name, args)
        }
    }

    private static func riding(
        _ name: String, _ args: AgentArguments
    ) throws(AgentFailure) -> Self? {
        switch name {
        case "flight": try .flight(reference: args.optionalString("ref"))
        case "mount": try .mount(reference: args.optionalString("ref"))
        default: session(name)
        }
    }

    /// The reads that take no arguments: follower commands, and pushes.
    private static func session(_ name: String) -> Self? {
        switch name {
        case "cloth": .cloth
        case "grab": .grab
        case "paired": .paired
        case "favor": .favor
        case "impulses": .impulses
        case "newgame": .newGame
        case "music": .music
        case "sounds": .sounds
        case "story": .story
        case "social": .social
        default: inspections[name]
        }
    }
}

/// What `debug flight` asks of a flying actor.
nonisolated public enum AgentFlightOrder: String, Equatable, Sendable {
    case takeOff = "takeoff"
    case land
    /// Land on the nearest perch.
    case perch
    /// Land at once, as a hasty or a crash landing request does.
    case hasty
    case crash
    /// Catch a target in flight.
    case grab
}

/// Where a teleport goes.
nonisolated public enum AgentTeleportTarget: Equatable, Sendable {
    /// A cell by editor ID, like the console's `coc`.
    case cell(String)
    /// An exterior cell by grid coordinates; a nil worldspace keeps the current one.
    case grid(x: Int32, y: Int32, worldspace: String? = nil)
    /// Next to a placed reference.
    case reference(String)
    /// A world position in game units; a nil worldspace keeps the current one.
    case position(SIMD3<Float>, worldspace: String? = nil)
}

/// `Game.FadeOutGame`'s arguments, in seconds.
nonisolated public struct AgentFadeRequest: Equatable, Sendable {
    public let fadingOut: Bool
    public let black: Bool
    public let delay: Float
    public let duration: Float

    public init(fadingOut: Bool, black: Bool, delay: Float, duration: Float) {
        self.fadingOut = fadingOut
        self.black = black
        self.delay = delay
        self.duration = duration
    }
}

/// A debug change. Each follows the vanilla console command of the same
/// meaning where one exists.
nonisolated public enum AgentDebugCommand: Equatable, Sendable {
    case teleport(AgentTeleportTarget)
    /// Moves the player and sets the camera, hour, and weather in one step.
    case view(AgentViewTarget)
    case setTime(hour: Float)
    case weather(String?)
    /// Starts a new game at a chosen place, as the launcher's Play does.
    case newGame(AgentNewGameRequest)
    case setActorValue(reference: String, name: String, value: Float)
    case modActorValue(reference: String, name: String, delta: Float)
    /// `equip` then equips the item on the player, as `EquipItem` does.
    case addItem(
        reference: String, item: String, count: Int32, equip: Bool = false,
        leftHand: Bool = false
    )
    case removeItem(reference: String, item: String, count: Int32)
    case setQuestStage(quest: String, stage: Int)
    case kill(String)
    case resurrect(String)
    /// Cuts a dead actor's head off, as a severing killing blow does.
    case decapitate(String)
    case overlay(name: String, enabled: Bool)
    /// The scene pass's debug channel, such as `wireframe`, or `off`.
    case channel(String)
    /// The sun shadow tier: `off`, `low`, or `high`.
    case shadows(String)
    /// Fades the screen as Papyrus `Game.FadeOutGame` does.
    case fade(AgentFadeRequest)
    /// Puts the HUD into or out of cart mode, as Papyrus `Game.SetHudCartMode` does.
    case cartMode(Bool)
    /// Holds the loading screen with this `LSCR` editor ID on screen; nil releases it.
    case loadScreen(String?)
    /// Fast travels to the map marker with this name, as the map does, without its refusals.
    case fastTravel(marker: String)
    /// Plays a Bink movie from `Data\Video`, as Papyrus `Game.PlayBink` does.
    case playBink(file: String, interruptible: Bool)
    /// Ends the playing movie, even one a key cannot skip.
    case skipBink
    /// Shows or hides the opening titles, or plays one clip, as the `MQ101` scripts do.
    case titles(String)
    /// Opens the race menu, as the console's `ShowRaceMenu` does; `limited` is
    /// `Game.ShowLimitedRaceMenu`.
    case raceMenu(limited: Bool)
    /// Opens the book menu on a book or note by editor ID.
    case book(item: String)
    /// Opens the skills menu as the Quick Stats key does. `sky` turns the perk sky on
    /// or off; `levels` first earns that many character levels.
    case skillsMenu(sky: Bool?, levels: Int)
    /// Runs the benchmark tour; the reply comes when the tour ends.
    case benchmark(AgentBenchmarkRequest)
    /// Seats the actor in `furniture`, or in the nearest loaded furniture with a free seat.
    case sit(reference: String, furniture: String?)
    /// Gets the actor up from its seat.
    case stand(String)
    /// Starts follower command mode, as `SetDoingFavor` does; with `target`, also
    /// commands the follower to use it; `exit` leaves command mode.
    case favor(reference: String, target: String?, exit: Bool)
    /// Sets or clears the player-teammate flag, as `SetPlayerTeammate` does.
    case teammate(reference: String, on: Bool)
    /// Sets an actor's relationship rank toward the player, as `SetRelationshipRank` does.
    case relationship(reference: String, rank: Int)
    /// Passes the hours as the wait menu does; `sleeping` as the rest menu does.
    case passTime(hours: Int, sleeping: Bool)
    /// Forces an actor that flies to take off or to land.
    case flight(reference: String, order: AgentFlightOrder, target: String? = nil)
    /// Starts or stops an actor's drunk state, as the idles `IdleDrunkStart` and
    /// `IdleDrunkStop` do.
    case drunk(reference: String, drunk: Bool)
    /// Turns a seated player's view by `yawDegrees` to the right, and sets the cart view
    /// flag when `cartView` is given.
    case seatedLook(yawDegrees: Float, cartView: Bool?)
    /// Switches the camera mode: `fly`, `first`, or `third`. The fly camera is a developer
    /// view the Toggle POV key does not reach.
    case camera(mode: String)
    /// The game's velocity-obstacle switch for walkers.
    case avoidance(on: Bool)
    /// Plays an `IDLE` with a target, as `PlayIdleWithTarget` does: a paired idle plays
    /// on both actors.
    case paired(reference: String, target: String, idle: String)
    /// Moves a reference to a position over time, as `TranslateTo` does.
    case translate(reference: String, position: SIMD3<Float>, speed: Float)
    /// Sets a reference's angles in degrees, as `SetAngle` does.
    case angle(reference: String, degrees: SIMD3<Float>)
    /// Knocks an actor back as a melee hit of `damage` from the player would.
    case knock(reference: String, damage: Float)
    /// Knocks an actor down as a ragdoll, away from the player, as `PushActorAway` does.
    case knockdown(reference: String, magnitude: Float)
    /// Gives the player a perk by editor ID, or takes it away, as `Actor.AddPerk` does.
    case perk(editorID: String, owned: Bool)
    /// Puts the player in a beast form, `werewolf` or `vampirelord`, or ends it with `none`.
    case beastForm(String)
    /// Links two ragdolls' bones, or unlinks them, as the Havok constraint natives do.
    case link(AgentRagdollLink, linked: Bool)
    /// Draws an actor's eyes with a TXST, as `Actor.SetEyeTexture` does.
    case eyes(reference: String, textureSet: String)
    /// Reports `count` gamepads when fewer are real, and presses gamepad buttons for a frame.
    case gamepad(count: Int?, press: [String])
    /// Sends an event to the actor's sub-graphs, as `Actor.PlaySubGraphAnimation` does.
    case subGraphEvent(reference: String, event: String)
    /// Sets a variable on the actor's sub-graphs, as `Actor.SetSubGraphFloatVariable` does.
    case subGraphVariable(reference: String, name: String, value: Float)
    /// Mutes or unmutes the game's whole sound output.
    case sound(on: Bool)
    /// Starts a frame profile recording into `out`, or stops it.
    case profile(on: Bool, out: String?)
    /// `id=value` player settings applied over the saved ones until the next call.
    case settings([String])
    /// A change a script or a console line could make: a modifier, a spell, a decal.
    case world(AgentWorldChange)

    public static func parse(_ name: String, _ args: AgentArguments) throws(AgentFailure) -> Self {
        switch name {
        case "teleport": try .teleport(parseTeleport(args))
        case "view": try .view(AgentViewTarget.parse(args))
        case "time": try .setTime(hour: parseHour(args))
        case "weather": try .weather(args.optionalString("id"))
        case "newgame": try .newGame(.parse(args))
        case "av": try parseActorValue(args)
        case "item": try parseItem(args)
        case "quest":
            try .setQuestStage(quest: args.string("id"), stage: args.int("stage"))
        case "kill", "decapitate", "resurrect": try parseActorLife(name, args)
        case "racemenu", "book", "skillsmenu": try parseMenu(name, args)
        default: try parseFurniture(name, args)
        }
    }

    private static func parseActorLife(
        _ name: String, _ args: AgentArguments
    ) throws(AgentFailure) -> Self {
        let reference = try args.string("ref")
        switch name {
        case "kill": return .kill(reference)
        case "decapitate": return .decapitate(reference)
        default: return .resurrect(reference)
        }
    }

    private static func parseMenu(
        _ name: String,
        _ args: AgentArguments
    ) throws(AgentFailure) -> Self {
        switch name {
        case "racemenu": try .raceMenu(limited: args.bool("limited", default: false))
        case "book": try .book(item: args.string("id"))
        default: try parseSkillsMenu(args)
        }
    }

    private static func parseSkillsMenu(_ args: AgentArguments) throws(AgentFailure) -> Self {
        let levels = try args.optionalInt("levelup") ?? 0
        guard (0 ... 10).contains(levels) else { throw args.invalid("levelup", "0 to 10") }
        guard args.has("sky") else { return .skillsMenu(sky: nil, levels: levels) }
        return try .skillsMenu(sky: args.bool("sky", default: true), levels: levels)
    }

    private static func parseFurniture(
        _ name: String, _ args: AgentArguments
    ) throws(AgentFailure) -> Self {
        switch name {
        case "sit":
            return try .sit(
                reference: args.optionalString("ref") ?? "player",
                furniture: args.optionalString("furniture")
            )
        case "stand": return try .stand(args.optionalString("ref") ?? "player")
        case "favor":
            return try .favor(
                reference: args.string("ref"), target: args.optionalString("target"),
                exit: args.bool("exit", default: false)
            )
        case "teammate":
            return try .teammate(
                reference: args.string("ref"), on: !args.bool("off", default: false)
            )
        case "relationship":
            let rank = try args.int("rank")
            guard (-4 ... 4).contains(rank) else { throw args.invalid("rank", "-4 to 4") }
            return try .relationship(reference: args.string("ref"), rank: rank)
        case "rest":
            let hours = try args.int("hours")
            guard (1 ... 24).contains(hours) else { throw args.invalid("hours", "1 to 24") }
            return try .passTime(hours: hours, sleeping: args.bool("sleep", default: false))
        case "subgraph": return try parseSubGraph(args)
        case "loadscreen": return try .loadScreen(args.optionalString("id"))
        case "fasttravel": return try .fastTravel(marker: args.string("marker"))
        default: return try parseRender(name, args)
        }
    }

    private static func parseSubGraph(_ args: AgentArguments) throws(AgentFailure) -> Self {
        let reference = try args.string("ref")
        if let event = try args.optionalString("event") {
            return .subGraphEvent(reference: reference, event: event)
        }
        guard let name = try args.optionalString("var") else {
            throw args.invalid("event", "an event, or --var with --value")
        }
        return try .subGraphVariable(reference: reference, name: name, value: args.float("value"))
    }

    private static func parseRender(
        _ name: String, _ args: AgentArguments
    ) throws(AgentFailure) -> Self {
        switch name {
        case "overlay":
            try .overlay(name: args.string("name"), enabled: args.bool("on", default: true))
        case "channel": try .channel(args.string("mode"))
        case "shadows": try .shadows(args.string("quality"))
        case "flight": try parseFlight(args)
        case "knock": try parseKnock(args)
        case "knockdown": try parseKnockdown(args)
        case "perk": try .perk(editorID: args.string("perk"), owned: args.bool("on", default: true))
        case "form": try .beastForm(args.string("form").lowercased())
        case "link":
            try .link(
                AgentRagdollLink(
                    reference: args.string("ref"), node: args.string("node"),
                    other: args.string("other"), otherNode: args.string("othernode")
                ),
                linked: args.bool("on", default: true)
            )
        case "gamepad": try parseGamepad(args)
        default: try parseActorLook(name, args)
        }
    }

    private static func parseFlight(_ args: AgentArguments) throws(AgentFailure) -> Self {
        guard let order = try AgentFlightOrder(rawValue: args.string("order").lowercased()) else {
            throw args.invalid("order", "takeoff, land, perch, hasty, crash, or grab")
        }
        return try .flight(
            reference: args.string("ref"), order: order,
            target: order == .grab ? args.string("target") : nil
        )
    }

    private static func parseTeleport(
        _ args: AgentArguments
    ) throws(AgentFailure) -> AgentTeleportTarget {
        if args.has("cell") {
            return try .cell(args.string("cell"))
        }
        if args.has("ref") {
            return try .reference(args.string("ref"))
        }
        let worldspace = try args.optionalString("worldspace")
        if args.has("pos") {
            return try .position(args.vector("pos"), worldspace: worldspace)
        }
        if args.has("x") || args.has("y") {
            let x = try args.int("x")
            let y = try args.int("y")
            guard let gridX = Int32(exactly: x), let gridY = Int32(exactly: y) else {
                throw args.invalid("x", "a cell grid number")
            }
            return .grid(x: gridX, y: gridY, worldspace: worldspace)
        }
        throw AgentFailure(.invalidArgument, "debug.teleport: give cell, ref, pos, or x and y")
    }

    private static func parseHour(_ args: AgentArguments) throws(AgentFailure) -> Float {
        let hour = try args.float("hour")
        guard (0 ..< 24).contains(hour) else { throw args.invalid("hour", "in [0, 24)") }
        return hour
    }

    private static func parseActorValue(_ args: AgentArguments) throws(AgentFailure) -> Self {
        let reference = try args.optionalString("ref") ?? "player"
        let name = try args.string("name")
        if args.has("mod") {
            return try .modActorValue(reference: reference, name: name, delta: args.float("mod"))
        }
        return try .setActorValue(reference: reference, name: name, value: args.float("value"))
    }

    private static func parseItem(_ args: AgentArguments) throws(AgentFailure) -> Self {
        let reference = try args.optionalString("ref") ?? "player"
        let item = try args.string("id")
        let count = try args.optionalInt("count") ?? 1
        let leftHand = try args.bool("left", default: false)
        let equip = try args.bool("equip", default: false) || leftHand
        guard let amount = Int32(exactly: count), amount != 0 else {
            throw args.invalid("count", "a non-zero whole number")
        }
        guard amount > 0 else {
            if equip {
                throw args.invalid("equip", "only with a positive count")
            }
            return .removeItem(reference: reference, item: item, count: -amount)
        }
        return .addItem(
            reference: reference, item: item, count: amount, equip: equip, leftHand: leftHand
        )
    }
}

/// How an input action is applied.
nonisolated public enum AgentInputPhase: String, Sendable {
    /// Held actions go down and stay down; one-shot actions fire once, as a tap.
    case press
    /// Goes down and stays down until `release`, even for activate.
    case hold
    case release
}

/// By default a screenshot is the next frame the window presents. A size or
/// `worldOnly` needs a second render, so it implies `offscreen`.
nonisolated public struct AgentScreenshotRequest: Equatable, Sendable {
    public var path: String
    public var width: Int?
    public var height: Int?
    public var worldOnly: Bool
    public var offscreen: Bool

    public init(
        path: String, width: Int? = nil, height: Int? = nil, worldOnly: Bool = false,
        offscreen: Bool = false
    ) {
        self.path = path
        self.width = width
        self.height = height
        self.worldOnly = worldOnly
        self.offscreen = offscreen || worldOnly || width != nil || height != nil
    }

    public static func parse(_ args: AgentArguments) throws(AgentFailure) -> Self {
        let path = try args.string("out")
        guard path.hasPrefix("/") else { throw args.invalid("out", "an absolute path") }
        var size: [Int]?
        if let text = try args.optionalString("size") {
            let parts = text.lowercased().split(separator: "x").compactMap { Int($0) }
            guard parts.count == 2, parts.allSatisfy({ (16 ... 8192).contains($0) }) else {
                throw args.invalid("size", "WxH, each 16 to 8192")
            }
            size = parts
        }
        return try Self(
            path: path, width: size?[0], height: size?[1],
            worldOnly: args.bool("worldOnly", default: false),
            offscreen: args.bool("offscreen", default: false)
        )
    }
}

/// The two bone bodies a `debug link` joins.
nonisolated public struct AgentRagdollLink: Equatable, Sendable {
    public let reference: String
    public let node: String
    public let other: String
    public let otherNode: String
}

nonisolated extension AgentStateQuery {
    /// The reads named by one word that the switch above does not list.
    static let inspections: [String: AgentStateQuery] = [
        "stats": .stats, "assist": .assist, "alarm": .alarm, "projectiles": .projectiles,
        "destruction": .destruction, "physics": .physics, "profile": .profile,
        "speech": .speech, "load": .load
    ]
}
