// The AEFF save chunk: round trip, additivity, and the tolerance rules.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyMagicInterface
@testable import OpenSkySave
import OpenSkySaveFixtures
@testable import OpenSkyWorldState
import Testing

struct ActiveEffectSaveTests {
    private let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0001_3BAC)
    private let potion = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0003_EADE)
    private let mgef = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0003_EB24)
    private let keyword = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x0009_0000)

    private func effect(
        sequence: UInt64 = 1,
        mode: ActiveEffectMode = .modifier,
        elapsed: Float = 4,
        caster: ReferenceKey? = nil,
        stackKeyword: ReferenceKey? = nil,
        taper: EffectTaper = .none
    ) -> ActiveEffect {
        ActiveEffect(
            sequence: sequence,
            source: ActiveEffectSource(kind: .potion, record: potion),
            effect: mgef,
            caster: caster,
            mode: mode,
            isDetrimental: false,
            duration: 60,
            taper: taper,
            elapsed: elapsed,
            values: [
                ActiveEffectValue(index: 41, magnitude: 20, applied: 20),
                ActiveEffectValue(index: 43, magnitude: 10, applied: 10)
            ],
            stackKeyword: stackKeyword
        )
    }

    private func snapshot(_ state: ActiveEffectState) -> WorldStateSnapshot {
        WorldStateSnapshot(
            entries: [
                OpenSkySaveFixture.entry(
                    key: actor,
                    cell: OpenSkySaveFixture.whiterun,
                    components: [state.erased]
                )
            ],
            nextGeneratedSequence: 1,
            sequence: 1
        )
    }

    private func roundTrip(_ state: ActiveEffectState) throws -> ActiveEffectState? {
        let data = OpenSkySaveEncoder.encode(
            snapshot: snapshot(state),
            fingerprint: OpenSkySaveFixture.fingerprint,
            metadata: OpenSkySaveFixture.metadata
        )
        let file = try OpenSkySaveDecoder.decode(data)
        return file.snapshot.entries
            .first { $0.key == actor }?
            .delta.component(ActiveEffectState.self)
    }

    /// Everything an effect carries survives the trip, including the modifier
    /// amounts the actor-value chunk deliberately does not persist.
    @Test func everyFieldSurvivesARoundTrip() throws {
        let state = ActiveEffectState(effects: [
            effect(sequence: 1, caster: .player, stackKeyword: keyword),
            effect(
                sequence: 2, mode: .perSecond,
                taper: EffectTaper(weight: 0.5, curve: 2, duration: 8)
            )
        ])
        let restored = try #require(try roundTrip(state))
        #expect(restored == state)
        #expect(restored.effects[0].caster == ReferenceKey.player)
        #expect(restored.effects[0].stackKeyword == keyword)
        #expect(restored.effects[1].mode == .perSecond)
        #expect(restored.effects[1].taper.duration == 8)
        #expect(restored.ownedModifiers == [41: 40, 43: 20])
    }

    /// A sleeping effect has no script, so it must come back asleep.
    @Test func aSleepingEffectComesBackAsleep() throws {
        let state = ActiveEffectState(effects: [
            effect(sequence: 1).suspended(true), effect(sequence: 2)
        ])
        let restored = try #require(try roundTrip(state))
        #expect(restored.effects.map(\.isSuspended) == [true, false])
    }

    /// No cast goes on after a load, so an effect that its cast ends comes back without one.
    @Test func aHeldEffectComesBackBoundToAnEndedCast() throws {
        let entry = HeldEntry(area: 0, place: 0)
        var ward = effect(sequence: 1)
        ward.held = HeldEffect(entry: entry, hand: .left, end: .cast)
        var flame = effect(sequence: 2, mode: .perSecond)
        flame.held = HeldEffect(entry: entry, hand: .right, end: .time)
        let state = ActiveEffectState(effects: [ward, flame])
        let restored = try #require(try roundTrip(state))
        #expect(restored.effects[0].held == HeldEffect(entry: entry, hand: nil, end: .cast))
        #expect(restored.effects[1].held == nil)
    }

    /// The chunk is what makes the dropped temporary modifier recoverable: the
    /// restored effects still say what each of them owns.
    @Test func restoredEffectsCarryTheModifiersTheyOwn() throws {
        let restored = try #require(try roundTrip(ActiveEffectState(effects: [effect()])))
        #expect(restored.ownedModifiers[41] == 20)
        #expect(restored.effects[0].remaining == 56)
    }

    /// A session in which nothing was applied writes no chunk at all, so the
    /// bytes match what the encoder produced before the chunk existed.
    @Test func aSessionWithNoEffectsWritesNoChunk() {
        let data = OpenSkySaveEncoder.encode(
            snapshot: OpenSkySaveFixture.richSnapshot(),
            fingerprint: OpenSkySaveFixture.fingerprint,
            metadata: OpenSkySaveFixture.metadata
        )
        #expect(!data.contains(Data(OpenSkySaveFormat.ChunkTag.activeEffects.utf8)))
    }

    /// An effect with a zero duration or no values is corruption rather than an
    /// instantaneous effect, and is normalized away rather than failing a load.
    @Test func degenerateEffectsAreDroppedRatherThanLoaded() {
        let state = ActiveEffectState(effects: [
            ActiveEffect(
                sequence: 1,
                source: ActiveEffectSource(kind: .potion, record: potion),
                effect: mgef,
                mode: .modifier,
                isDetrimental: false,
                duration: 0,
                values: [ActiveEffectValue(index: 41, magnitude: 5)]
            ),
            ActiveEffect(
                sequence: 2,
                source: ActiveEffectSource(kind: .potion, record: potion),
                effect: mgef,
                mode: .modifier,
                isDetrimental: false,
                duration: 10,
                values: []
            )
        ])
        #expect(state.isEmpty)
    }

    /// An unknown source kind is the one hard stop: the byte is one this build
    /// wrote itself, so an unreadable one means the file is not what it claims.
    @Test func anUnknownSourceKindFailsTheLoad() throws {
        var data = try #require(
            OpenSkySaveEncoder.encode(
                snapshot: snapshot(ActiveEffectState(effects: [effect()])),
                fingerprint: OpenSkySaveFixture.fingerprint,
                metadata: OpenSkySaveFixture.metadata
            ) as Data?
        )
        let tag = Data(OpenSkySaveFormat.ChunkTag.activeEffects.utf8)
        let start = try #require(data.range(of: tag)?.upperBound)
        // Chunk length (4) + entry count (4) + key tag (1) + name length (2) +
        // name (10) + objectID (4) + cell tag (1) + coordinates (8) + effect
        // count (4) + sequence (8) lands on the source-kind word.
        let kindOffset = start + 4 + 4 + 1 + 2 + 10 + 4 + 1 + 8 + 4 + 8
        data[kindOffset] = 0x7F
        #expect(throws: OpenSkySaveError.self) {
            try OpenSkySaveDecoder.decode(data)
        }
    }
}
