// The wait and rest menu: refusals, the text panel's hours, the movie's calls, and the
// rest rule's order.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsSWF
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkyRendering
import Testing

@MainActor
final class FakeSleepWaitWorld: SleepWaitWorld, MenuInputConsumer {
    var renderer: (any RendererPort)? {
        nil
    }

    var viewCamera: FreeFlyCamera? {
        nil
    }

    var uiScene = UIScene.empty
    var gameDateText: String? = "Sundas, 1:00 PM, 17th of Last Seed, 4E 201"
    var refusal: String?
    var passed: [(hours: Int, sleeping: Bool)] = []
    var steps = 0
    var ends: [(hours: Int, interrupted: Bool)] = []
    var hudLines: [String] = []

    var askedBeds: [FormID?] = []

    func restRefusal(sleeping: Bool, bed: FormID?) -> String? {
        askedBeds.append(bed)
        return refusal
    }

    func beginRest(hours: Int, sleeping: Bool) {
        passed.append((hours, sleeping))
    }

    func passRestStep() {
        steps += 1
    }

    func endRest(hoursPassed: Int, sleeping _: Bool, interrupted: Bool) {
        ends.append((hoursPassed, interrupted))
    }

    func showHUDNotification(_ text: String) {
        hudLines.append(text)
    }

    var menuInputConsumer: (any MenuInputConsumer)? {
        self
    }

    func handleMenuInput(_ event: MenuInputEvent) {}
}

@MainActor
struct SleepWaitMenuCoordinatorTests {
    @Test func aRefusalShowsItsTextAndKeepsTheMenuShut() {
        let world = FakeSleepWaitWorld()
        world.refusal = "You cannot wait in the air."
        let menu = SleepWaitMenuCoordinator(menuMode: MenuModeController(), world: world)
        #expect(!menu.open(sleeping: false))
        #expect(world.hudLines == ["You cannot wait in the air."])
        #expect(menu.lastResult == "Refused: You cannot wait in the air.")
    }

    @Test func theTextPanelChoosesHoursWithinTheSliderRange() {
        let world = FakeSleepWaitWorld()
        let menuMode = MenuModeController()
        let menu = SleepWaitMenuCoordinator(menuMode: menuMode, world: world)
        #expect(menu.open(sleeping: true))
        #expect(menuMode.topMenu == SleepWaitMenuCoordinator.identifier)
        menu.route(.move(.left))
        #expect(menu.chosenHours == 1)
        for _ in 0 ..< 30 {
            menu.route(.move(.right))
        }
        #expect(menu.chosenHours == 24)
        menu.route(.button(.accept))
        #expect(world.passed.map(\.hours) == [24])
        #expect(world.passed.map(\.sleeping) == [true])
        #expect(menu.isOpen, "the menu stays while the hours pass")
        menu.route(.button(.cancel))
        #expect(!menu.isOpen)
        #expect(menuMode.topMenu == nil)
        #expect(world.ends.map(\.interrupted) == [true])
        #expect(menu.lastResult == "Rested 0 h, interrupted")
    }

    /// An hour waits 1 s, then takes 4 frames; the slider counts down and never shows 0.
    @Test func theHoursPassOneASecond() {
        let world = FakeSleepWaitWorld()
        let menu = SleepWaitMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open(sleeping: false)
        menu.route(.move(.right))
        menu.tick(now: 0)
        menu.route(.button(.accept))
        menu.tick(now: 0.5)
        #expect(world.steps == 0)
        menu.route(.move(.right))
        #expect(menu.chosenHours == 2, "the keys rest while the hours pass")
        for frame in 0 ..< 4 {
            menu.tick(now: 1 + Double(frame) * 0.25)
        }
        #expect(world.steps == 4)
        #expect(menu.chosenHours == 1)
        menu.tick(now: 2.5)
        #expect(world.steps == 4, "the counter starts at 0 again")
        for frame in 0 ..< 4 {
            menu.tick(now: 3 + Double(frame))
        }
        #expect(world.steps == 8)
        #expect(!menu.isOpen)
        #expect(menu.chosenHours == 1)
        #expect(world.ends.map(\.hours) == [2])
        #expect(world.ends.map(\.interrupted) == [false])
        #expect(menu.lastResult == "Waited 2 h")
    }

    /// A fight a script starts during the third hour: one more step passes, and the hour
    /// counts in full.
    @Test func aStopEndsTheRestAtTheNextStep() {
        let world = FakeSleepWaitWorld()
        let menu = SleepWaitMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.stopRest()
        menu.open(sleeping: true)
        menu.tick(now: 0)
        menu.handle(.wait(hours: 8))
        for second in 1 ... 2 {
            for _ in 0 ..< 4 {
                menu.tick(now: Double(second))
            }
        }
        #expect(world.steps == 8)
        menu.stopRest()
        menu.tick(now: 2.5)
        #expect(menu.isOpen, "the step waits for its second")
        menu.tick(now: 3)
        #expect(!menu.isOpen)
        #expect(world.steps == 9)
        #expect(world.ends.map(\.hours) == [3])
        #expect(world.ends.map(\.interrupted) == [true])
    }

    @Test func aCancelDoesNotCountTheStartedHour() {
        let world = FakeSleepWaitWorld()
        let menu = SleepWaitMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open(sleeping: false)
        menu.tick(now: 0)
        menu.handle(.wait(hours: 3))
        for _ in 0 ..< 4 {
            menu.tick(now: 1)
        }
        menu.tick(now: 2)
        menu.route(.button(.cancel))
        #expect(world.steps == 5)
        #expect(world.ends.map(\.hours) == [1])
        #expect(world.ends.map(\.interrupted) == [true])
    }

    @Test func theMovieCallsWaitAndCancel() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let events = MenuMovieEventLog<SleepWaitMovieEvent>()
        SleepWaitMenuMovieBridge.prepare(runtime: runtime) { events.append($0) }
        runtime.callHost("OK", arguments: [.number(5)])
        runtime.callHost("Cancel", arguments: [])
        #expect(events.events == [.wait(hours: 5), .cancel])
    }

    @Test func thePassedHourMovesTheMovieSlider() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let clip = SWFDisplayObject(content: .clip(nil))
        clip.name = "SleepWaitMenu_mc"
        runtime.root.addChild(clip, atDepth: 1)
        let log = MenuMovieCallLog(runtime: runtime, names: ["modifySliderValue"], on: clip)
        SleepWaitMenuMovieBridge.moveSlider(by: -1, runtime: runtime)
        #expect(log.arguments(of: "modifySliderValue") == [.integer(-1)])
    }

    @Test func aBedOpensTheRestMenuAndNamesItselfToTheRefusalCheck() {
        let world = FakeSleepWaitWorld()
        let menu = SleepWaitMenuCoordinator(menuMode: MenuModeController(), world: world)
        #expect(menu.open(sleeping: true, bed: FormID(0x0001_2345)))
        #expect(menu.isSleeping)
        #expect(world.askedBeds == [FormID(0x0001_2345)])
    }

    @Test func anOutOfRangeHourIsClamped() {
        let world = FakeSleepWaitWorld()
        let menu = SleepWaitMenuCoordinator(menuMode: MenuModeController(), world: world)
        menu.open(sleeping: false)
        menu.handle(.wait(hours: 99))
        #expect(world.passed.map(\.hours) == [24])
    }

    @Test func enemiesComeBeforeTheOtherReasons() {
        var context = RestContext()
        context.inAir = true
        context.hostilesNear = true
        #expect(RestRule.refusal(context) == .hostileActorsNear)
        #expect(RestRefusal.inAir.settingEditorID(sleeping: false) == "sNoWaitInAir")
        #expect(RestRefusal.alarm.settingEditorID(sleeping: true) == "sNoSleepWhileAlarm")
        #expect(RestRule.refusal(RestContext()) == nil)
    }

    @Test func chargenWaitingLockComesFirst() {
        var context = RestContext()
        context.hostilesNear = true
        context.waitingDisabled = true
        #expect(RestRule.refusal(context) == .disabled)
        #expect(RestRefusal.disabled.settingEditorID(sleeping: false) == "sNoWaitDefault")
        #expect(RestRefusal.disabled.settingEditorID(sleeping: true) == "sNoSleepDefault")
    }

    /// The Can't Wait flag refuses both menus with their own texts.
    @Test func aCantWaitCellRefusesBeforeEnemies() {
        var context = RestContext()
        context.hostilesNear = true
        context.cellForbidsWaiting = true
        #expect(RestRule.refusal(context) == .cell)
        #expect(RestRefusal.cell.settingEditorID(sleeping: false) == "sNoWaitInCell")
        #expect(RestRefusal.cell.settingEditorID(sleeping: true) == "sNoSleepInCell")
    }
}

struct RestStepTests {
    @Test func anHourTakesFourStepsAfterItsSecond() {
        var countdown = RestCountdown(hours: 1)
        let ticks = [0.5, 0.5, 0, 0, 0, 5].map { countdown.advance($0) }
        #expect(ticks == [
            .waiting, .step(endsHour: false), .step(endsHour: false), .step(endsHour: false),
            .step(endsHour: true), .waiting
        ])
        #expect(countdown.hoursLeft == 0)
    }

    @Test func anOwnedBedAndTrespassRefuseAfterTheAlarm() {
        var context = RestContext()
        context.bedOwnedByOther = true
        #expect(RestRule.refusal(context) == .ownedBed)
        #expect(RestRefusal.ownedBed.settingEditorID(sleeping: true) == "sNoSleepInOwnedBed")
        context.bedInUse = true
        #expect(RestRule.refusal(context) == .bedInUse)
        #expect(RestRefusal.bedInUse.settingEditorID(sleeping: true) == "sObjectInUse")
        context.takingHealthDamage = true
        #expect(RestRule.refusal(context) == .takingHealthDamage)
        context.trespassing = true
        #expect(RestRule.refusal(context) == .trespass)
        #expect(RestRefusal.trespass.settingEditorID(sleeping: false) == "sNoWaitTrespass")
        context.warnedToLeave = true
        #expect(RestRule.refusal(context) == .warnedToLeave)
        #expect(RestRefusal.warnedToLeave.settingEditorID(sleeping: true) == "sNoSleepWarnToLeave")
        context.alarmed = true
        #expect(RestRule.refusal(context) == .alarm)
    }
}
