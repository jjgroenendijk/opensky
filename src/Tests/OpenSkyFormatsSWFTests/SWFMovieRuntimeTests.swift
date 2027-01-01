// The mutable runtime display list: bring-up, registered classes, timeline
// steps, goto forms, path resolution, and scene regeneration. Movies are built
// from `SWFDisplayFixture` tags and `SWFActionFixture` actions.

import Foundation
@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct SWFMovieRuntimeTests {
    // MARK: - Bring-up

    @Test func bringUpBuildsTheRootDisplayListFromFrameOne() throws {
        let runtime = try SWFRuntimeFixture.started(tags: SWFRuntimeFixture.classMovieTags())
        #expect(runtime.root.childCount == 1)
        let panel = try #require(runtime.root.child(named: "panel"))
        #expect(panel.isClip)
        #expect(panel.child(named: "art") != nil)
        #expect(runtime.tally.faultTotal == 0)
    }

    /// The whole point of phase 2: a class registered by `DoInitAction` runs
    /// with the placed display object as `this`.
    @Test func placingAnExportedSpriteRunsItsRegisteredClass() throws {
        let runtime = try SWFRuntimeFixture.started(
            tags: SWFRuntimeFixture.classMovieTags(marker: "wasConstructed")
        )
        let panel = try #require(runtime.root.child(named: "panel"))
        #expect(panel.object.lookup("wasConstructed")?.property.value == .number(1))
        #expect(runtime.runtime.registeredClassNames == ["PanelClip"])
    }

    @Test func aSpriteWithNoLinkageNameStillInstantiates() throws {
        let runtime = try SWFRuntimeFixture.started(tags: [
            SWFRuntimeFixture.rectangle(id: 1),
            SWFDisplayFixture.spriteTag(characterId: 2, frameCount: 1, tags: [
                SWFRuntimeFixture.place(1, depth: 1),
                SWFDisplayFixture.showFrameTag
            ]),
            SWFRuntimeFixture.place(2, depth: 1, name: "plain"),
            SWFDisplayFixture.showFrameTag
        ])
        let plain = try #require(runtime.root.child(named: "plain"))
        #expect(plain.object.prototype === runtime.movieClipPrototype)
    }

    @Test func startIsIdempotent() throws {
        let runtime = try SWFRuntimeFixture.started(tags: SWFRuntimeFixture.classMovieTags())
        let blocks = runtime.tally.blocksExecuted
        runtime.start()
        #expect(runtime.tally.blocksExecuted == blocks)
    }

    // MARK: - Timeline

    private static func threeFrameMovie() -> [SWFFixture.Tag] {
        [
            SWFRuntimeFixture.rectangle(id: 1),
            SWFRuntimeFixture.place(1, depth: 1, name: "first"),
            SWFDisplayFixture.showFrameTag,
            SWFRuntimeFixture.place(1, depth: 2, name: "second"),
            SWFDisplayFixture.showFrameTag,
            SWFDisplayFixture.frameLabelTag("end"),
            SWFRuntimeFixture.place(1, depth: 3, name: "third"),
            SWFDisplayFixture.showFrameTag
        ]
    }

    @Test func advancingStepsOneFrameAndAppliesItsControlTags() throws {
        let runtime = try SWFRuntimeFixture.started(tags: Self.threeFrameMovie())
        #expect(runtime.root.currentFrame == 0)
        #expect(runtime.root.childCount == 1)
        runtime.advance()
        #expect(runtime.root.currentFrame == 1)
        #expect(runtime.root.childCount == 2)
        runtime.advance()
        #expect(runtime.root.currentFrame == 2)
        #expect(runtime.root.childCount == 3)
        // The playhead wraps, which rebuilds the list from frame 1.
        runtime.advance()
        #expect(runtime.root.currentFrame == 0)
        #expect(runtime.root.childCount == 1)
        #expect(runtime.tickCount == 3)
    }

    @Test func aStoppedClipDoesNotAdvance() throws {
        let runtime = try SWFRuntimeFixture.started(tags: Self.threeFrameMovie())
        runtime.perform(.stop, on: runtime.root)
        runtime.advance()
        runtime.advance()
        #expect(runtime.root.currentFrame == 0)
        #expect(runtime.root.isPlaying == false)
    }

    @Test func gotoByNumberRebuildsTheDisplayListForABackwardJump() throws {
        let runtime = try SWFRuntimeFixture.started(tags: Self.threeFrameMovie())
        runtime.gotoFrame(2, of: runtime.root, play: false)
        #expect(runtime.root.childCount == 3)
        runtime.gotoFrame(0, of: runtime.root, play: false)
        #expect(runtime.root.childCount == 1)
        #expect(runtime.root.child(named: "second") == nil)
    }

    @Test func gotoKeepsAClipMadeAtAScriptDepth() throws {
        let runtime = try SWFRuntimeFixture.started(tags: Self.threeFrameMovie())
        let made = SWFDisplayObject(content: .clip(nil), frameCount: 1)
        made.name = "made"
        runtime.root.addChild(made, atDepth: SWFMovieRuntime.depthValue(0))
        runtime.gotoFrame(2, of: runtime.root, play: false)
        runtime.gotoFrame(0, of: runtime.root, play: false)
        #expect(runtime.root.child(named: "made") === made)
        #expect(runtime.root.child(named: "second") == nil)
    }

    /// As in Flash, a clip a script moved or faded no longer follows its placement.
    @Test func gotoLeavesWhatAScriptSetOnAPlacedClip() throws {
        let runtime = try SWFRuntimeFixture.started(tags: Self.threeFrameMovie())
        let first = try #require(runtime.root.child(named: "first"))
        runtime.setDisplayProperty(.positionX, of: first, to: .number(-500))
        runtime.setDisplayProperty(.alpha, of: first, to: .number(30))
        runtime.gotoFrame(2, of: runtime.root, play: false)
        runtime.gotoFrame(0, of: runtime.root, play: false)
        #expect(runtime.root.child(named: "first") === first)
        #expect(first.matrix.translateX == -500 * 20)
        #expect(abs(first.alpha - 0.3) < 0.001)
    }

    @Test func gotoByLabelFindsTheLabelledFrame() throws {
        let runtime = try SWFRuntimeFixture.started(tags: Self.threeFrameMovie())
        runtime.gotoLabel("end", of: runtime.root, play: false)
        #expect(runtime.root.currentFrame == 2)
        #expect(runtime.root.child(named: "third") != nil)
    }

    /// Flash also leaves the playhead alone, so the label is an unset name, not a gap.
    @Test func anUnknownLabelIsTalliedAndLeavesThePlayheadAlone() throws {
        let runtime = try SWFRuntimeFixture.started(tags: Self.threeFrameMovie())
        runtime.gotoLabel("nowhere", of: runtime.root, play: false)
        #expect(runtime.root.currentFrame == 0)
        #expect(runtime.tally.unsetNames["gotoAndStop(nowhere)"] == 1)
        #expect(runtime.tally.missingNames["gotoAndStop(nowhere)"] == nil)
    }

    /// `ActionGoToLabel` (0x8C) through the host, rather than the Swift API.
    @Test func actionGoToLabelReachesTheTimeline() throws {
        var tags = Self.threeFrameMovie()
        tags.insert(
            SWFActionFixture.doActionTag([SWFActionFixture.goToLabel("end")]),
            at: 2
        )
        let runtime = try SWFRuntimeFixture.started(tags: tags)
        #expect(runtime.root.currentFrame == 2)
        #expect(runtime.root.child(named: "third") != nil)
    }

    /// `gotoAndStop("end")` through the `MovieClip` method, which takes a
    /// one-based frame number when it is given one.
    @Test func gotoAndStopMethodAcceptsLabelsAndOneBasedNumbers() throws {
        var byLabel = Self.threeFrameMovie()
        byLabel.insert(
            SWFActionFixture.doActionTag(
                SWFRuntimeFixture.callOnThis(method: "gotoAndStop", argument: .string("end"))
            ),
            at: 2
        )
        let labelled = try SWFRuntimeFixture.started(tags: byLabel)
        #expect(labelled.root.currentFrame == 2)
        #expect(labelled.root.isPlaying == false)

        var byNumber = Self.threeFrameMovie()
        byNumber.insert(
            SWFActionFixture.doActionTag(
                SWFRuntimeFixture.callOnThis(method: "gotoAndPlay", argument: .integer(2))
            ),
            at: 2
        )
        let numbered = try SWFRuntimeFixture.started(tags: byNumber)
        #expect(numbered.root.currentFrame == 1)
        #expect(numbered.root.isPlaying)
    }

    // MARK: - Paths

    @Test func resolvesRootParentAndInstanceNamePaths() throws {
        let runtime = try SWFRuntimeFixture.started(tags: SWFRuntimeFixture.classMovieTags())
        let panel = try #require(runtime.root.child(named: "panel"))
        let art = try #require(panel.child(named: "art"))
        #expect(runtime.node(atPath: "panel", from: runtime.root) === panel)
        #expect(runtime.node(atPath: "_root.panel.art", from: art) === art)
        #expect(runtime.node(atPath: "/panel/art", from: runtime.root) === art)
        #expect(runtime.node(atPath: "_parent", from: art) === panel)
        #expect(runtime.node(atPath: "../..", from: art) === runtime.root)
        #expect(runtime.node(atPath: "panel.missing", from: runtime.root) == nil)
        #expect(runtime.node(atPath: "  ", from: runtime.root) == nil)
    }

    @Test func targetPathsSpellTheSlashForm() throws {
        let runtime = try SWFRuntimeFixture.started(tags: SWFRuntimeFixture.classMovieTags())
        let panel = try #require(runtime.root.child(named: "panel"))
        let art = try #require(panel.child(named: "art"))
        #expect(runtime.root.targetPath == "/")
        #expect(panel.targetPath == "/panel")
        #expect(art.targetPath == "/panel/art")
    }

    @Test func membersResolveChildrenAndSpecialTargets() throws {
        let runtime = try SWFRuntimeFixture.started(tags: SWFRuntimeFixture.classMovieTags())
        let panel = try #require(runtime.root.child(named: "panel"))
        #expect(runtime.member("panel", of: runtime.root)?.objectValue === panel.object)
        #expect(runtime.member("_parent", of: panel)?.objectValue === runtime.root.object)
        #expect(runtime.member("_root", of: panel)?.objectValue === runtime.root.object)
        #expect(runtime.member("nothingHere", of: panel) == nil)
    }

    // MARK: - Scene regeneration

    @Test func generatesDrawCommandsFromTheLiveTree() throws {
        let runtime = try SWFRuntimeFixture.started(tags: SWFRuntimeFixture.classMovieTags())
        let scene = runtime.makeScene()
        let items = SWFRuntimeFixture.drawItems(scene)
        #expect(items.count == 1)
        #expect(items.first?.content == .shape(1))
        // The readout's translation (400, 300) reaches the item transform.
        #expect(items.first?.transform.translateX == 400)
        #expect(items.first?.transform.translateY == 300)
        #expect(scene.skippedPlacements == 0)
    }

    @Test func hidingAClipRemovesItsSubtreeFromTheScene() throws {
        let runtime = try SWFRuntimeFixture.started(tags: SWFRuntimeFixture.classMovieTags())
        let panel = try #require(runtime.root.child(named: "panel"))
        panel.isVisible = false
        #expect(SWFRuntimeFixture.drawItems(runtime.makeScene()).isEmpty)
        panel.isVisible = true
        #expect(SWFRuntimeFixture.drawItems(runtime.makeScene()).count == 1)
    }

    @Test func theRuntimeSceneMatchesTheStaticSceneAtFrameOne() throws {
        let tags = SWFRuntimeFixture.classMovieTags()
        let movie = try SWFDisplayFixture.movie(tags: tags)
        let statically = SWFScene.build(movie: movie)
        let runtime = try SWFRuntimeFixture.started(tags: tags)
        #expect(runtime.makeScene().commands == statically.commands)
    }

    @Test func dirtyTrackingOnlyRegeneratesAfterAChange() throws {
        let runtime = try SWFRuntimeFixture.started(tags: Self.threeFrameMovie())
        #expect(runtime.sceneIfChanged() != nil)
        #expect(runtime.sceneIfChanged() == nil)
        runtime.advance()
        #expect(runtime.sceneIfChanged() != nil)
    }

    // MARK: - Clip layers

    @Test func clipDepthStillProducesBeginAndEndCommands() throws {
        let runtime = try SWFRuntimeFixture.started(tags: [
            SWFRuntimeFixture.rectangle(id: 1),
            SWFRuntimeFixture.rectangle(id: 2, width: 800, height: 500),
            maskPlacement(characterId: 2, depth: 1, clipDepth: 2),
            SWFRuntimeFixture.place(1, depth: 2, name: "masked"),
            SWFDisplayFixture.showFrameTag
        ])
        let commands = runtime.makeScene().commands
        #expect(commands.count == 3)
        if case .beginClip = commands[0] {} else {
            Issue.record("expected a beginClip first, got \(commands[0])")
        }
        if case .endClip = commands[2] {} else {
            Issue.record("expected an endClip last, got \(commands[2])")
        }
    }

    private func maskPlacement(
        characterId: UInt16,
        depth: UInt16,
        clipDepth: UInt16
    ) -> SWFFixture.Tag {
        var place = SWFDisplayFixture.Place2()
        place.depth = depth
        place.characterId = characterId
        place.clipDepth = clipDepth
        return SWFDisplayFixture.placeObject2Tag(place)
    }
}

extension SWFMovieRuntimeTests {
    /// The HUD's sneak eye: frame 2 makes a clip red, and a jump back to frame 1, whose
    /// placement names no colour, takes the red away.
    @Test func aBackwardJumpResetsAColourThatTheEarlierPlacementLeavesOut() throws {
        let runtime = try SWFRuntimeFixture.started(tags: [
            SWFDisplayFixture.spriteTag(
                characterId: 1, frameCount: 1, tags: [SWFDisplayFixture.showFrameTag]
            ),
            SWFDisplayFixture.placeObject2Tag(SWFDisplayFixture.Place2(
                characterId: 1, name: "eye"
            )),
            SWFDisplayFixture.showFrameTag,
            SWFDisplayFixture.placeObject2Tag(SWFDisplayFixture.Place2(
                move: true, cxform: SWFDisplayFixture.CxformSpec(
                    multiplyTerms: [128, 128, 128, 256], addTerms: [128, 26, 0, 0]
                )
            )),
            SWFDisplayFixture.showFrameTag
        ])
        let eye = try #require(runtime.root.child(named: "eye"))
        runtime.gotoFrame(1, of: runtime.root, play: false)
        #expect(eye.colorTransform.multiply.x == 0.5)
        eye.effects.blendMode = 3
        runtime.gotoFrame(0, of: runtime.root, play: false)
        #expect(runtime.root.child(named: "eye") === eye)
        #expect(eye.colorTransform == .identity)
        #expect(eye.effects.blendMode == nil)
    }
}
