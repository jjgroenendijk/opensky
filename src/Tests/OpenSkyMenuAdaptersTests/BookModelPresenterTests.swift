// The 3D book's app side: it loads off the main actor, reports a failed load, shows a
// loaded book with one page drawn a frame, and puts it away after the closing glide.

import Foundation
import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMenuAdapters
import OpenSkyMenusInterface
import OpenSkyPlayer
import OpenSkyRendering
import Testing

@MainActor
struct BookModelPresenterTests {
    private static let model = "Clutter\\Books\\Missing.nif"

    private static func presenter(_ renderer: FakeRendererPort) -> BookModelPresenter {
        BookModelPresenter(renderer: { renderer }, files: { InMemoryFileSource() })
    }

    /// Ticks until the load has ended, for at most 10 s.
    private static func tickUntilLoaded(_ presenter: BookModelPresenter) {
        let deadline = Date().addingTimeInterval(10)
        var now = 0.0
        while presenter.readout?.phase == .loading, Date() < deadline {
            now += 1.0 / 60
            presenter.tick(now: now)
            Thread.sleep(forTimeInterval: 0.01)
        }
    }

    @Test func aModelThatIsNotThereLoadsThenFails() throws {
        let renderer = try #require(FakeRendererPort())
        let presenter = Self.presenter(renderer)
        #expect(presenter.readout == nil)
        #expect(!presenter.isPresent)
        presenter.open(modelPath: Self.model, start: .noPreview)
        let loading = try #require(presenter.readout)
        #expect(loading.phase == .loading)
        #expect(loading.modelPath.lowercased().hasSuffix("clutter\\books\\missing.nif"))
        #expect(presenter.isPresent)
        #expect(!presenter.isFlipping && !presenter.isOpening)
        presenter.turned(forward: true)

        Self.tickUntilLoaded(presenter)

        let failed = try #require(presenter.readout)
        #expect(failed.phase == .failed)
        #expect(failed.failure != nil)
        #expect(!presenter.isPresent)
        presenter.close()
        #expect(presenter.readout == nil)
        #expect(renderer.lastBookPageDrawn == nil)
    }

    @Test func closeDropsABookStillLoading() throws {
        let renderer = try #require(FakeRendererPort())
        let presenter = Self.presenter(renderer)
        presenter.close()
        presenter.open(modelPath: Self.model, start: .noPreview)
        presenter.close()
        #expect(presenter.readout == nil)
        presenter.tick(now: 1)
        #expect(presenter.readout == nil)
    }

    @Test func withoutGameDataNothingLoads() throws {
        let renderer = try #require(FakeRendererPort())
        let presenter = BookModelPresenter(renderer: { renderer }, files: { nil })
        presenter.open(modelPath: Self.model, start: .noPreview)
        #expect(presenter.readout == nil)
    }

    @Test func aLoadedBookShowsDrawsItsPagesAndGlidesAway() throws {
        let renderer = try #require(FakeRendererPort())
        let loaded = try LoadedBookModel(
            model: Model(meshes: [], materials: [], skippedShapeCount: 0),
            asset: BehaviorProjectFixture.asset(), isNote: false
        )
        let presenter = BookModelPresenter(
            renderer: { renderer }, files: { InMemoryFileSource() }, load: { _, _ in loaded }
        )
        presenter.open(modelPath: Self.model, start: .placed(rotation: .zero, scale: 2))
        Self.tickUntilLoaded(presenter)
        #expect(presenter.readout?.phase == BookModelReadout.Phase.opening)
        #expect(renderer.isBookModelShown)
        #expect(presenter.isOpening && !presenter.isFlipping)
        for frame in 1 ... 8 {
            presenter.tick(now: 1 + Double(frame) / 60)
        }
        #expect(renderer.bookPagesAsked.prefix(4) == [0, 1, 2, 3])
        #expect(renderer.bookModelCamera != nil)
        presenter.turned(forward: true)
        presenter.tick(now: 10)
        #expect(presenter.readout?.phase == .open)
        presenter.close()
        presenter.close()
        #expect(presenter.readout?.phase == .closing)
        #expect(presenter.isPresent)
        presenter.tick(now: 20)
        #expect(presenter.readout == nil)
        #expect(!renderer.isBookModelShown)
    }

    /// The game shows its error marker for a file that is there but is no model.
    @Test func aFileThatIsNoModelShowsTheErrorMarker() throws {
        let renderer = try #require(FakeRendererPort())
        let marker = NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1])),
            .init("BSTriShape", NIFFixture.staticTriangleShape())
        ])
        let files = InMemoryFileSource(files: [
            "meshes\\" + Self.model: Data([1, 2, 3]), "meshes\\marker_error.nif": marker
        ])
        let presenter = BookModelPresenter(renderer: { renderer }, files: { files })
        presenter.open(modelPath: Self.model, start: .noPreview)
        Self.tickUntilLoaded(presenter)
        let shown = try #require(presenter.readout)
        #expect(shown.phase == .opening)
        #expect(shown.isNote && !shown.isFlipping)
        #expect(shown.posedBones == 0 && shown.graphState == nil)
        #expect(renderer.isBookModelShown)
        presenter.turned(forward: true)
    }
}
