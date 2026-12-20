// The `img://` pictures a book names, such as its illuminated first letters. They load off
// the main actor before the page movie starts, then go into the movie as exported bitmaps.
// See docs/skyrim/ui/books.md#the-movie.

import Foundation
public import OpenSkyFormatsSWF
public import OpenSkyGameData

public final class BookPictures {
    private let makeLoader: () -> AssetLoader<String, SWFBitmap>?
    private var loader: AssetLoader<String, SWFBitmap>?

    public init(loader: @escaping () -> AssetLoader<String, SWFBitmap>?) {
        makeLoader = loader
    }

    /// Reads each picture from the game files on the shared load queue, once the game
    /// data is there.
    public convenience init(files: @escaping () -> (any GameFileSource)?) {
        self.init(loader: {
            files().map { files in
                AssetLoader { picture in
                    try SWFBitmapDecoder.decodeImageFile(
                        files.contents(forPath: BookText.archivePath(of: picture))
                    )
                }
            }
        })
    }

    /// Starts the loads; true once none of `pictures` is still loading. Without game data
    /// there is nothing to wait for.
    public func isReady(_ pictures: [String]) -> Bool {
        if loader == nil {
            loader = makeLoader()
        }
        guard let loader else { return true }
        loader.drain()
        pictures.forEach(loader.prefetch)
        return pictures.allSatisfy {
            if case .loading = loader.state(of: $0) {
                return false
            }
            return true
        }
    }

    /// `scene` with each loaded picture exported under its name. A picture that failed
    /// to load is left out, and its `<img>` draws nothing.
    public func adding(_ pictures: [String], to scene: SWFMovieScene) -> SWFMovieScene {
        pictures.reduce(scene) { scene, picture in
            loader?.value(for: picture).map { scene.addingPicture(picture, bitmap: $0) } ?? scene
        }
    }
}
