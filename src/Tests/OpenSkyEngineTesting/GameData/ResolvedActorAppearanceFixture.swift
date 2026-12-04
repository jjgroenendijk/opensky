// A resolved appearance with every field empty and sourced from one base NPC_.

@testable public import OpenSkyFormatsESM
@testable public import OpenSkyGameData

public enum ResolvedActorAppearanceFixture {
    public static func bare(base: FormID) -> ResolvedActorAppearance {
        ResolvedActorAppearance(
            base: base, chain: [.npc(base)],
            isFemale: ActorSourcedField(value: false, source: base),
            race: ActorSourcedField(value: nil, source: base),
            voiceType: ActorSourcedField(value: nil, source: base),
            wornArmor: ActorSourcedField(value: nil, source: base),
            headParts: ActorSourcedField(value: [], source: base),
            hairColor: ActorSourcedField(value: nil, source: base),
            defaultOutfit: ActorSourcedField(value: nil, source: base)
        )
    }
}
