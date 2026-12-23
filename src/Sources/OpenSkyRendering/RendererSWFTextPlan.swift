// Text planning for the SWF layer, re-run per update without rebuilding the package.
// Stateful, so a font keeps the same atlas key across updates and glyphs are not
// rasterized twice.

import Foundation
public import OpenSkyFormatsSWF
import simd

nonisolated extension SWFMovieResources {
    public final class TextPlanner {
        public let scene: SWFMovieScene
        /// Movie generation, which namespaces this movie's atlas keys.
        public let generation: Int

        /// Texts that could not be planned in the most recent pass (unresolved
        /// font, or a font with no glyphs).
        public private(set) var skipped = 0
        private var formKeys: [SWFStyledFont.Form: Int] = [:]

        public init(scene: SWFMovieScene, generation: Int) {
            self.scene = scene
            self.generation = generation
        }

        /// Plans every text draw of a command stream, keyed by command index.
        /// Resets `skipped` so the count always describes the newest stream.
        public func plan(commands: [SWFSceneCommand]) -> [Int: [SWFMovieResources.PlannedTextRun]] {
            skipped = 0
            var plans: [Int: [SWFMovieResources.PlannedTextRun]] = [:]
            for (index, command) in commands.enumerated() {
                guard case let .draw(item, _) = command else { continue }
                switch item.content {
                case .shape:
                    continue
                case let .staticText(id):
                    guard let text = scene.movie.staticText(id) else { continue }
                    plans[index] = planStaticText(text)
                case let .editText(id):
                    guard let field = item.textField ?? scene.movie.editText(id) else { continue }
                    let text = item.textBounds.map(field.withBounds) ?? field
                    plans[index] = planEditText(text, item: item)
                }
            }
            return plans
        }

        private func planStaticText(_ text: SWFTextDefinition)
            -> [SWFMovieResources.PlannedTextRun]
        {
            var planned: [SWFMovieResources.PlannedTextRun] = []
            for run in SWFTextLayout.staticText(text).runs {
                guard
                    let fontID = run.fontID, let font = scene.movie.font(fontID),
                    !font.glyphs.isEmpty
                else {
                    skipped += 1
                    continue
                }
                planned.append(SWFMovieResources.PlannedTextRun(
                    font: font,
                    fontKey: internalFontKey(fontID),
                    emTwips: run.emTwips,
                    color: Self.straightColor(run.color),
                    glyphs: run.glyphs
                ))
            }
            return planned
        }

        /// `content` is the runtime string an `SWFSceneItem` carried; nil keeps the
        /// character's authored `InitialText`.
        private func planEditText(
            _ text: SWFEditText, item: SWFSceneItem
        ) -> [SWFMovieResources.PlannedTextRun] {
            let content = item.textOverride
            let resolved = content ?? text.plainText
            guard resolved?.isEmpty == false else { return [] }
            guard let styled = scene.styledFont(for: text) else {
                skipped += 1
                return []
            }
            let layout = SWFTextLayout.editText(
                text, font: styled.font, content: content, firstLine: item.textFirstLine,
                images: item.textImages, styles: item.textStyles, fonts: scene.spanFont(for: text)
            )
            var planned = layout.runs.map { run in
                let font = run.font ?? styled
                return SWFMovieResources.PlannedTextRun(
                    font: font.font,
                    made: font.made,
                    fontKey: fontKey(for: font, editText: text),
                    emTwips: run.emTwips,
                    color: Self.straightColor(run.color),
                    glyphs: run.glyphs,
                    clipBottom: layout.clipBottom
                )
            }
            if !layout.images.isEmpty {
                if planned.isEmpty {
                    planned.append(SWFMovieResources.PlannedTextRun(
                        font: styled.font, fontKey: fontKey(for: styled, editText: text),
                        emTwips: 0, color: SIMD4(repeating: 1), glyphs: [],
                        clipBottom: layout.clipBottom
                    ))
                }
                planned[0].inlineImages = layout.images
            }
            return planned
        }

        /// Bit position of the movie generation inside an atlas font key.
        static let generationShift = 18

        /// The movie generation an atlas font key belongs to, so a released movie's glyphs
        /// can be evicted.
        static func generation(forFontKey key: Int) -> Int {
            key >> generationShift
        }

        /// Atlas key namespace: bits 0-15 the internal font id, bit 17 marks
        /// a substituted or restyled font, bits 18+ the movie generation. Unique per
        /// (loaded movie, font) as the shared atlas cache requires.
        private func internalFontKey(_ fontID: UInt16) -> Int {
            (generation << Self.generationShift) | Int(fontID)
        }

        private func fontKey(for styled: SWFStyledFont, editText: SWFEditText) -> Int {
            if
                let fontID = editText.fontID, let own = scene.movie.font(fontID),
                !own.glyphs.isEmpty, SWFStyledFont(font: own).form == styled.form
            {
                return internalFontKey(fontID)
            }
            if let existing = formKeys[styled.form] {
                return existing
            }
            let key = (generation << Self.generationShift) | 0x20000 | formKeys.count
            formKeys[styled.form] = key
            return key
        }

        static func straightColor(_ color: SWFColor) -> SIMD4<Float> {
            SIMD4(
                Float(color.red) / 255,
                Float(color.green) / 255,
                Float(color.blue) / 255,
                Float(color.alpha) / 255
            )
        }
    }
}
