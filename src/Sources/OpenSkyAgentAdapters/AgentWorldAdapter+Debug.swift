// `openskycli game debug ...`: console-style changes to the running game. Each
// answers with the value as stored afterwards, so a script can check it.

import Foundation
import OpenSkyActorsInterface
public import OpenSkyAgentControl
import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyLoading
import OpenSkyMenusInterface
import OpenSkyObjectAnimation
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyRendering
import OpenSkyRuntimeState
public import OpenSkySaveInterface
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWeather
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

extension AgentWorldAdapter {
    public func perform(_ command: AgentDebugCommand) throws(AgentFailure) -> AgentHandling {
        try DebugCommands(owner: self).perform(command)
    }

    /// The changes a script or a console line makes: a quest stage or a world change.
    private func scriptedChange(_ command: AgentDebugCommand) throws(AgentFailure) -> AgentJSON {
        switch command {
        case let .setQuestStage(quest, stage): try events.setQuestStage(quest, stage: stage)
        case let .world(change): try changes.perform(change)
        default: throw AgentFailure(.invalidArgument, "not a scripted change")
        }
    }

    private func moveJob(_ command: AgentDebugCommand) throws(AgentFailure) -> AgentTeleportJob {
        switch command {
        case let .teleport(target): try AgentTeleportJob(hub: hub, target: target)
        case let .view(target): try view.viewJob(target)
        default: throw AgentFailure(.invalidArgument, "not a move")
        }
    }

    private func menuDebug(_ command: AgentDebugCommand) throws(AgentFailure) -> AgentJSON {
        switch command {
        case let .raceMenu(limited): try menuReadout.openRaceMenu(limited: limited)
        case let .book(item): try menuReadout.openBook(items.itemFormID(item), editorID: item)
        case let .skillsMenu(sky, levels): try menuReadout.openSkillsMenu(sky: sky, levels: levels)
        case let .gamepad(count, press): try screens.driveGamepad(count: count, press: press)
        case let .fastTravel(marker): try screens.fastTravel(to: marker)
        case let .newGame(request): try startNewGame(request)
        default: throw AgentFailure(.invalidArgument, "not a menu debug command")
        }
    }

    private func startNewGame(_ request: AgentNewGameRequest) throws(AgentFailure) -> AgentJSON {
        if game.titleMenu.isOpen {
            game.titleMenu.close()
        }
        try game.menuWorld.startNewGame(request)
        return request.json
    }

    private func actorDebug(_ command: AgentDebugCommand) throws(AgentFailure) -> AgentJSON {
        switch command {
        case let .kill(reference): try items.kill(reference)
        case let .resurrect(reference): try items.resurrect(reference)
        case let .decapitate(reference): try actors.decapitate(reference)
        case let .flight(reference, order, target):
            try motion.orderFlight(reference, order: order, target: target)
        case let .drunk(reference, drunk): try actors.setDrunk(reference, drunk: drunk)
        case .paired, .avoidance: try behaviour.debug(command)
        case let .perk(editorID, owned): try actors.setPlayerPerk(editorID, owned: owned)
        case let .beastForm(name): try actors.forceBeastForm(name)
        case let .eyes(reference, textureSet): try actors.setEyes(reference, textureSet: textureSet)
        case let .link(link, linked): try actors.setRagdollLink(link, linked: linked)
        case .knock, .knockdown, .translate, .angle, .seatedLook, .camera: try motionDebug(command)
        default: throw AgentFailure(.invalidArgument, "not an actor debug command")
        }
    }

    /// The commands that push an actor or move a reference.
    private func motionDebug(_ command: AgentDebugCommand) throws(AgentFailure) -> AgentJSON {
        if let moved = try objects.scriptedMove(command) {
            return moved
        }
        return try motion.knockDebug(command)
    }

    private func done(_ value: AgentJSON) -> AgentHandling {
        .done(.success(value))
    }
}

extension AgentWorldAdapter {
    public func teleportJob(to target: AgentTeleportTarget) throws(AgentFailure)
        -> AgentTeleportJob
    {
        try AgentTeleportJob(hub: hub, target: target)
    }

    public func teleportJob(to place: SavePlayerPlace) throws(AgentFailure) -> AgentTeleportJob {
        try AgentTeleportJob(hub: hub, place: place, arrival: .save)
    }

    public func moveJob(
        to place: SavePlayerPlace, isShort: Bool
    ) throws(AgentFailure) -> AgentTeleportJob {
        try AgentTeleportJob(hub: hub, place: place, arrival: .script(isShort: isShort))
    }
}

extension AgentWorldAdapter {
    /// Runs the agent's debug commands.
    struct DebugCommands {
        let owner: AgentWorldAdapter

        func perform(_ command: AgentDebugCommand) throws(AgentFailure) -> AgentHandling {
            switch command {
            case .teleport, .view:
                return try .waiting(owner.moveJob(command).wait)
            case let .setTime(hour):
                owner.game.runtimeState.setGameClockHour(hour)
                return owner
                    .done(["hour": .init(owner.game.runtimeState.runtimeStateClock.hourOfDay)])
            case let .weather(editorID):
                return try owner.done(owner.render.forceWeather(editorID))
            case .setActorValue, .modActorValue, .addItem, .removeItem:
                return try owner.done(owner.items.changeActor(command))
            case .setQuestStage, .world:
                return try owner.done(owner.scriptedChange(command))
            case .kill, .resurrect, .decapitate, .flight, .drunk, .seatedLook, .camera, .avoidance,
                 .knock, .knockdown, .perk, .beastForm, .eyes, .link, .paired, .translate, .angle:
                return try owner.done(owner.actorDebug(command))
            case .overlay, .channel, .shadows, .fade, .cartMode, .playBink, .skipBink, .titles,
                 .loadScreen, .sound, .settings:
                return try owner.done(owner.render.renderDebug(command))
            case .raceMenu, .book, .skillsMenu, .gamepad, .fastTravel, .newGame:
                return try owner.done(owner.menuDebug(command))
            case let .benchmark(request):
                return try owner.view.benchmark(request)
            case let .profile(on, out):
                return try owner.done(owner.frameProfile.perform(on: on, out: out))
            case .favor, .teammate, .relationship, .subGraphEvent, .subGraphVariable:
                return try owner.done(owner.objects.objectDebug(command))
            case .sit, .stand, .passTime:
                return try owner.done(owner.behaviour.performFurniture(command))
            }
        }
    }
}
