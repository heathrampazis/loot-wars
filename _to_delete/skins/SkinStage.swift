//
//  SkinStage.swift
//  Loot Wars
//
//  The skins picker's figures, in 3D (Dec 2026). Heath: "In the skin selection
//  menu they should be 3D, look around, animate and have character. There
//  should be a fun animation when selecting the skin."
//
//  One small SceneKit scene of its own with a figure per skin, laid out in a
//  row to match the picker's cards and slid with them, rendered off screen
//  about 30 times a second onto one sprite over the row - the way How to Play
//  draws its 3D pictures. Each figure breathes, looks about and blinks, and
//  every few seconds does its own thing: the pickle wiggles, the frog hops,
//  Punk headbangs, the alien floats up and spins, Classic gives a little
//  cheer. Picking one sets it off on a big spinning jump, happy-eyed, with
//  confetti. Ones still locked stand as dark silhouettes.
//
//  Shaded like the item cards (smooth, outline kept) and lit as the world is.
//

import SceneKit
import SpriteKit
import UIKit

final class SkinStage {

    /// What the picker shows: the sprite the figures are drawn on.
    let sprite = SKSpriteNode()

    private let scene = SCNScene()
    private let camera = SCNNode()
    private var renderer: SCNRenderer?
    private var figures: [Skin: Figure] = [:]
    private var effects: [Effect] = []
    private var time: Double = 0
    private var lastTick: CFTimeInterval?
    private var viewSize = CGSize(width: 1, height: 1)

    /// World units per point on screen: a figure stands about 78 points tall.
    private static let unit: Float = ToonModels.figureScale * (ToonModels.domeY + 1) / 78
    /// How far below the sprite's middle the figures' feet are, in points.
    private static let feetBelow: CGFloat = 46

    private final class Figure {
        let skin: Skin
        let holder = SCNNode()
        let lift = SCNNode()
        let turn = SCNNode()
        let waddle = SCNNode()
        let react = SCNNode()
        let figure = SCNNode()
        let eyes = SCNNode()
        let pupilTurn = SCNNode()
        let pupilBlink = SCNNode()
        var whites = SCNNode()
        var pupils = SCNNode()
        var happy = SCNNode()
        var extras: SCNNode?
        var unlocked = true
        var x: CGFloat = 0
        let phase: Double
        /// The fidget playing, and when it started; and when the next is due.
        var move: Double = -9
        var nextMove: Double
        /// The picked jump, when it started.
        var picked: Double = -9
        var gladUntil: Double = 0
        /// Each shape's own materials, kept while it stands as a silhouette.
        var lit: [ObjectIdentifier: [SCNMaterial]] = [:]

        init(_ skin: Skin, phase: Double) {
            self.skin = skin
            self.phase = phase
            nextMove = 2 + phase.truncatingRemainder(dividingBy: 3)
        }
    }

    private struct Effect {
        let node: SCNNode
        let born: Double
        let life: Double
        let step: (SCNNode, Double) -> Void
    }

    init() {
        let lens = SCNCamera()
        lens.usesOrthographicProjection = true
        lens.zNear = 1
        lens.zFar = 60
        camera.camera = lens
        scene.rootNode.addChildNode(camera)
        scene.background.contents = UIColor.clear
        if let device = MTLCreateSystemDefaultDevice() {
            let made = SCNRenderer(device: device, options: nil)
            made.scene = scene
            made.pointOfView = camera
            made.autoenablesDefaultLighting = false
            renderer = made
        }
    }

    // MARK: - Setting up

    /// The row: each skin at its card's x along the strip, and whether it is
    /// yours yet. `size` is the sprite's, in points.
    func lay(_ row: [(skin: Skin, x: CGFloat, unlocked: Bool)], size: CGSize) {
        viewSize = size
        sprite.size = size
        for (index, entry) in row.enumerated() {
            let figure = figures[entry.skin] ?? build(entry.skin, phase: Double(index) * 1.37)
            figure.x = entry.x
            if figure.unlocked != entry.unlocked || figures[entry.skin] == nil {
                figure.unlocked = entry.unlocked
                shade(figure)
            }
            figures[entry.skin] = figure
        }
        let half = Float(size.height / 2) * SkinStage.unit
        camera.camera?.orthographicScale = Double(half)
        let tilt: Float = 8 * .pi / 180
        let centreY = Float(SkinStage.feetBelow) * SkinStage.unit
        camera.position = SCNVector3(0, centreY + 20 * sin(tilt), 20 * cos(tilt))
        camera.eulerAngles = SCNVector3(-tilt, 0, 0)
    }

    private func build(_ skin: Skin, phase: Double) -> Figure {
        let f = Figure(skin, phase: phase)
        scene.rootNode.addChildNode(f.holder)
        f.holder.addChildNode(f.lift)
        f.lift.addChildNode(f.turn)
        f.turn.addChildNode(f.waddle)
        f.waddle.addChildNode(f.react)
        f.react.addChildNode(f.figure)
        let s = ToonModels.figureScale
        f.figure.scale = SCNVector3(s, s, s)
        f.figure.addChildNode(SkinStage.smooth(ToonModels.figureBody(skin)))
        if let extras = ToonModels.skinExtras(skin) {
            let made = SkinStage.smooth(extras)
            f.figure.addChildNode(made)
            f.extras = made
        }
        let ey = ToonModels.eyeY(helmet: false)
        f.eyes.position = SCNVector3(0, ey, 0)
        f.pupilBlink.position = SCNVector3(0, ey, 0)
        f.figure.addChildNode(f.eyes)
        f.figure.addChildNode(f.pupilTurn)
        f.pupilTurn.addChildNode(f.pupilBlink)
        f.whites = ToonModels.eyeWhites(helmet: false, skin: skin)
        f.eyes.addChildNode(f.whites)
        f.pupils = ToonModels.pupils(helmet: false, skin: skin)
        f.pupilBlink.addChildNode(f.pupils)
        f.happy = ToonModels.happyEyes(helmet: false, skin: skin)
        f.happy.isHidden = true
        f.eyes.addChildNode(f.happy)
        // A soft shadow on the "floor" under it.
        let shadow = SCNNode(geometry: SCNPlane(width: 0.9, height: 0.9))
        shadow.geometry?.firstMaterial = SkinStage.shadowMaterial
        shadow.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
        shadow.position = SCNVector3(0, 0.005, 0)
        shadow.renderingOrder = -1
        shadow.name = "shadow"
        f.holder.addChildNode(shadow)
        return f
    }

    /// Item-card shading on its own copies of the shapes.
    private static func smooth(_ node: SCNNode) -> SCNNode {
        node.enumerateHierarchy { child, _ in
            guard let shape = child.geometry?.copy() as? SCNGeometry else { return }
            shape.materials = shape.materials.map { ToonMaterials.smoothed($0) }
            child.geometry = shape
        }
        return node
    }

    /// Locked: a dark silhouette, outline kept, no eyes. Yours: as it is.
    private func shade(_ f: Figure) {
        f.eyes.isHidden = !f.unlocked
        f.pupilTurn.isHidden = !f.unlocked
        f.figure.enumerateHierarchy { child, _ in
            guard let shape = child.geometry, child.name != "outline" else { return }
            let key = ObjectIdentifier(child)
            if !f.unlocked {
                if f.lit[key] == nil { f.lit[key] = shape.materials }
                shape.materials = shape.materials.map { _ in SkinStage.silhouette }
            } else if let lit = f.lit[key] {
                shape.materials = lit
            }
        }
    }

    private static let silhouette: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor(red: 0.36, green: 0.38, blue: 0.44, alpha: 1)
        return m
    }()

    private static let shadowMaterial: SCNMaterial = {
        let side: CGFloat = 64
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let colours = [UIColor(white: 0, alpha: 0.22).cgColor, UIColor(white: 0, alpha: 0).cgColor] as CFArray
            guard let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours,
                                        locations: [0, 1]) else { return }
            let c = CGPoint(x: side / 2, y: side / 2)
            context.cgContext.drawRadialGradient(fade, startCenter: c, startRadius: 0, endCenter: c,
                                                 endRadius: side / 2, options: [])
        }
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        return m
    }()

    // MARK: - Picking

    /// The fun bit when a skin is picked: a big spinning jump, happy eyes,
    /// stars and confetti.
    func celebrate(_ skin: Skin) {
        guard let f = figures[skin] else { return }
        f.picked = time
        f.move = -9
        f.nextMove = time + 4
        f.gladUntil = time + 2.2
        let p = f.holder.position
        let head = Float(ToonModels.figureScale * (ToonModels.domeY + 1))
        let palette = RenderPalette.confetti.map { Toon.col($0) }
        for index in 0..<26 {
            let piece = ToonModels.paper(palette[index % palette.count])
            let size = Float.random(in: 0.08...0.12)
            piece.scale = SCNVector3(size, size, size)
            scene.rootNode.addChildNode(piece)
            let angle = Double.random(in: 0..<(2 * .pi))
            let out = Double.random(in: 0.3...0.8)
            let up = Double.random(in: 2.4...3.4)
            let spin = SCNVector3(Float.random(in: -10...10), Float.random(in: -8...8), Float.random(in: -10...10))
            let life = Double.random(in: 1.1...1.5)
            let top = Double(head) + 0.1
            add(piece, life: life) { node, t in
                let s = t * life
                let drag = 3.0, gravity = 4.5
                let fade = 1 - exp(-drag * s)
                let y = max(0.02, top + (up + gravity / drag) / drag * fade - gravity / drag * s)
                node.position = SCNVector3(p.x + Float(cos(angle) * out * fade), Float(y),
                                           p.z + 0.4 + Float(sin(angle) * out * fade * 0.4))
                node.eulerAngles = SCNVector3(spin.x * Float(s), spin.y * Float(s), spin.z * Float(s))
                node.opacity = CGFloat(t < 0.7 ? 1 : 1 - (t - 0.7) / 0.3)
            }
        }
        for index in 0..<8 {
            let star = ToonModels.star(index % 2 == 0 ? Toon.h("#FFD24A") : Toon.h("#FF7FB0"))
            scene.rootNode.addChildNode(star)
            let angle = Double(index) / 8 * 2 * .pi
            add(star, life: 0.7) { node, t in
                let e = 1 - pow(1 - t, 3)
                node.position = SCNVector3(p.x + Float(cos(angle) * 0.75 * e), Float(Double(head) * 0.7 + sin(angle) * 0.6 * e), p.z + 0.5)
                let k = Float(max(0.001, (t < 0.2 ? t / 0.2 : 1 - (t - 0.2) / 0.8))) * 0.13
                node.scale = SCNVector3(k, k, k)
                node.eulerAngles = SCNVector3(0, 0, Float(4 * t))
            }
        }
    }

    private func add(_ node: SCNNode, life: Double, _ step: @escaping (SCNNode, Double) -> Void) {
        step(node, 0)
        effects.append(Effect(node: node, born: time, life: life, step: step))
    }

    // MARK: - Every frame

    /// Moves everybody on and draws the row, with the strip slid `scroll`
    /// points. Called about 30 times a second while the picker is open.
    func draw(scroll: CGFloat) {
        let now = CACurrentMediaTime()
        let dt = min(0.1, now - (lastTick ?? now))
        lastTick = now
        time += dt

        for f in figures.values {
            f.holder.position = SCNVector3(Float(f.x + scroll) * SkinStage.unit, 0, 0)
            f.holder.isHidden = abs(f.x + scroll) > viewSize.width / 2 + 60
            animate(f)
        }
        effects.removeAll { effect in
            let t = (time - effect.born) / effect.life
            guard t < 1 else {
                effect.node.removeFromParentNode()
                return true
            }
            effect.step(effect.node, t)
            return false
        }

        guard let renderer else { return }
        let pixels = CGSize(width: viewSize.width * 2, height: viewSize.height * 2)
        let image = renderer.snapshot(atTime: time, with: pixels, antialiasingMode: .multisampling2X)
        sprite.texture = SKTexture(image: image)
        sprite.size = viewSize
    }

    private static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = max(0, min(1, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    private func animate(_ f: Figure) {
        let t = time + f.phase
        // Breathing and a little hover, always.
        var y = 0.04 + 0.03 * sin(t * 2)
        var tall = 1 + 0.018 * sin(t * 2 + 1.2)
        var lean: Double = 0, nod: Double = 0, spin: Double = 0

        guard f.unlocked else {
            f.lift.position = SCNVector3(0, Float(y), 0)
            f.waddle.scale = SCNVector3(Float(1 / tall.squareRoot()), Float(tall), Float(1 / tall.squareRoot()))
            return
        }

        // Looking about: a slow wander that holds at each side; the pupils lead.
        let s = sin(t * 0.55) + 0.45 * sin(t * 1.37 + 1)
        let look = 0.45 * (s < 0 ? -1 : 1) * pow(min(1, abs(s)), 0.3)
        let s2 = sin((t + 0.25) * 0.55) + 0.45 * sin((t + 0.25) * 1.37 + 1)
        let lead = 0.45 * (s2 < 0 ? -1 : 1) * pow(min(1, abs(s2)), 0.3)

        // Its own fidget every few seconds.
        if time >= f.nextMove, time - f.picked > 2 {
            f.move = time
            f.nextMove = time + Double.random(in: 4...7)
            if f.skin == .classic { f.gladUntil = time + 1.1 }
        }
        let m = time - f.move
        switch f.skin {
        case .pickle where m < 1.0:
            // A wobbly wiggle.
            let k = exp(-3.5 * m) * sin(m * 22)
            lean = 0.2 * k
            tall *= 1 + 0.05 * k
        case .frog where m < 1.0:
            // Two quick hops.
            let hop = m < 0.45 ? m / 0.45 : (m - 0.5) / 0.45
            if hop >= 0, hop <= 1 { y += 0.32 * sin(hop * .pi) * (m < 0.45 ? 1 : 0.7) }
            tall *= 1 + 0.08 * sin(min(1, m / 1.0) * .pi * 4)
        case .punk where m < 1.2:
            // Headbanging, scowling.
            nod = 0.22 * max(0, sin(m / 1.2 * .pi * 6)) * (1 - m / 1.2 * 0.5)
        case .alien where m < 2.0:
            // Floats up and turns right round, slowly, then settles.
            let u = m / 2.0
            y += 0.3 * sin(u * .pi)
            spin = 2 * .pi * SkinStage.smoothstep(0.1, 0.9, u)
            f.extras?.eulerAngles = SCNVector3(0, 0, Float(0.25 * sin(m * 9) * (1 - u)))
        case .classic where m < 0.7:
            y += 0.18 * sin(m / 0.7 * .pi)
        default:
            f.extras?.eulerAngles = SCNVector3(0, 0, Float(0.04 * sin(t * 3)))
        }

        // Picked: crouch, a big spinning jump, a squashy landing.
        let p = time - f.picked
        if p < 0.9 {
            if p < 0.15 {
                tall *= 1 - 0.16 * sin(p / 0.15 * .pi / 2)
            } else if p < 0.72 {
                let u = (p - 0.15) / 0.57
                y += 0.65 * sin(u * .pi)
                tall *= 1.1 - 0.1 * u
                spin = 2 * .pi * SkinStage.smoothstep(0, 1, u)
            } else {
                tall *= 1 - 0.14 * sin((p - 0.72) / 0.18 * .pi)
            }
        }

        f.lift.position = SCNVector3(0, Float(y), 0)
        let wide = 1 / tall.squareRoot()
        f.waddle.scale = SCNVector3(Float(wide), Float(tall), Float(wide))
        f.waddle.eulerAngles = SCNVector3(0, 0, Float(lean))
        f.react.eulerAngles = SCNVector3(Float(nod), Float(spin), 0)
        let posing = p < 0.9 || spin != 0
        f.turn.eulerAngles = SCNVector3(0, Float(posing ? 0 : look), 0)
        f.pupilTurn.eulerAngles = SCNVector3(0, Float(posing ? 0 : (lead - look) * 0.9), 0)

        // Happy arches while glad; otherwise blinking.
        let glad = time < f.gladUntil
        f.whites.isHidden = glad
        f.pupils.isHidden = glad
        f.happy.isHidden = !glad
        let b = t.truncatingRemainder(dividingBy: 3.4)
        let blink = glad ? 1 : 1 - 0.92 * (SkinStage.smoothstep(3.1, 3.2, b) - SkinStage.smoothstep(3.2, 3.32, b))
        f.eyes.scale = SCNVector3(1, Float(blink), 1)
        f.pupilBlink.scale = SCNVector3(1, Float(blink), 1)

        if let shadow = f.holder.childNode(withName: "shadow", recursively: false) {
            let k = Float(1 / (1 + 1.2 * max(0, y - 0.04)))
            shadow.scale = SCNVector3(k, k, k)
        }
    }
}
