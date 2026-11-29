// A book's `img://` pictures: the movie waits until each has loaded or failed, then gets
// the loaded ones as exported bitmaps.

import Foundation
@testable import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMenus
import Testing

@MainActor
struct BookPicturesTests {
    private struct Missing: Error {}

    private static func pictures() -> BookPictures {
        BookPictures(loader: {
            AssetLoader(worker: ImmediateAssetLoadWorker { name in
                guard name == "img://a.png" else { throw Missing() }
                return SWFBitmap(
                    characterId: 0, width: 1, height: 1, pixels: Data(count: 4),
                    premultipliedAlpha: true, sourceFormat: .png, jpegDeblockParam: nil
                )
            })
        })
    }

    @Test func theMovieWaitsForEachPictureThenGetsTheLoadedOnes() throws {
        let pictures = Self.pictures()
        let names = ["img://a.png", "img://b.png"]
        #expect(!pictures.isReady(names))
        #expect(pictures.isReady(names))
        let movie = try SWFDisplayFixture.movie(tags: [SWFDisplayFixture.showFrameTag])
        let scene = pictures.adding(names, to: SWFMovieScene(movie: movie))
        #expect(scene.movie.exportedNames["img://a.png"] != nil)
        #expect(scene.movie.exportedNames["img://b.png"] == nil)
    }

    @Test func withoutGameDataThereIsNothingToWaitFor() {
        #expect(BookPictures(loader: { nil }).isReady(["img://a.png"]))
        #expect(BookPictures(files: { nil }).isReady(["img://a.png"]))
    }
}
