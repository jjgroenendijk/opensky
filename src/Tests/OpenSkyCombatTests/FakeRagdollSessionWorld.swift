// A `RagdollSessionWorld` built from plain values, for `RagdollCoordinatorTests`.

@testable import OpenSkyCombat
import OpenSkyCombatInterface
@testable import OpenSkyFormatsAnimation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

@MainActor
final class FakeRagdollSessionWorld: RagdollSessionWorld {
    var attachments: [ResolvedAttachment] = []
    static let skeleton = HKASkeleton(
        name: "rig",
        bones: ["Bone0", "Bone1", "Bone2"].map { HKABone(name: $0, lockTranslation: false) },
        parentIndices: [-1, 0, 1],
        referencePose: Array(
            repeating: HKABonePose(translation: .zero, rotation: .identityRotation, scale: .one),
            count: 3
        )
    )

    static let cell = CellSceneLocation.interior(FormID(0x20))

    var ragdollResidents: [RagdollResident] = []
    /// Whether the player body has a pose, as it does in walk and third person.
    var playerHasBody = false
    var ashPiles: Set<ReferenceKey> = []
    var residentRagdollCells: Set<CellSceneLocation> = [FakeRagdollSessionWorld.cell]
    var zeroHealth: Set<ReferenceKey> = []
    var skeletonMeshPath = "meshes\\actors\\character\\character assets\\skeleton.nif"
    var scale: Float = 1
    var declaredPlayerEvents: Set<String> = []
    var playerGraphRestarts = 0
    var selectedRagdollActor: ReferenceKey?
    var playerFeetPosition: SIMD3<Float>? = .zero
    var acceptsCorpseSearch = true
    private(set) var searchedCorpses: [ReferenceKey] = []
    struct LootSound: Hashable {
        let key: ReferenceKey
        let closing: Bool
    }

    private(set) var lootSounds: [LootSound] = []
    var ragdollStepWorld = DynamicStepWorld()
    /// Whether a death's weapon drop finds a weapon in the hand.
    var dropsWeapon = false
    /// The animated pose by bone name every resident reports.
    var animatedBones: [String: float4x4] = [:]
    var severable: String?
    var hidesGore = false
    var keptCorpses: Set<ReferenceKey> = []
    private(set) var removedCorpses: [ReferenceKey] = []
    /// Each cut whose blood played.
    private(set) var decapitations: [ReferenceKey] = []
    var pairedKillers: [ReferenceKey: ReferenceKey] = [:]
    var onFurniture: Set<ReferenceKey> = []
    var paralysed: Set<ReferenceKey> = []
    var grabbed: Set<ReferenceKey> = []
    /// The pose of one actor, in place of `animatedBones`.
    var bonesByActor: [ReferenceKey: [String: float4x4]] = [:]

    /// The direction a dying actor moved in.
    var dyingDirection = SIMD3<Float>(0, 1, 0)
    private(set) var haltedActors: [ReferenceKey] = []

    func haltDying(_ key: ReferenceKey) -> SIMD3<Float> {
        haltedActors.append(key)
        return dyingDirection
    }

    /// Actors that kneel at zero health instead of dying.
    var essentials: Set<ReferenceKey> = []
    /// The health of the actors the bleedout rules read; the others have none.
    var bleedoutHealths: [ReferenceKey: BleedoutHealth] = [:]
    var playersFoes: Set<ReferenceKey> = []
    var heldInBleedout: Set<ReferenceKey> = []
    var helpless: Set<ReferenceKey> = []
    /// Points a second an actor that is down regains, in place of the share.
    var refillPerSecond: Float = 0
    var placedDeaths: [ReferenceKey: PlacedDeath] = [:]

    /// What each question for a corpse's get-up answers; the last answer repeats.
    var riseStarts: [CorpseRiseStart] = [.unavailable]
    private(set) var riseQuestions: [ReferenceKey] = []

    func startCorpseRise(
        _ key: ReferenceKey, feet _: SIMD3<Float>, yaw _: Float?
    ) -> CorpseRiseStart {
        riseQuestions.append(key)
        return riseStarts.count > 1 ? riseStarts.removeFirst() : riseStarts[0]
    }

    func placedDeath(of key: ReferenceKey) -> PlacedDeath? {
        placedDeaths[key]
    }

    func bleedoutHealth(of key: ReferenceKey) -> BleedoutHealth? {
        bleedoutHealths[key]
    }

    func timesBleedout(of key: ReferenceKey) -> Bool {
        playersFoes.contains(key)
    }

    func canBleedOutPlainly(_ key: ReferenceKey) -> Bool {
        !essentials.contains(key) && !onFurniture.contains(key)
    }

    func blocksBleedoutRecovery(of key: ReferenceKey) -> Bool {
        heldInBleedout.contains(key)
    }

    func raiseHealth(by points: Float, of key: ReferenceKey) {
        guard points > 0 else { return }
        bleedoutHealths[key]?.current += points
    }

    func refillInBleedout(share _: Float, seconds: Float, of key: ReferenceKey) {
        raiseHealth(by: refillPerSecond * seconds, of: key)
    }

    func zeroHealthOutcome(of key: ReferenceKey, killer _: ReferenceKey?) -> ZeroHealthOutcome {
        guard !held.contains(key) else { return .held }
        guard essentials.contains(key) else { return .dies }
        return helpless.contains(key) ? .spared : .bleedsOut
    }

    private(set) var unhorsed: [ReferenceKey] = []

    func leaveMount(_ key: ReferenceKey) {
        unhorsed.append(key)
    }

    func hasZeroHealth(_ key: ReferenceKey) -> Bool {
        zeroHealth.contains(key) || bleedoutHealths[key].map { $0.current <= 0 } == true
    }

    /// Every resident has a pose; its reference is its object ID.
    func ragdollPose(of key: ReferenceKey) -> RagdollActorPose? {
        guard hasPose(key) else { return nil }
        return RagdollActorPose(
            reference: Self.reference(of: key),
            cell: Self.cell,
            scale: scale,
            actorToWorld: matrix_identity_float4x4,
            skeletonMeshPath: skeletonMeshPath,
            skeleton: Self.skeleton,
            animatedBoneMatrices: (0 ..< 3).map {
                MatrixMath.translation(SIMD3(Float($0) * 24, 0, 120))
            },
            attachments: attachments
        )
    }

    func animatedPose(of key: ReferenceKey) -> [String: float4x4]? {
        hasPose(key) ? bonesByActor[key] ?? animatedBones : nil
    }

    private func hasPose(_ key: ReferenceKey) -> Bool {
        (key == .player && playerHasBody) || ragdollResidents.contains { $0.key == key }
    }

    func raisePlayerGraphEvent(_ name: String) -> Bool {
        declaredPlayerEvents.contains(name)
    }

    /// The events the graph of every NPC takes. Empty means that none runs.
    var declaredActorEvents: Set<String> = []
    /// Whether a graph that took a death event still plays it.
    var carriesFalls = true
    var actorControls = RagdollGraphControls()
    /// The event the death actions pick.
    var deathEvent: String? = RagdollGraphNames.deathAnim
    private(set) var actions: [String] = []

    func raiseActorGraphEvent(_ name: String, on _: ReferenceKey) -> Bool {
        declaredActorEvents.contains(name)
    }

    func actionEvent(_ action: String, for _: ReferenceKey) -> String? {
        actions.append(action)
        return deathEvent
    }

    func carriesFall(of _: ReferenceKey, after _: String) -> Bool {
        carriesFalls
    }

    func ragdollControls(of _: ReferenceKey) -> RagdollGraphControls {
        actorControls
    }

    func restartPlayerGraph() {
        playerGraphRestarts += 1
    }

    /// The actors whose death is held.
    var held: Set<ReferenceKey> = []
    private(set) var killers: [ReferenceKey?] = []
    private(set) var finishedDeaths: [ReferenceKey] = []

    func beginDying(_: ReferenceKey, killer: ReferenceKey?, manner _: DeathManner) -> Int {
        killers.append(killer)
        return 1
    }

    func finishDeath(of key: ReferenceKey, killer _: ReferenceKey?) -> Int {
        finishedDeaths.append(key)
        return 1
    }

    func searchCorpse(_ key: ReferenceKey) -> Bool {
        searchedCorpses.append(key)
        return acceptsCorpseSearch
    }

    func playLootSound(of key: ReferenceKey, closing: Bool) {
        lootSounds.append(LootSound(key: key, closing: closing))
    }

    func dropWeapon(of _: ReferenceKey) -> Bool {
        dropsWeapon
    }

    func decapitationCut(of _: ReferenceKey) -> DecapitationCut? {
        hidesGore ? .armourOnly : severable.map { .head(node: $0) }
    }

    var drawsSeveredHeads = true

    func drawsSeveredHead(of _: ReferenceKey) -> Bool {
        drawsSeveredHeads
    }

    func showDecapitation(of key: ReferenceKey) {
        decapitations.append(key)
    }

    func isOnFurniture(_ key: ReferenceKey) -> Bool {
        onFurniture.contains(key)
    }

    func isParalysed(_ key: ReferenceKey) -> Bool {
        paralysed.contains(key)
    }

    func isGrabbed(_ key: ReferenceKey) -> Bool {
        grabbed.contains(key)
    }

    func isCorpseKept(_ key: ReferenceKey) -> Bool {
        keptCorpses.contains(key)
    }

    func hasAshPile(_ key: ReferenceKey) -> Bool {
        ashPiles.contains(key)
    }

    func removeCorpse(_ key: ReferenceKey) {
        removedCorpses.append(key)
    }

    static func reference(of key: ReferenceKey) -> FormID {
        guard case let .plugin(_, objectID) = key else { return FormID(0x14) }
        return FormID(objectID)
    }
}
