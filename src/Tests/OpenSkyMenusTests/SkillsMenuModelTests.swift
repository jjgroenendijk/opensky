// The skills menu model: the level-up page first while a pick is owed, the ring in
// altar order, tree navigation over the grid, and the legendary question.

import OpenSkyGameData
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyProgressionInterface
import Testing

struct SkillsMenuModelTests {
    static func player(picks: Int = 0, points: Int = 1) -> SkillsMenuPlayer {
        let meter = SkillsMenuPlayer.Meter(current: 100, maximum: 100)
        return SkillsMenuPlayer(
            name: "Prisoner", race: "Nord", level: 2, levelProgress: 0.5, health: meter,
            magicka: meter, stamina: meter, perkPoints: points, pendingAttributePicks: picks
        )
    }

    static func skill(_ index: Int32, level: Float = 15) -> SkillsMenuSkill {
        SkillsMenuSkill(
            index: index, name: "Skill \(index)", description: "", level: level,
            progress: 0, legendaryCount: 0, canMakeLegendary: level >= 100
        )
    }

    static func perk(_ node: UInt32, x: Float, y: Float, refusal: String? = nil) -> SkillsMenuPerk {
        SkillsMenuPerk(
            node: node, name: "Perk \(node)", description: "", requirement: "", gridX: x,
            gridY: y, column: Int(x), connections: [], ownedRank: 0, rankCount: 1, refusal: refusal
        )
    }

    static let allSkills = (Int32(6) ... 23).map { skill($0) }

    @Test func anOwedPickOpensOnTheLevelUpPage() {
        var model = SkillsMenuModel(player: Self.player(picks: 1), skills: Self.allSkills)
        #expect(model.page == .levelUp)
        #expect(model.selectedAttribute == .health)
        #expect(model.handle(.button(.cancel)) == nil, "the pick must be made first")
        #expect(model.page == .levelUp)
        _ = model.handle(.move(.left))
        #expect(model.handle(.button(.accept)) == nil, "the pick asks first")
        #expect(model.question?.question == "Increase Magicka?")
        #expect(model.question?.options == ["Ok", "Cancel"])
        #expect(model.answer(1) == nil)
        #expect(model.page == .levelUp)
        model.pickAttribute(.stamina)
        #expect(model.answer(0) == .chooseAttribute(.stamina))
        model.refresh(player: Self.player(picks: 0), skills: Self.allSkills)
        #expect(model.page == .skills)
    }

    @Test func theRingFollowsTheAltarOrder() {
        var model = SkillsMenuModel(player: Self.player(), skills: Self.allSkills)
        #expect(model.skills.map(\.index) == SkillsMenuModel.ringOrder)
        #expect(model.selectedSkill?.index == 21)
        _ = model.handle(.move(.left))
        #expect(model.selectedSkill?.index == 21, "a held key turns the ring over time")
        model.selectSkill(at: 17)
        #expect(model.selectedSkill?.index == 16)
        model.selectSkill(at: 18)
        #expect(model.selectedSkill?.index == 16, "there is no such slot")
    }

    @Test func upEntersTheTreeOnItsLowestBoxAndMovesAlongTheGrid() {
        var model = SkillsMenuModel(player: Self.player(), skills: Self.allSkills)
        #expect(model.handle(.move(.up)) == .showTree(21))
        model.setPerks([
            Self.perk(2, x: 2, y: 1), Self.perk(1, x: 2, y: 0), Self.perk(3, x: 3, y: 1)
        ])
        #expect(model.selectedPerk?.node == 1)
        _ = model.handle(.move(.up))
        #expect(model.selectedPerk?.node == 2)
        _ = model.handle(.move(.right))
        #expect(model.selectedPerk?.node == 3)
        #expect(model.handle(.button(.accept)) == nil)
        let confirm = ConfirmationModel(
            question: model.texts[.perkConfirm], options: [model.texts[.yes], model.texts[.cancel]]
        )
        #expect(model.page == .perkConfirm(confirm))
        #expect(model.isInTree)
        _ = model.handle(.move(.up))
        #expect(model.handle(.button(.accept)) == .buyPerk(node: 3, skill: 21))
        #expect(model.page == .perks)
        _ = model.handle(.move(.down))
        _ = model.handle(.move(.down))
        #expect(model.page == .skills)
    }

    @Test func aRefusedBoxShowsWhyInsteadOfBuying() {
        var model = SkillsMenuModel(player: Self.player(), skills: Self.allSkills)
        _ = model.handle(.button(.accept))
        model.setPerks([Self.perk(1, x: 0, y: 0, refusal: "conditions not met")])
        #expect(model.handle(.button(.accept)) == nil)
        #expect(model.message == "conditions not met")
    }

    @Test func legendaryAsksFirstAndOnlyAtOneHundred() {
        var skills = Self.allSkills
        skills[15] = Self.skill(21, level: 100)
        var model = SkillsMenuModel(player: Self.player(), skills: skills)
        _ = model.handle(.button(.yButton))
        guard case let .legendary(question) = model.page else {
            Issue.record("expected the legendary question")
            return
        }
        #expect(question.question == SkillsMenuText.legendaryConfirm.fallback)
        #expect(model.handle(.button(.accept)) == nil)
        #expect(model.page == .skills)
        _ = model.handle(.button(.yButton))
        _ = model.handle(.move(.up))
        #expect(model.handle(.button(.accept)) == nil)
        guard case let .legendaryAgain(again) = model.page else {
            Issue.record("expected the second legendary question")
            return
        }
        #expect(again.question == SkillsMenuText.legendarySecondConfirm.fallback)
        _ = model.handle(.move(.up))
        #expect(model.handle(.button(.accept)) == .makeLegendary(21))
        model.selectSkill(at: 1)
        _ = model.handle(.button(.yButton))
        #expect(model.page == .skills)
        #expect(model.message?.contains("100") == true)
    }

    @Test func cancelLeavesTheTreeThenCloses() {
        var model = SkillsMenuModel(player: Self.player(), skills: Self.allSkills)
        _ = model.handle(.move(.up))
        #expect(model.handle(.button(.cancel)) == nil)
        #expect(model.page == .skills)
        #expect(model.handle(.button(.cancel)) == .close)
    }

    /// A beast form's tree opens alone, offers no legendary question, and closes on back.
    @Test func aBeastTreeOpensAloneAndClosesOnBack() {
        var model = SkillsMenuModel.beast(player: Self.player(), tree: Self.skill(157))
        model.setPerks([Self.perk(1, x: 0, y: 0), Self.perk(2, x: 0, y: 1)])
        #expect(model.page == .perks)
        #expect(model.isBeastTree)
        #expect(model.skills.map(\.index) == [157])
        #expect(model.handle(.button(.yButton)) == nil)
        #expect(model.page == .perks)
        #expect(model.handle(.button(.cancel)) == .close)
    }
}
