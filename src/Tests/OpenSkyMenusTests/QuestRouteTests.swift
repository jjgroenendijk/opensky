import Foundation
import OpenSkyFormatsESM
import OpenSkyInventoryInterface
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyWorldInterface
import Testing

/// A player in a house, a target in a cave, and Tamriel between them.
struct QuestRouteTests {
    private static let house = PlacedSpace.interior(FormID(0x1000))
    private static let cave = PlacedSpace.interior(FormID(0x2000))
    private static let tamriel = PlacedSpace.world("Tamriel")

    private static func key(_ id: UInt32) -> ReferenceKey {
        .plugin(name: "skyrim.esm", objectID: id)
    }

    private static func door(
        _ id: UInt32, in space: PlacedSpace, at x: Float, to other: UInt32,
        minimalUse: Bool = false
    ) -> QuestRouteDoor {
        QuestRouteDoor(
            key: key(id), place: QuestRoutePoint(space: space, position: [x, 0, 0]),
            destination: key(other), isMinimalUse: minimalUse
        )
    }

    /// House door 1 leads out to 2; Tamriel door 3 leads into the cave at 4.
    private static let doors = [
        door(1, in: house, at: 100, to: 2), door(2, in: tamriel, at: 0, to: 1),
        door(3, in: tamriel, at: 5000, to: 4), door(4, in: cave, at: 0, to: 3)
    ]

    private static let start = QuestRoutePoint(space: house, position: .zero)
    private static let goal = QuestRoutePoint(space: cave, position: [300, 0, 0])

    private static func plan(
        _ doors: [QuestRouteDoor] = doors, ignoresLocks: Bool = false,
        state: (ReferenceKey) -> QuestRouteDoorState = { _ in open }
    ) -> QuestRoute {
        QuestRoute(
            start: start.space,
            legs: QuestRouteDoors(doors).legs(
                from: start, to: goal, ignoresLocks: ignoresLocks, state: state
            ),
            topParent: { $0 }
        )
    }

    /// The compass points at a house door; the world map shows the cave door in Tamriel,
    /// where the route leaves its last exterior space.
    private static func marker(_ id: UInt32, at x: Float) -> QuestRoute {
        .door(key(id), position: [x, 0, 0], mapPosition: [5000, 0, 0])
    }

    private static let open = QuestRouteDoorState(isEnabled: true, mayPass: true)
    private static let locked = QuestRouteDoorState(isEnabled: true, mayPass: false)

    @Test
    func aTargetInThePlayersSpaceIsDirect() {
        let legs = QuestRouteDoors(Self.doors).legs(
            from: Self.start, to: QuestRoutePoint(space: Self.house, position: .one),
            ignoresLocks: false
        ) { _ in Self.open }
        #expect(legs?.isEmpty == true)
        #expect(QuestRoute(start: Self.house, legs: legs) { $0 } == .direct)
    }

    @Test
    func theMarkerStandsOnTheFirstDoorOfTheRoute() {
        #expect(Self.plan() == Self.marker(1, at: 100))
    }

    @Test
    func aDisabledDoorBreaksTheRoute() {
        let route = Self.plan { key in
            key == Self.key(3) ? QuestRouteDoorState(isEnabled: false, mayPass: false) : Self.open
        }
        #expect(route == .unreachable)
    }

    /// A second house door leads out far away. The near door is locked: without the
    /// ignore-locks bit the far door wins, with it the near door does.
    @Test
    func aLockedDoorCostsMoreUnlessTheTargetIgnoresLocks() {
        let doors = Self.doors + [
            Self.door(5, in: Self.house, at: -100, to: 6),
            Self.door(6, in: Self.tamriel, at: 20000, to: 5)
        ]
        let state: (ReferenceKey) -> QuestRouteDoorState = { key in
            key == Self.key(1) ? Self.locked : Self.open
        }
        #expect(Self.plan(doors, state: state) == Self.marker(5, at: -100))
        #expect(
            Self.plan(doors, ignoresLocks: true, state: state)
                == Self.marker(1, at: 100)
        )
    }

    @Test
    func aLockedDoorStillLeadsWhenNoOtherRouteExists() {
        let route = Self.plan { key in key == Self.key(1) ? Self.locked : Self.open }
        #expect(route == Self.marker(1, at: 100))
    }

    @Test
    func aMinimalUseDoorCostsMoreEvenWhenLocksAreIgnored() {
        let doors = [
            Self.door(1, in: Self.house, at: 100, to: 2, minimalUse: true),
            Self.door(5, in: Self.house, at: -100, to: 6)
        ] + Self.doors.dropFirst() + [Self.door(6, in: Self.tamriel, at: 20000, to: 5)]
        #expect(Self.plan(doors, ignoresLocks: true) == Self.marker(5, at: -100))
        #expect(QuestRoute.cost(of: doors[0], state: Self.locked, ignoresLocks: false) == 819_200)
    }

    @Test
    func aDoorWithoutItsPartnerLeadsNowhere() {
        #expect(Self.plan(Array(Self.doors.dropLast())) == .unreachable)
    }

    @Test
    func thePlayerMayPassOnlyWhatTheyCanOpen() {
        func state(
            _ lock: ReferenceLockState?, enabled: Bool = true, inaccessible: Bool = false,
            items: Set<FormID> = []
        ) -> Bool {
            QuestRouteDoorState(
                isEnabled: enabled, isInaccessible: inaccessible, lock: lock
            ) { item in
                switch item {
                case let .key(key): items.contains(key)
                case .lockpick: items.contains(FormID(0xA))
                }
            }.mayPass
        }
        let keyLock = ReferenceLockState(isLocked: true, level: 255, key: FormID(0x50))
        let pickable = ReferenceLockState(isLocked: true, level: 50, key: nil)
        #expect(state(nil))
        #expect(state(ReferenceLockState(isLocked: false, level: 255, key: nil)))
        #expect(!state(nil, enabled: false))
        #expect(!state(nil, inaccessible: true))
        #expect(!state(keyLock))
        #expect(state(keyLock, items: [FormID(0x50)]))
        #expect(!state(keyLock, items: [FormID(0xA)]))
        #expect(!state(pickable))
        #expect(state(pickable, items: [FormID(0xA)]))
    }

    /// A locked door of the player's own house needs no key; a disabled one stays shut.
    @Test
    func anOwnedDoorIsPassableWithoutItsKey() {
        let keyLock = ReferenceLockState(isLocked: true, level: 255, key: FormID(0x50))
        let owned = QuestRouteDoorState(
            isEnabled: true, isInaccessible: false, isOwnedByPlayer: true, lock: keyLock
        ) { _ in false }
        let disabled = QuestRouteDoorState(
            isEnabled: false, isInaccessible: false, isOwnedByPlayer: true, lock: keyLock
        ) { _ in false }
        #expect(owned.mayPass)
        #expect(!disabled.mayPass)
    }

    @Test
    func aLeveledLockRisesWithThePlayerUpTo99() {
        #expect(QuestRouteDoorState.lockLevel(50, isLeveled: true, playerLevel: 10) == 65)
        #expect(QuestRouteDoorState.lockLevel(75, isLeveled: true, playerLevel: 30) == 99)
        #expect(QuestRouteDoorState.lockLevel(255, isLeveled: true, playerLevel: 30) == 255)
        #expect(QuestRouteDoorState.lockLevel(50, isLeveled: false, playerLevel: 30) == 50)
    }

    /// Tamriel and Solstheim have no common top parent; Whiterun's city has Tamriel's.
    @Test
    func aRouteBetweenTwoTopWorldspacesShowsNoMarker() {
        let parents = ["WhiterunWorld": "Tamriel"]
        let top: (String) -> String = { parents[$0] ?? $0 }
        let leg = { (into: String) in
            QuestRouteLeg(door: Self.key(1), position: .zero, into: .world(into))
        }
        #expect(QuestRoute(start: Self.tamriel, legs: [leg("DLC2SolstheimWorld")], topParent: top)
            == .unreachable)
        #expect(QuestRoute(start: Self.tamriel, legs: [leg("WhiterunWorld")], topParent: top)
            == .door(Self.key(1), position: .zero, mapPosition: nil))
        #expect(QuestRoute(start: Self.house, legs: [
            QuestRouteLeg(door: Self.key(1), position: .one, into: Self.cave)
        ], topParent: top) == .door(Self.key(1), position: .one, mapPosition: nil))
    }
}
