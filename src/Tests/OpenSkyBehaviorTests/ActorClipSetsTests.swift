// Which clip sets an actor keeps loaded, and what waits for them
// (docs/skyrim/animation/clip-loading.md#when-an-actor-holds-them).

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyGameData
import simd
import Testing

/// Gives out holds that load when the test says so, and knows which are still held.
nonisolated private final class SetClipSource: BehaviorClipSource {
    private struct Weak {
        weak var hold: BehaviorClipHold?
    }

    private var given: [String: Weak] = [:]
    private(set) var priorities: [String: AssetLoadPriority] = [:]
    var loaded: Set<String>

    init(loaded: Set<String>) {
        self.loaded = loaded
    }

    func arrive(_ name: String) {
        loaded.insert(name)
        given[name]?.hold?.state = .loaded(BehaviorStaticClip(samples: []))
    }

    func isHeld(_ name: String) -> Bool {
        given[name]?.hold != nil
    }

    func clip(named _: String?, bindingIndex _: Int) -> (any BehaviorClip)? {
        BehaviorStaticClip(samples: [])
    }

    func hold(
        named name: String?, bindingIndex _: Int, priority: AssetLoadPriority
    ) -> BehaviorClipHold {
        let name = name ?? ""
        priorities[name] = priority
        if let hold = given[name]?.hold {
            return hold
        }
        let hold = BehaviorClipHold(
            loaded.contains(name) ? .loaded(BehaviorStaticClip(samples: [])) : .loading
        )
        given[name] = Weak(hold: hold)
        return hold
    }
}

struct ActorClipSetsTests {
    private static let step: Float = 0.1
    private static let folder = "meshes\\actors\\a\\animations\\"

    private static func set(
        _ name: String, on event: String?, right: Int? = nil
    ) -> AnimationSet {
        AnimationSet(
            name: name, triggers: event.map { [$0] } ?? [],
            conditions: right.map {
                [AnimationSetCondition(variable: "iRightHandType", minimum: $0, maximum: $0)]
            } ?? [],
            attacks: [], files: [AnimationSetFile(path: folder + name + ".hkx")]
        )
    }

    private static let project = ProjectClipSets(
        sets: [
            set("base", on: nil), set("fists", on: "WeapEquip", right: 0),
            set("sword", on: "weapequip", right: 1), set("magic", on: "Magic_Equip", right: 9),
            set("lute", on: "IdleLute"), set("chair", on: "IdleChair"),
            set("spare", on: "IdleLute")
        ],
        clipPaths: ["base", "fists", "sword", "magic", "lute", "chair", "spare"]
            .map { "Meshes\\Actors\\A\\Animations\\" + $0 + ".hkx" }
    )

    private let source: SetClipSource
    private let graph: BehaviorGraphInstance
    private let sets: ActorClipSets

    init() {
        self.init(loaded: ["base.hkx", "fists.hkx"])
    }

    private init(loaded: Set<String>, isAnimationDriven: Bool = false) {
        source = SetClipSource(loaded: loaded)
        var table = BehaviorObjectTable()
        let clip = table.add(BehaviorFixture.clipGenerator("stand", animationName: "stand"), at: 16)
        graph = BehaviorFixture.instance(
            root: clip, table: table,
            data: BehaviorFixture.graphData(
                variables: [
                    BehaviorVariableSpec("iRightHandType", .int32, 0),
                    BehaviorVariableSpec("iLeftHandType", .int32, 0),
                    BehaviorVariableSpec("iRightHandEquipped", .int32, 0),
                    BehaviorVariableSpec(
                        "bAnimationDriven", .bool, isAnimationDriven ? 1 : 0
                    )
                ],
                events: ["WeapEquip", "Other"]
            ),
            clips: source
        )
        sets = ActorClipSets(project: Self.project, source: source)
        graph.clipSets = sets
    }

    /// The page's order: an instant entry, the player's weapon, an NPC's, the player's idles,
    /// an NPC's, and last the base set of an actor behind a loaded save, which waits for none.
    @Test func theSetsLoadInTheOrderOfTheGame() {
        let test = Self(loaded: [])
        #expect(test.source.priorities["base.hkx"] == .background)
        test.graph.update(deltaTime: Self.step)
        _ = test.sets.prepareIdle("IdleLute", in: test.graph)
        _ = test.sets.prepareIdle("IdleChair", isInstantEntry: true, in: test.graph)
        let player = Self(loaded: [])
        player.graph.clipSets = ActorClipSets(
            project: Self.project, source: player.source, isPlayer: true, waits: false
        )
        #expect(!player.graph.update(deltaTime: Self.step).bones.isEmpty, "it does not wait")
        _ = player.graph.clipSets?.prepareIdle("IdleLute", in: player.graph)
        let order = [
            test.source.priorities["chair.hkx"], player.source.priorities["fists.hkx"],
            test.source.priorities["fists.hkx"], player.source.priorities["lute.hkx"],
            test.source.priorities["lute.hkx"], player.source.priorities["base.hkx"]
        ].map { $0?.order ?? -1 }
        #expect(order == Array(2 ..< 8))
    }

    private var rightHand: Int? {
        graph.variable(named: "iRightHandType")?.intValue
    }

    private func take(_ rightHand: Int32) {
        graph.setVariable(.int(rightHand), named: "iRightHandType")
    }

    @Test func anActorStartsWhenItsBaseAndWeaponSetsAreLoaded() {
        let test = Self(loaded: [])
        #expect(test.graph.update(deltaTime: Self.step).bones.isEmpty)
        #expect(test.sets.names == ["base": "base", "weapon": "fists"])
        #expect(!test.sets.isBaseReady)
        test.source.arrive("base.hkx")
        #expect(test.sets.isBaseReady)
        #expect(test.graph.update(deltaTime: Self.step).bones.isEmpty, "the weapon set loads")
        test.source.arrive("fists.hkx")
        #expect(!test.graph.update(deltaTime: Self.step).bones.isEmpty)
    }

    @Test func aWeaponChangeWaitsForItsSet() {
        graph.update(deltaTime: Self.step)
        take(1)
        #expect(graph.raiseEvent(named: "WeapEquip"))
        graph.raiseEvent(named: "Other")
        graph.update(deltaTime: Self.step)
        graph.update(deltaTime: Self.step)
        #expect(rightHand == 0, "the old stance stays")
        #expect(sets.isWaitingForWeapon)
        #expect(sets.names["nextWeapon"] == "sword")
        #expect(graph.handledEvent(named: "WeapEquip") == nil, "the equip event waits")
        #expect(graph.handledEvent(named: "Other") != nil, "another event does not")
        source.arrive("sword.hkx")
        graph.update(deltaTime: Self.step)
        graph.update(deltaTime: Self.step)
        #expect(rightHand == 1)
        #expect(sets.names == ["base": "base", "weapon": "sword"])
        #expect(graph.handledEvent(named: "WeapEquip") != nil)
        #expect(!source.isHeld("fists.hkx"), "the weapon was away")
    }

    @Test func aChangeWithTheWeaponOutKeepsTheOldSetForHalfASecond() {
        graph.setVariable(.int(1), named: "iRightHandEquipped")
        graph.update(deltaTime: Self.step)
        source.arrive("sword.hkx")
        take(1)
        graph.update(deltaTime: Self.step)
        #expect(rightHand == 1)
        graph.update(deltaTime: 0.4)
        #expect(source.isHeld("fists.hkx"))
        graph.update(deltaTime: 0.2)
        #expect(!source.isHeld("fists.hkx"))
    }

    @Test func handsThatChangeBackCancelTheRequest() {
        graph.update(deltaTime: Self.step)
        take(1)
        graph.update(deltaTime: Self.step)
        #expect(source.isHeld("sword.hkx"))
        take(0)
        graph.update(deltaTime: Self.step)
        #expect(!sets.isWaitingForWeapon)
        #expect(!source.isHeld("sword.hkx"))
        #expect(sets.names["weapon"] == "fists")
    }

    @Test func handsWithoutASetChangeAtOnce() {
        graph.update(deltaTime: Self.step)
        take(7)
        graph.update(deltaTime: Self.step)
        #expect(rightHand == 7)
        #expect(sets.names["weapon"] == nil)
    }

    @Test func aSpellSetIsFoundByItsOwnEvent() {
        graph.update(deltaTime: Self.step)
        source.arrive("magic.hkx")
        take(9)
        graph.update(deltaTime: Self.step)
        #expect(sets.names["weapon"] == "magic")
    }

    /// The player's other graph waits too, with its own files.
    @Test func aWeaponChangeWaitsForTheOtherGraph() {
        let other = Self(loaded: ["base.hkx", "fists.hkx"])
        (sets.companion, other.sets.companion) = (other.sets, sets)
        let all = [self, other]
        all.forEach { $0.graph.update(deltaTime: Self.step) }
        all.forEach { $0.take(1) }
        source.arrive("sword.hkx")
        all.forEach { $0.sets.requestWeapon(for: $0.graph) }
        all.forEach { $0.graph.update(deltaTime: Self.step) }
        #expect(all.map(\.rightHand) == [0, 0])
        other.source.arrive("sword.hkx")
        all.forEach { $0.graph.update(deltaTime: Self.step) }
        #expect(all.map(\.rightHand) == [1, 1])
    }

    @Test func anIdleWaitsForItsSetAndKeepsItASecond() {
        #expect(!sets.prepareIdle("idlelute", in: graph))
        #expect(sets.names["idle"] == "lute", "the first set of the event wins")
        source.arrive("lute.hkx")
        #expect(sets.prepareIdle("IdleLute", in: graph))
        #expect(sets.prepareIdle("IdleWithoutSet", in: graph))
        sets.idleStopped(isInstant: false, in: graph)
        graph.update(deltaTime: 0.9)
        #expect(source.isHeld("lute.hkx"))
        graph.update(deltaTime: 0.2)
        #expect(!source.isHeld("lute.hkx"))
    }

    @Test func anInstantStopKeepsTheSetUntilTheActorMoves() {
        source.arrive("lute.hkx")
        #expect(sets.prepareIdle("IdleLute", in: graph))
        sets.idleStopped(isInstant: true, in: graph)
        for _ in 0 ..< 3 {
            graph.update(deltaTime: 1)
        }
        #expect(source.isHeld("lute.hkx"))
        graph.characterContext.worldRotation = simd_quatf(angle: 0.1, axis: SIMD3(0, 0, 1))
        graph.update(deltaTime: 1)
        #expect(source.isHeld("lute.hkx"), "the second starts now")
        graph.update(deltaTime: 1)
        #expect(!source.isHeld("lute.hkx"))
    }

    /// The walk to a seat asks for the entry's set, which the entry then takes over.
    @Test func aSetAskedForAheadBecomesTheSetOfTheIdle() {
        #expect(sets.prepareAhead("IdleChair", for: .furniture, in: graph) == .loading)
        #expect(sets.names["furniture"] == "chair")
        source.arrive("chair.hkx")
        #expect(sets.prepareAhead("idlechair", for: .furniture, in: graph) == .ready)
        #expect(sets.prepareAhead("Other", for: .turn, in: graph) == .noSet)
        #expect(sets.prepareIdle("IdleChair", in: graph))
        #expect(sets.names["furniture"] == nil)
        #expect(sets.names["idle"] == "chair")
        sets.prepareAhead("IdleLute", for: .furniture, in: graph)
        sets.cancelAhead(.furniture)
        #expect(!source.isHeld("lute.hkx"))
    }
}
