// Key bindings over the controlmap, the Mac key table, rebinding, and autosaves.

import Foundation
import OpenSkyFormatsCore
@testable import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

struct InputBindingsTests {
    @Test
    func builtInDefaultsUseVanillaKeysAndTheMacOverrides() {
        let bindings = InputBindings()
        #expect(bindings.scanCode(for: .forward) == 0x11)
        #expect(bindings.scanCode(for: .activate) == 0x12)
        #expect(bindings.scanCode(for: .sneak) == 0x2E, "C, because Control-click is a right click")
        #expect(bindings.action(forMacKey: 13, inMenu: false) == .forward, "W")
        #expect(bindings.action(forMacKey: 14, inMenu: false) == .activate, "E")
        #expect(bindings.action(forMacKey: 7, inMenu: false) == .up, "X flies up")
        #expect(bindings.action(forMacKey: 56, inMenu: false) == .run, "left Shift")
        #expect(bindings.action(forMacKey: 53, inMenu: false) == .pause, "Esc")
    }

    @Test
    func menuKeysSteerMenus() {
        let bindings = InputBindings()
        #expect(bindings.action(forMacKey: 36, inMenu: true) == .menuAccept)
        #expect(bindings.action(forMacKey: 53, inMenu: true) == .menuCancel)
        #expect(bindings.action(forMacKey: 126, inMenu: true) == .menuUp)
        #expect(bindings.action(forMacKey: 0, inMenu: true) == .menuLeft, "A")
        #expect(bindings.action(forMacKey: 15, inMenu: true) == .readyWeapon, "R is XButton")
        #expect(bindings.action(forMacKey: 3, inMenu: true) == .cameraMode, "F is YButton")
        #expect(bindings.action(forMacKey: 49, inMenu: true) == .jump, "Space")
        #expect(bindings.action(forMacKey: 35, inMenu: true) == .placeMarker, "P")
        #expect(bindings.action(forMacKey: 35, inMenu: false) == .magic, "P")
        #expect(bindings.action(forMacKey: 37, inMenu: true) == .localMap, "L")
        #expect(bindings.action(forMacKey: 38, inMenu: true) == .mapJournal, "J")
        #expect(bindings.action(forMacKey: 8, inMenu: true) == .itemZoom, "C")
        #expect(bindings.action(forMacKey: 8, inMenu: false) == .sneak, "C")
        #expect(bindings.action(forMacKey: 14, inMenu: true) == .menuAccept, "E")
        #expect(bindings.action(forMacKey: 14, inMenu: true, inMap: true) == .mapPlayerPosition)
    }

    @Test func theMapMenusPlaceMarkerKeyComesFromTheFile() throws {
        let text = """
        // Main Gameplay
        Quick Magic\t0x19\t0xff\t0xff\t1\t1\t1

        // Map Menu
        PlacePlayerMarker\t0x22\t0xff\t0xff\t0\t0\t0\t0x8
        LocalMap\t0x32\t0xff\t0x4000\t0\t0\t0\t0x8

        """
        let bindings = try InputBindings(controlMap: ControlMapFile(data: Data(text.utf8)))
        #expect(bindings.action(forMacKey: 5, inMenu: true) == .placeMarker, "G")
        #expect(bindings.action(forMacKey: 46, inMenu: true) == .localMap, "M")
        #expect(bindings.action(forMacKey: 35, inMenu: true) == nil, "P")
    }

    /// The race menu's Done key is `XButton`, which the file binds in its Item Menus context.
    @Test func theFilesXButtonFollowsTheReadyWeaponKey() throws {
        let text = """
        // Main Gameplay
        Ready Weapon\t0x13\t0xff\t0xff\t1\t1\t1
        Toggle POV\t0x21\t0xff\t0xff\t1\t1\t1

        // Menu Mode
        Accept\t!0,Activate\t!0,Activate\t0x1000\t0\t0\t0\t0x8

        // Item Menus
        XButton\t!0,Toggle POV\t!0,Toggle POV\t0x4000\t0\t0\t0\t0x8

        """
        let bindings = try InputBindings(controlMap: ControlMapFile(data: Data(text.utf8)))
        #expect(bindings.action(forMacKey: 3, inMenu: true) == .readyWeapon, "F is XButton")
        #expect(bindings.action(forMacKey: 15, inMenu: true) == nil, "R")
    }

    @Test
    func rebindSwapsInsideTheContextAndRestoreDropsUnknownKeys() {
        var bindings = InputBindings()
        #expect(bindings.rebind(.forward, to: 0x1F) == .swapped(with: .back))
        #expect(bindings.scanCode(for: .forward) == 0x1F)
        #expect(bindings.scanCode(for: .back) == 0x11)
        #expect(bindings.isRemapped(.forward))
        #expect(bindings.rebind(.forward, to: 0xFE) == .unknownKey)
        let saved = bindings.overrides.mapValues(Int.init)
        var restored = InputBindings()
        restored.restore(saved.merging(["Nope|Event": 0x11, "Main Gameplay|Jump": -1]) { $1 })
        #expect(restored == bindings)
        restored.reset()
        #expect(restored == InputBindings())
    }

    @Test
    func everyScanCodeRoundTripsThroughTheMacTable() {
        for (scan, mac) in DirectInputKeyCodes.macKeyCodes {
            #expect(DirectInputKeyCodes.scanCode(mac) == scan)
        }
    }

    @Test @MainActor
    func autosaveFollowsTheSettingsAndRotatesSlots() {
        let store = PlayerSettingsStore(persistence: nil)
        let policy = AutosavePolicy()
        store.set(.saveOnRest, to: 1)
        store.set(.saveOnWait, to: 0)
        #expect(policy.isEnabled(.rest, settings: store))
        #expect(!policy.isEnabled(.wait, settings: store))
        let old = Date(timeIntervalSince1970: 1)
        let new = Date(timeIntervalSince1970: 2)
        let next = policy.nextSlot(saved: [
            AutosavePolicy.slot(1): new,
            AutosavePolicy.slot(2): old
        ])
        #expect(next == AutosavePolicy.slot(3), "an empty slot comes first")
        let full = policy.nextSlot(saved: [
            AutosavePolicy.slot(1): new, AutosavePolicy.slot(2): old, AutosavePolicy.slot(3): new
        ])
        #expect(full == AutosavePolicy.slot(2), "then the oldest")
    }

    @Test
    func aKeyTheFileMarksFixedCannotBeRebound() throws {
        let text = "// Main Gameplay\nForward\t0x11\t0xff\t0xff\t0\t0\t0\n"
        var bindings = try InputBindings(controlMap: ControlMapFile(data: Data(text.utf8)))
        #expect(bindings.rebind(.forward, to: 0x48) == .notRemappable)
        #expect(bindings.scanCode(for: .forward) == 0x11)
        #expect(bindings.rebind(.back, to: 0x48) == .bound)
    }
}
