// A loaded movie carries the loader's language, whose characters a typed name may use.

import OpenSkyEngineTesting
import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMenus
import Testing

struct SWFMovieLoaderTests {
    @Test func aLoadedSceneNamesTheGameLanguage() throws {
        var movie = SWFFixture()
        movie.tags = [SWFDisplayFixture.showFrameTag]
        let files = InMemoryFileSource(files: ["interface\\test.swf": movie.build()])

        let loader = SWFMovieLoader(fileSystem: files, language: "french")

        #expect(loader.moviePaths() == ["interface\\test.swf"])
        #expect(try loader.load(path: "interface\\test.swf").nameLanguage == "french")
    }
}
