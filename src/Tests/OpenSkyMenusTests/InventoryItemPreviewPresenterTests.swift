// The item preview on a renderer: its model, camera, and light, and where a book opened
// from it starts.

import Foundation
import OpenSkyEngineTesting
import OpenSkyFormatsTesting
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkyRendering
import simd
import Testing

@MainActor
struct InventoryItemPreviewPresenterTests {
    /// Holds the models `a.nif`, `b.nif`, and a `broken.nif` that cannot load.
    static func presenter(style: ItemPreviewStyle = .items) -> InventoryItemPreviewPresenter {
        let item = NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1])),
            .init("BSTriShape", NIFFixture.staticTriangleShape())
        ])
        let files = InMemoryFileSource(files: [
            "meshes\\a.nif": item, "meshes\\b.nif": item, "meshes\\broken.nif": Data([1])
        ])
        return InventoryItemPreviewPresenter(
            style: style, files: { files }, loadsAtOnce: true
        )
    }

    @Test func theModelShowsWithTheInterfaceCameraAndItsLight() throws {
        let renderer = try #require(FakeRendererPort())
        renderer.drawableAspectRatio = 16.0 / 9
        let presenter = Self.presenter()
        presenter.draw(on: renderer)
        #expect(!presenter.isShown && presenter.readout == nil)
        #expect(presenter.glideStart == .noPreview)

        presenter.preview.show("a.nif")
        presenter.draw(on: renderer)
        #expect(presenter.isShown && renderer.isBookModelShown)
        #expect(presenter.readout == .init(modelPath: "meshes\\a.nif", zoom: 0))
        #expect(renderer.bookModelLights.map(\.position) == [SIMD3(100, -350, 100)])
        #expect(renderer.bookModelCamera == BookModelPlacement.camera(aspectRatio: 16.0 / 9))
        // The fixture's shape has no sphere, so its origin stands at the rest point.
        #expect(presenter.glideStart == .preview(
            origin: SIMD3(-29, -500, 12), turn: InventoryItemPreview.unturned, scale: 1.5
        ))
        presenter.preview.show("b.nif")
        presenter.draw(on: renderer)
        presenter.draw(on: renderer)
        #expect(renderer.isBookModelShown)
        presenter.hide(from: renderer)
        #expect(!renderer.isBookModelShown && !presenter.isShown)
    }

    @Test func aModelThatCannotLoadShowsNothing() throws {
        let renderer = try #require(FakeRendererPort())
        let presenter = Self.presenter()
        presenter.preview.show("a.nif")
        presenter.draw(on: renderer)
        presenter.preview.show("broken.nif")
        presenter.draw(on: renderer)
        presenter.draw(on: renderer)
        #expect(!presenter.isShown && !renderer.isBookModelShown)
    }

    /// The rig stands still; it has no bones to pose.
    @Test func theItemHasNoAnimation() throws {
        let renderer = try #require(FakeRendererPort())
        let source = InventoryItemPreviewSource(
            files: InMemoryFileSource(files: ["meshes\\a.nif": NIFFixture.file(blocks: [
                .init("NiNode", NIFFixture.niNode())
            ])]), immediate: true
        )
        let rig = try #require(source.rig("meshes\\a.nif", device: renderer.device))
        #expect(rig.publishAnimation(enabled: true) == 0)
        #expect(source.rig("meshes\\a.nif", device: renderer.device) === rig)
        #expect(source.rig("meshes\\missing.nif", device: renderer.device) == nil)
        #expect(source.failures.count == 1)
    }
}
