// The record rules. They keep `openskycli gaps` complete (docs/opensky/tools/gaps.md).

import SwiftSyntax

/// Each file reads its settings once and `GapsGatherer.settingsRead` lists it.
let settingReaders =
    "(src/Tests/.*|src/Sources/OpenSky(Combat/ImpulseSettings|Effects/(BloodEffectSettings|SharedEffectModels)|AIPackages/(ActorFlight|ShoutPackageAim|SandboxSettings|BumpReaction|FollowSettings|FurnitureArrival)|CrimeInterface/(CrimeTexts|CrimeSettings)|CombatInterface/(AggroWarning|Death|Impulse|Archery|Arrow|Combat|CombatAI|Difficulty|FallDamage|FriendlyFire|MeleeSkillUse|PowerAttack|Stagger|WeaponDamage)Settings|Camera/(KillCamTrigger|CameraShake)|CombatInterface/(DangerSettings|PainReaction)|Dialogue/SpeechTimerSettings|DialogueInterface/SpeechTimerSettings|WorldInterface/(DoorSettings|FollowSettings|FollowerCommandSettings|MountSettings)|GameData/(ActorValueDerivation|FaceMorphCounts|BarterPricing|CalendarTexts|CharacterLeveling|CraftingSkillUseSettings|GearScoreSettings|InventoryMenuTexts|ItemDefinitionStore\\+EnchantedValue|ItemNoticeTexts|LargeReferenceSettings|LeveledListSettings|MagicTexts|MenuRecordData|PickpocketSettings|ProgressionTexts|RegenerationSettings|SaveTexts|SkillAdvancement|SocialSettings|SoulTexts|SpellCostSettings|SpeechCheckSettings|StaminaSettings|TopicSubtypeTexts|TradeTexts|TrainingSettings)|Inventory/AlchemyRules|ActorPresentation/(FaceAnimationSettings|IdleMarkerSettings|HeadTrackingSettings)|Magic/(EnchantingSettings|HazardLaunchSettings|MagicHoldCore|RuneCore|ShoutCore|ShoutRumbleSettings|SoulTrap)|MagicInterface/(MagicWorldSettings|MagicHoldSettings)|InventoryInterface/(LockpickingSettings|LockTexts|TemperingTexts|VendorRestock)|PerceptionInterface/(DetectionSettings|StealthPoints)|Menus/TitleMenuSettings|Player/(MovementSpeedSettings|PlayerBreath|PlayerMovementConfiguration)|Physics/Grab/GrabRules|RenderCore/(Culling/InvisibilityRefraction|Weather/SkySettings)|WorldState/CellResetLedger)\\.swift)$"

/// Shallow handlers come from tools/shallow-handlers/Handlers.swift, which this checker
/// compiles too, so the gap report and the gate judge a body the same way.
func unnamedStubs(_ tree: SourceFileSyntax, _ area: Handler.Area) -> [AbsolutePosition] {
    handlers(in: tree).filter { $0.area == area && $0.isUnnamedStub }.map(\.position)
}

let recordRules: [Rule] = [
    Rule(
        id: "unnamed_native_stub",
        message: "A native that only answers a constant answers .deviated(_, .stubbed) or another deviation, or its comment starts with 'Matches the game:', so a run counts it by name (docs/opensky/tools/headless-sweeps.md)",
        included: "src/Sources/OpenSky(Scripting|ScriptAdapters)/.*\\.swift$"
    ) { tree in
        unnamedStubs(tree, .native)
    },
    Rule(
        id: "unnamed_condition_stub",
        message: "A condition function that only answers a constant fails with a reason, or its comment starts with 'Matches the game:' (docs/opensky/tools/headless-sweeps.md)",
        included: sourcesOnly
    ) { tree in
        unnamedStubs(tree, .condition)
    },
    Rule(
        id: "perk_entry_point_literal",
        message: "Name the entry point in PerkEntryPoint+Engine.swift and add it to engineRead, so openskycli gaps sees it",
        excluded: "(src/Sources/OpenSkyProgressionInterface/PerkEntryPoint\\+Engine\\.swift|src/Tests/.*)$"
    ) { tree in
        Finder<FunctionCallExprSyntax>.run(tree) { call in
            ["PerkEntryPoint", "PerkEntryPoint.init"].contains(call.calledExpression.trimmedDescription)
                && call.arguments.first?.label?.text == "rawValue"
                && call.arguments.first?.expression.is(IntegerLiteralExprSyntax.self) == true
        }
    },
    Rule(
        id: "papyrus_event_literal",
        message: "Name the event in PapyrusEngineEvents and add it to sent, so openskycli gaps sees it",
        included: "src/Sources/OpenSkyScripting/.*\\.swift$",
        excluded: "src/Sources/OpenSkyScripting/PapyrusEngineEvents\\.swift$"
    ) { tree in
        Finder<StringLiteralExprSyntax>.run(tree) { literal in
            guard literal.segments.count == 1,
                  let segment = literal.segments.first?.as(StringSegmentSyntax.self)
            else { return false }
            return Rule.matches("^On[A-Z][A-Za-z]+$", segment.content.text)
        }
    },
    Rule(
        id: "shader_flag_mask",
        message: "Read a shader flag through has(_:) and a NIFShaderFlag constant, and list it in lightingRead or effectRead",
        excluded: "src/Tests/.*$"
    ) { tree in
        Finder<SequenceExprSyntax>.run(tree) { sequence in
            let elements = Array(sequence.elements)
            return zip(elements, elements.dropFirst()).contains { left, right in
                guard let name = lastName(left), ["shaderFlags1", "shaderFlags2"].contains(name),
                      let operation = right.as(BinaryOperatorExprSyntax.self)
                else { return false }
                return ["&", "&="].contains(operation.operator.text)
            }
        }
    },
    Rule(
        id: "game_setting_reader",
        message: "A new settings reader: call it in GapsGatherer.settingsRead and add its file to this rule, so openskycli gaps sees what it reads",
        excluded: settingReaders
    ) { tree in
        union(
            Finder<FunctionCallExprSyntax>.run(tree) { call in
                call.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName.text == "setting"
                    && call.arguments.first?.label?.text == "editorID"
            },
            Finder<FunctionDeclSyntax>.run(tree) { function in
                let parameters = function.signature.parameterClause.parameters
                return function.name.text == "resolve" && parameters.count == 1
                    && parameters.first?.firstName.text == "store"
                    && parameters.first?.type.trimmedDescription == "GameSettingStore"
            }
        )
    }
]
