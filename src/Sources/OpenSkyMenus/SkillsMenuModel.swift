// The skills menu (Quick Stats) as a value: the level-up pick, the ring of eighteen
// skills, one skill's perk tree, and the legendary question. The coordinator does the
// spends and hands fresh values back. See docs/skyrim/ui/skills-menu.md.

import Foundation
public import OpenSkyGameData
public import OpenSkyMenusInterface
public import OpenSkyProgressionInterface
import OpenSkyWorldInterface

nonisolated public struct SkillsMenuModel: Equatable, Sendable {
    public enum Page: Equatable, Sendable {
        case levelUp
        case skills
        case perks
        case legendary(ConfirmationModel)
        /// The second legendary question, after a Yes to the first.
        case legendaryAgain(ConfirmationModel)
        /// The question before a perk is bought.
        case perkConfirm(ConfirmationModel)
        /// The question before a level-up pick is spent.
        case attributeConfirm(ActorValueKind, ConfirmationModel)
    }

    public enum Action: Equatable, Sendable {
        case chooseAttribute(ActorValueKind)
        case buyPerk(node: UInt32, skill: Int32)
        case makeLegendary(Int32)
        /// The coordinator loads the tree with `setPerks(_:)`.
        case showTree(Int32)
        case close
    }

    /// The constellations around the ring, magic first, in the order the Dragonborn
    /// altar numbers them (`DLC2MiraakAltarScript`).
    static let ringOrder: [Int32] = [
        21, 19, 20, 22, 18, 23, 10, 11, 9, 7, 6, 8, 12, 15, 14, 13, 17, 16
    ]
    /// Left to right, as the three buttons of `levelupmenu.swf` stand.
    static let attributes: [ActorValueKind] = [.magicka, .health, .stamina]

    public internal(set) var page: Page
    public private(set) var player: SkillsMenuPlayer
    /// In ring order.
    public private(set) var skills: [SkillsMenuSkill]
    public private(set) var perks: [SkillsMenuPerk] = []
    private(set) var skillPosition = 0
    public private(set) var perkPosition = 0
    private(set) var attributePosition = 1
    /// The last spend's answer, or why a key did nothing.
    public var message: String?
    public var texts = GameSettingTexts<SkillsMenuText>.vanilla
    /// A beast form's tree, shown alone: leaving it closes the menu.
    public private(set) var isBeastTree = false

    public init(player: SkillsMenuPlayer, skills: [SkillsMenuSkill]) {
        self.player = player
        self.skills = Self.ringOrdered(skills)
        page = player.pendingAttributePicks > 0 ? .levelUp : .skills
    }

    /// The menu a beast form opens: its one tree, with no ring and no level-up pick.
    public static func beast(player: SkillsMenuPlayer, tree: SkillsMenuSkill) -> Self {
        var model = Self(player: player, skills: [tree])
        model.page = .perks
        model.isBeastTree = true
        return model
    }

    /// The perk tree stays in view while its question is open.
    var isInTree: Bool {
        if case .perkConfirm = page {
            return true
        }
        return page == .perks
    }

    var selectedSkill: SkillsMenuSkill? {
        skills.indices.contains(skillPosition) ? skills[skillPosition] : nil
    }

    public var selectedPerk: SkillsMenuPerk? {
        perks.indices.contains(perkPosition) ? perks[perkPosition] : nil
    }

    var selectedAttribute: ActorValueKind {
        Self.attributes[attributePosition]
    }

    /// Fresh values after a spend. The selection stays on the same skill and box.
    mutating func refresh(player: SkillsMenuPlayer, skills: [SkillsMenuSkill]) {
        let skill = selectedSkill?.index
        self.player = player
        self.skills = Self.ringOrdered(skills)
        if let skill, let position = self.skills.firstIndex(where: { $0.index == skill }) {
            skillPosition = position
        }
        if page == .levelUp, player.pendingAttributePicks == 0 || isBeastTree {
            page = .skills
        }
    }

    /// Enters the tree on its lowest box, the one a new character starts from.
    public mutating func setPerks(_ perks: [SkillsMenuPerk], keepSelection: Bool = false) {
        let node = keepSelection ? selectedPerk?.node : nil
        self.perks = perks
        let lowest = perks.indices.min { lhs, rhs in
            (perks[lhs].gridY, perks[lhs].gridX) < (perks[rhs].gridY, perks[rhs].gridX)
        }
        let kept = node.flatMap { node in perks.firstIndex { $0.node == node } }
        perkPosition = kept ?? lowest ?? 0
    }

    public mutating func handle(_ event: MenuInputEvent) -> Action? {
        switch page {
        case .levelUp: handleLevelUp(event)
        case .skills: handleSkills(event)
        case .perks: handlePerks(event)
        case let .legendary(confirmation): handleLegendary(event, confirmation, isSecond: false)
        case let .legendaryAgain(confirmation): handleLegendary(event, confirmation, isSecond: true)
        case let .perkConfirm(confirmation): handlePerkConfirm(event, confirmation)
        case let .attributeConfirm(kind, confirmation):
            handleAttributeConfirm(event, kind: kind, confirmation)
        }
    }

    /// A click on a level-up button asks as the accept key does.
    mutating func pickAttribute(_ kind: ActorValueKind) {
        guard page == .levelUp, let position = Self.attributes.firstIndex(of: kind) else { return }
        attributePosition = position
        askAttribute()
    }

    // MARK: - Pages

    private mutating func handleLevelUp(_ event: MenuInputEvent) -> Action? {
        switch event {
        case .move(.left), .move(.up):
            attributePosition = (attributePosition + 2) % 3
        case .move(.right), .move(.down):
            attributePosition = (attributePosition + 1) % 3
        case .button(.accept):
            askAttribute()
        default:
            // Cancel stays: the game holds the menu open until the pick is made.
            break
        }
        return nil
    }

    /// Left and right turn the ring over time, so the coordinator reports the skill the
    /// turn has come to.
    mutating func selectSkill(at position: Int) {
        guard page == .skills, skills.indices.contains(position) else { return }
        skillPosition = position
    }

    private mutating func handleSkills(_ event: MenuInputEvent) -> Action? {
        guard !skills.isEmpty else { return event == .button(.cancel) ? .close : nil }
        switch event {
        case .move(.up), .button(.accept):
            guard let skill = selectedSkill else { return nil }
            page = .perks
            return .showTree(skill.index)
        case .button(.cancel):
            return .close
        case .button(.yButton):
            askLegendary()
        default:
            break
        }
        return nil
    }

    private mutating func handlePerks(_ event: MenuInputEvent) -> Action? {
        switch event {
        case let .move(direction):
            if let next = nearestPerk(toward: direction) {
                perkPosition = next
            } else if direction == .down {
                guard !isBeastTree else { return .close }
                page = .skills
            }
        case .button(.accept):
            guard let perk = selectedPerk, selectedSkill != nil else { return nil }
            if let refusal = perk.refusal {
                message = refusal
                return nil
            }
            page = .perkConfirm(ConfirmationModel(
                question: texts[.perkConfirm],
                options: [texts[.yes], texts[.cancel]]
            ))
        case .button(.cancel):
            guard !isBeastTree else { return .close }
            page = .skills
        case .button(.yButton):
            guard !isBeastTree else { return nil }
            askLegendary()
        default:
            break
        }
        return nil
    }

    private mutating func handleLegendary(
        _ event: MenuInputEvent, _ confirmation: ConfirmationModel, isSecond: Bool
    ) -> Action? {
        var confirmation = confirmation
        switch confirmation.handle(event) {
        case nil:
            page = isSecond ? .legendaryAgain(confirmation) : .legendary(confirmation)
            return nil
        case .chose(0) where !isSecond:
            page = .legendaryAgain(ConfirmationModel(
                question: texts[.legendarySecondConfirm],
                options: [texts[.yes], texts[.cancel]]
            ))
            return nil
        case .chose(0):
            page = .skills
            return selectedSkill.map { .makeLegendary($0.index) }
        case .chose, .cancelled:
            page = .skills
            return nil
        }
    }

    private mutating func handlePerkConfirm(
        _ event: MenuInputEvent, _ confirmation: ConfirmationModel
    ) -> Action? {
        var confirmation = confirmation
        switch confirmation.handle(event) {
        case nil:
            page = .perkConfirm(confirmation)
            return nil
        case .chose(0):
            page = .perks
            guard let perk = selectedPerk, let skill = selectedSkill else { return nil }
            return .buyPerk(node: perk.node, skill: skill.index)
        case .chose, .cancelled:
            page = .perks
            return nil
        }
    }

    // MARK: - Helpers

    private mutating func askLegendary() {
        guard let skill = selectedSkill else { return }
        guard skill.canMakeLegendary else {
            message = "\(skill.name) must reach 100 to become legendary."
            return
        }
        page = .legendary(ConfirmationModel(
            question: texts[.legendaryConfirm],
            options: [texts[.yes], texts[.cancel]]
        ))
    }

    /// The closest box that way, with sideways distance counted twice, so up follows a
    /// branch before it jumps to a neighbour.
    private func nearestPerk(toward direction: MenuInputEvent.Direction) -> Int? {
        guard let current = selectedPerk else { return nil }
        let step: (forward: (SkillsMenuPerk) -> Float, side: (SkillsMenuPerk) -> Float) =
            switch direction {
            case .up: ({ $0.gridY - current.gridY }, { $0.gridX - current.gridX })
            case .down: ({ current.gridY - $0.gridY }, { $0.gridX - current.gridX })
            case .right: ({ $0.gridX - current.gridX }, { $0.gridY - current.gridY })
            case .left: ({ current.gridX - $0.gridX }, { $0.gridY - current.gridY })
            }
        return perks.indices
            .filter { step.forward(perks[$0]) > 0.01 }
            .min { score(perks[$0], step) < score(perks[$1], step) }
    }

    private func score(
        _ perk: SkillsMenuPerk,
        _ step: (forward: (SkillsMenuPerk) -> Float, side: (SkillsMenuPerk) -> Float)
    ) -> Float {
        step.forward(perk) + 2 * abs(step.side(perk))
    }

    private static func ringOrdered(_ skills: [SkillsMenuSkill]) -> [SkillsMenuSkill] {
        let ordered = ringOrder.compactMap { index in skills.first { $0.index == index } }
        return ordered + skills.filter { !ringOrder.contains($0.index) }
    }
}
