// The perk sky's draws: the dome pose, the stars and lines of every tree, and their
// sounds. Only the GPU tests reach it: each draw reads the Metal-backed menu scene models.

import Foundation
@preconcurrency @unsafe import Metal
import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import OpenSkyProgressionInterface
import OpenSkyRendering
import simd

extension SkillsMenuCoordinator.PerkSkyState {
    /// Steps the sky to `clock.now` and returns its scene and the open tree's stars.
    /// Nil once the closing move has ended.
    mutating func draw(
        _ model: SkillsMenuModel, models: PerkSkySource.Models,
        clock: (now: Double, isClosing: Bool),
        output: (settings: PerkSkySettings, renderer: any RendererPort)
    ) -> (scene: MenuScene, openTree: [PerkSkyStar])? {
        let (now, isClosing) = clock
        let (settings, renderer) = output
        if !isShown {
            isShown = true
            openedAt = now
            anchors = model.skills.indices.map { slot in
                models.dome.nodePosition(PerkSkyLayout.anchorName(slot: slot), playing: [])
                    ?? PerkSkyLayout.defaultAnchor(slot: slot)
            }
            attempt { try renderer.setLoadingCover([]) }
        }
        if isClosing, closedAt == nil {
            closedAt = now
        }
        let elapsed = now - (openedAt ?? now)
        guard let pose = domePose(models.dome, elapsed: elapsed, now: now) else {
            return nil
        }
        let camera = cameraPose(model, at: now, eye: pose.eye, settings: settings)
        var scene = MenuScene(
            eye: camera.eye, target: camera.target, up: camera.up,
            fovYRadians: settings.cameraFOV * .pi / 180
        )
        scene.draws = models.dome.draws(
            playing: pose.playing.map { [$0] } ?? [], placement: matrix_identity_float4x4,
            eye: camera.eye, up: camera.up
        )
        let frame = PerkSkyFrame(
            models: models, settings: settings, now: now, camera: camera,
            beamLength: models.line.nodePosition("BeamEnd", playing: []).map(simd_length) ?? 0
        )
        let trees = treeDraws(model, frame, soundPlayer: renderer.swfSoundPlayer)
        scene.draws += trees.lines + trees.stars
        lastTick = now
        drawCount = scene.draws.count
        return (scene, trees.openTree)
    }

    /// The ring camera, or the one at the tree's selected star, or a move between them.
    private mutating func cameraPose(
        _ model: SkillsMenuModel, at now: Double, eye: SIMD3<Float>,
        settings: PerkSkySettings
    ) -> PerkSkyCamera {
        let slot = model.skillPosition
        let anchor = anchors.indices.contains(slot)
            ? anchors[slot] : PerkSkyLayout.defaultAnchor(slot: slot)
        let ring = PerkSkyLayout.ringCamera(
            eye: eye, anchor: anchor,
            ahead: turned - Float(slot) * PerkSkyLayout.slotDegrees, settings: settings
        )
        guard model.isInTree, let perk = model.selectedPerk else {
            return motion.camera(now: now, ring: ring, star: nil)
        }
        let star = PerkSkyLayout.position(
            perk, highestColumn: PerkSkyLayout.highestColumn(model.perks), at: (slot, anchor),
            settings: settings
        )
        return motion.camera(now: now, ring: ring, star: (
            perk.node, PerkSkyLayout.starCamera(star, slot: slot, settings: settings)
        ))
    }

    /// The dome sequence at this moment and the ring camera's place: at `CameraPosition`
    /// in `CameraIntro` on open and `CameraOutro` after a close, and at the ring's
    /// centre in between. Nil once the closing move has ended.
    func domePose(
        _ dome: MenuSceneModel, elapsed: Double, now: Double
    ) -> PerkSkyDomePose? {
        if let closedAt {
            guard let outro = dome.sequence(PerkSkyDome.outroSequence) else { return nil }
            let seconds = Float(now - closedAt)
            guard seconds < outro.duration else { return nil }
            let playing = NIFEffectPose.Playing(outro, seconds: seconds)
            return PerkSkyDomePose(playing: playing, eye: Self.cameraPlace(dome, playing))
        }
        guard let intro = dome.sequence(PerkSkyDome.introSequence) else {
            return PerkSkyDomePose(playing: idle(dome, seconds: elapsed), eye: .zero)
        }
        let introSeconds = Double(intro.duration)
        let clock = introSeconds > 0 ? Float(elapsed / introSeconds) : 1
        let alpha = min(1, max(0, movieAlpha ?? clock))
        let place = Self.cameraPlace(dome, .init(intro, seconds: alpha * intro.duration))
        guard elapsed >= introSeconds else {
            let playing = NIFEffectPose.Playing(intro, seconds: Float(elapsed))
            return PerkSkyDomePose(playing: playing, eye: place)
        }
        let after = elapsed - introSeconds
        return PerkSkyDomePose(
            playing: idle(dome, seconds: after),
            eye: place * Float(max(0, 1 - after / PerkSkyLayout.settleSeconds))
        )
    }

    private func idle(_ dome: MenuSceneModel, seconds: Double) -> NIFEffectPose.Playing? {
        dome.sequence(PerkSkyDome.idleSequence).map { .init($0, seconds: Float(seconds)) }
    }

    private static func cameraPlace(
        _ dome: MenuSceneModel,
        _ playing: NIFEffectPose.Playing
    ) -> SIMD3<Float> {
        dome.nodePosition(PerkSkyDome.cameraNode, playing: [playing]) ?? .zero
    }

    mutating func treeDraws(
        _ model: SkillsMenuModel, _ frame: PerkSkyFrame, soundPlayer: ((String) -> Void)?
    ) -> PerkSkyTreeDraws {
        var draws = PerkSkyTreeDraws()
        var starKeys = Set<PerkStarKey>()
        var lineKeys = Set<PerkLineKey>()
        for (slot, skill) in model.skills.enumerated() where anchors.indices.contains(slot) {
            let isOpenTree = slot == model.skillPosition && model.isInTree
            let perks = isOpenTree ? model.perks : trees[skill.index] ?? []
            let stars = PerkSkyLayout.stars(
                perks, at: (slot, anchors[slot]),
                selected: isOpenTree ? model.selectedPerk?.node : nil, settings: frame.settings
            )
            if isOpenTree {
                draws.openTree = stars
            }
            for star in stars {
                let key = PerkStarKey(skill: skill.index, node: star.node)
                starKeys.insert(key)
                draws.stars += starDraw(star, key: key, frame, soundPlayer: soundPlayer)
            }
            for line in PerkSkyLayout.lines(perks, stars: stars) {
                let key = PerkLineKey(skill: skill.index, parent: line.parent, child: line.child)
                lineKeys.insert(key)
                draws.lines += lineDraw(line, key: key, frame)
            }
        }
        stars.keep(starKeys)
        lines.keep(lineKeys)
        return draws
    }

    private mutating func starDraw(
        _ star: PerkSkyStar, key: PerkStarKey, _ frame: PerkSkyFrame,
        soundPlayer: ((String) -> Void)?
    ) -> [MenuSceneDraw] {
        let mesh = frame.models.star
        let now = frame.now
        let playback = stars.playback(
            key, state: star.state.rawValue,
            transition: { PerkStarState(rawValue: $0)?.transition(to: star.state) },
            at: (now, { mesh.sequence($0)?.duration })
        )
        guard let sequence = mesh.sequence(playback.sequence) else { return [] }
        playSounds(sequence, playback: playback, at: (now, soundPlayer))
        let placement = Self.translation(star.position) * Self.scale(frame.settings.starScale)
        return mesh.draws(
            playing: [.init(sequence, seconds: playback.seconds(at: now))],
            placement: placement, eye: frame.camera.eye, up: frame.camera.up
        )
    }

    private mutating func lineDraw(
        _ line: PerkSkyLine, key: PerkLineKey, _ frame: PerkSkyFrame
    ) -> [MenuSceneDraw] {
        let mesh = frame.models.line
        let now = frame.now
        let length = frame.beamLength
        let playback = lines.playback(
            key, state: line.state.rawValue,
            transition: { PerkLineState(rawValue: $0)?.transition(to: line.state) },
            at: (now, { mesh.sequence($0)?.duration })
        )
        guard let sequence = mesh.sequence(playback.sequence), length > 0 else { return [] }
        let placement = Self.lineBasis(
            from: line.from, to: line.to, meshLength: length, width: frame.settings.lineScale
        )
        return mesh.draws(
            playing: [.init(sequence, seconds: playback.seconds(at: now))],
            placement: placement, eye: frame.camera.eye, up: frame.camera.up
        )
    }

    /// Plays the `SoundPlay.` text keys a transition passed since the last frame.
    private func playSounds(
        _ sequence: NIFSequence, playback: PerkSkyPlayback,
        at moment: (now: Double, player: ((String) -> Void)?)
    ) {
        let now = moment.now
        guard playback.next != nil, let player = moment.player else { return }
        let last = lastTick ?? now
        for key in sequence.textKeys
            where key.value.hasPrefix(SkillsMenuCoordinator.soundKeyPrefix)
        {
            let time = playback.started + Double(key.time)
            guard time > last, time <= now else { continue }
            player(String(key.value.dropFirst(SkillsMenuCoordinator.soundKeyPrefix.count)))
        }
    }

    static func translation(_ position: SIMD3<Float>) -> float4x4 {
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = SIMD4(position, 1)
        return matrix
    }

    static func scale(_ factor: Float) -> float4x4 {
        float4x4(diagonal: SIMD4(factor, factor, factor, 1))
    }

    /// The line mesh runs along +Y to `BeamEnd`; this stretches it from `from` to `to`.
    static func lineBasis(
        from: SIMD3<Float>, to: SIMD3<Float>, meshLength: Float, width: Float
    ) -> float4x4 {
        let along = to - from
        let distance = simd_length(along)
        guard distance > .ulpOfOne else { return translation(from) * scale(0) }
        let axis = along / distance
        let helper: SIMD3<Float> = abs(axis.z) < 0.9 ? [0, 0, 1] : [1, 0, 0]
        let side = simd_normalize(simd_cross(axis, helper))
        let normal = simd_cross(side, axis)
        return float4x4(columns: (
            SIMD4(side * width, 0), SIMD4(axis * (distance / meshLength), 0),
            SIMD4(normal * width, 0), SIMD4(from, 1)
        ))
    }
}
