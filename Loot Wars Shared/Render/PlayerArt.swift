//
//  PlayerArt.swift
//  Loot Wars
//
//  The player figure, drawn in code rather than loaded from a picture.
//
//  Drawn to the same measurements as the PNGs it replaces (Player.png and the
//  PlayerCommon...Cosmic set, 292 by 562): the same green body with a round top,
//  the same domed helmet with its flat brim, the same eyes, the same even black
//  outline. What changes is that the parts are separate, so they can move on
//  their own: the eyes look where you aim and blink, and the helmet knocks when
//  you are hit. A new helmet simply swaps in.
//
//  Every texture is made once and shared by every figure on the map.
//
//  To go back to the pictures, set `enabled` to false. Nothing else changes.
//

import SpriteKit
import UIKit

enum PlayerArt {

    /// Drawn figures, or the PNGs. One switch for the whole game.
    static let enabled = true

    // MARK: - Measurements, in canvas pixels (y down), off the original art

    static let canvas = CGSize(width: 292, height: 562)
    private static let line: CGFloat = 23.5

    /// The body's outline runs down the middle of the black, so these are the
    /// centres of the stroke, not its edges.
    private static let bodyLeft: CGFloat = 34.5
    private static let bodyRight: CGFloat = 257.5
    private static let bodyBottom: CGFloat = 545.5
    private static let domeCentreY: CGFloat = 133
    private static var domeRadius: CGFloat { (bodyRight - bodyLeft) / 2 }

    static let helmetCentre = CGPoint(x: 145, y: 145)
    private static let helmetRadius: CGFloat = 129.25
    /// The helmet's own canvas: the top of the figure's, cut below the brim.
    static let helmetCanvasHeight: CGFloat = 164

    static let eyeXs: [CGFloat] = [116.5, 210.5]
    static let eyeYBare: CGFloat = 199
    static let eyeYHelmet: CGFloat = 208
    static let eyeDiameter: CGFloat = 58
    static let pupilDiameter: CGFloat = 17
    /// Where the pupils rest, ahead of the middle of the eye, and how far they
    /// can travel from the middle before they would leave the white.
    static let pupilRest: CGFloat = 9.5
    static let pupilReach = CGSize(width: 12, height: 10)

    // MARK: - Colours

    static let bodyColour = UIColor(red: 61 / 255, green: 161 / 255, blue: 125 / 255, alpha: 1)

    static func colour(of tier: HelmetTier) -> UIColor {
        func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor {
            UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1)
        }
        switch tier {
        case .none:      return bodyColour
        case .common:    return rgb(255, 196, 99)
        case .epic:      return rgb(189, 234, 116)
        case .legendary: return rgb(106, 178, 255)
        case .mythical:  return rgb(159, 121, 255)
        case .cosmic:    return rgb(80, 89, 161)
        }
    }

    // MARK: - Textures

    static let body: SKTexture = draw(canvas) { _ in
        let path = UIBezierPath()
        path.move(to: CGPoint(x: bodyLeft, y: bodyBottom))
        path.addLine(to: CGPoint(x: bodyLeft, y: domeCentreY))
        path.addArc(withCenter: CGPoint(x: (bodyLeft + bodyRight) / 2, y: domeCentreY),
                    radius: domeRadius, startAngle: .pi, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: bodyRight, y: bodyBottom))
        path.close()
        outlined(path, fill: bodyColour)
    }

    private static var helmets: [HelmetTier: SKTexture] = [:]

    /// The helmet for a tier, or nil for a bare head.
    static func helmet(_ tier: HelmetTier) -> SKTexture? {
        guard tier != .none else { return nil }
        if let made = helmets[tier] { return made }

        let made = draw(CGSize(width: canvas.width, height: helmetCanvasHeight)) { _ in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: helmetCentre.x - helmetRadius, y: helmetCentre.y))
            path.addArc(withCenter: helmetCentre, radius: helmetRadius,
                        startAngle: .pi, endAngle: 0, clockwise: true)
            path.close()
            outlined(path, fill: colour(of: tier))
        }
        helmets[tier] = made
        return made
    }

    // MARK: - Skins (Dec 2026)

    /// The canvas a skin's head extras are drawn on, in the figure's own canvas
    /// pixels (y down): wider than the body and reaching above it, so ears,
    /// antennae, horns and gills have room. Skin<Name>Back and Skin<Name>Front
    /// are both this size; the body art is the figure's canvas, as Classic is.
    static let headCanvas = CGRect(x: -70, y: -110, width: 432, height: 420)

    private static var skinTextures: [String: SKTexture] = [:]

    private static func skinAsset(_ name: String) -> SKTexture {
        if let made = skinTextures[name] { return made }
        let made = SKTexture(imageNamed: name)
        made.usesMipmaps = true
        skinTextures[name] = made
        return made
    }

    /// The body, painted. Classic is the one drawn above.
    static func bodyTexture(for skin: Skin) -> SKTexture {
        guard let name = skin.assetName else { return body }
        return skinAsset(name)
    }

    /// What sits behind the head - ears, antennae, a stem - or nil.
    static func backTexture(for skin: Skin) -> SKTexture? {
        guard skin.hasBack, let name = skin.assetName else { return nil }
        return skinAsset(name + "Back")
    }

    /// What sits in front of it - the cactus flower - or nil.
    static func frontTexture(for skin: Skin) -> SKTexture? {
        guard skin.hasFront, let name = skin.assetName else { return nil }
        return skinAsset(name + "Front")
    }

    /// Where a skin's eyes go, across the canvas, and how big. Two as always,
    /// except the alien's one big one (Heath: "make the alien 1 eye").
    static func eyes(for skin: Skin) -> [(x: CGFloat, diameter: CGFloat)] {
        skin == .alien ? [(x: 160, diameter: 92)] : eyeXs.map { (x: $0, diameter: eyeDiameter) }
    }

    /// The colour an angry lid is painted, which is the body's own so it reads
    /// as a brow drawn down rather than as a patch.
    static func lidColour(for skin: Skin) -> UIColor {
        UIColor(red: 0x3A / 255, green: 0x96 / 255, blue: 0x60 / 255, alpha: 1)
    }

    /// The side of an angry lid's square texture: the eye with room round it
    /// for the brow to run a little past the white.
    static let lidSide: CGFloat = eyeDiameter + 24

    private static var lids: [String: SKTexture] = [:]

    /// An angry lid (Dec 2026): the top of the eye covered in the body's colour
    /// down to a slanting edge, low at the inner corner - the side towards the
    /// other eye - and high at the outer, so the pair scowls. No brow line on
    /// it (Heath: "make the dinos eyes not have the black eye brow line"). Sits
    /// over the white and the pupil, inside the eye's own node, so it blinks
    /// and turns with it.
    static func angryLid(for skin: Skin, innerOnRight: Bool) -> SKTexture {
        let key = skin.rawValue + (innerOnRight ? "R" : "L")
        if let made = lids[key] { return made }

        let side = lidSide
        let centre = side / 2
        let radius = eyeDiameter / 2
        let outerY = centre - radius * 0.55
        let innerY = centre - radius * 0.02
        let leftY = innerOnRight ? outerY : innerY
        let rightY = innerOnRight ? innerY : outerY
        let left = centre - radius - 4
        let right = centre + radius + 4

        let made = draw(CGSize(width: side, height: side)) { context in
            // Images run top-down: the lid is everything above the brow line,
            // kept to the eye so it never paints over the body's pattern.
            context.cgContext.saveGState()
            UIBezierPath(ovalIn: CGRect(x: centre - radius - 2, y: centre - radius - 2,
                                        width: (radius + 2) * 2, height: (radius + 2) * 2)).addClip()
            let lid = UIBezierPath()
            lid.move(to: CGPoint(x: left, y: centre - radius - 6))
            lid.addLine(to: CGPoint(x: right, y: centre - radius - 6))
            lid.addLine(to: CGPoint(x: right, y: rightY))
            lid.addLine(to: CGPoint(x: left, y: leftY))
            lid.close()
            lidColour(for: skin).setFill()
            lid.fill()
            context.cgContext.restoreGState()
        }
        lids[key] = made
        return made
    }

    /// A still figure in a skin, for the menu and the results: body, head
    /// extras and open eyes, no helmet. `height` is the body's, in points, and
    /// the node is centred on the body.
    static func preview(of skin: Skin, height: CGFloat) -> SKNode {
        let root = SKNode()
        let k = height / canvas.height

        /// A canvas point (y down) as a position from the body's middle.
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: (x - canvas.width / 2) * k, y: (canvas.height / 2 - y) * k)
        }

        let body = SKSpriteNode(texture: bodyTexture(for: skin),
                                size: CGSize(width: canvas.width * k, height: height))
        root.addChild(body)

        let headSize = CGSize(width: headCanvas.width * k, height: headCanvas.height * k)
        if let back = backTexture(for: skin) {
            let layer = SKSpriteNode(texture: back, size: headSize)
            layer.position = at(headCanvas.midX, headCanvas.midY)
            layer.zPosition = -0.01
            root.addChild(layer)
        }
        if let front = frontTexture(for: skin) {
            let layer = SKSpriteNode(texture: front, size: headSize)
            layer.position = at(headCanvas.midX, headCanvas.midY)
            layer.zPosition = 0.01
            root.addChild(layer)
        }

        for (index, eye) in eyes(for: skin).enumerated() {
            let s = eye.diameter / eyeDiameter
            let white = SKSpriteNode(texture: eyeWhite,
                                     size: CGSize(width: (eyeDiameter + 4) * s * k,
                                                  height: (eyeDiameter + 4) * s * k))
            white.position = at(eye.x, eyeYBare)
            white.zPosition = 0.02
            root.addChild(white)

            let pupil = SKSpriteNode(texture: self.pupil,
                                     size: CGSize(width: (pupilDiameter + 4) * s * k,
                                                  height: (pupilDiameter + 4) * s * k))
            pupil.position = at(eye.x + pupilRest * s, eyeYBare)
            pupil.zPosition = 0.03
            root.addChild(pupil)

            if skin.angryEyes {
                let lid = SKSpriteNode(texture: angryLid(for: skin, innerOnRight: index == 0),
                                       size: CGSize(width: lidSide * s * k, height: lidSide * s * k))
                lid.position = at(eye.x, eyeYBare)
                lid.zPosition = 0.04
                root.addChild(lid)
            }
        }
        return root
    }

    static let eyeWhite: SKTexture = disc(diameter: eyeDiameter, colour: .white)
    static let pupil: SKTexture = disc(diameter: pupilDiameter, colour: .black)

    /// A happy eye: a black arch, the ^ of a closed smiling eye, drawn in the
    /// eye's own square so it swaps in for the white and pupil without moving.
    static let happyEye: SKTexture = {
        let pad: CGFloat = 2
        let side = eyeDiameter + pad * 2
        return draw(CGSize(width: side, height: side)) { _ in
            // y runs DOWN here, so going clockwise from the left to the right
            // passes over the top.
            let arch = UIBezierPath(arcCenter: CGPoint(x: side / 2, y: side * 0.66),
                                    radius: eyeDiameter * 0.38,
                                    startAngle: .pi, endAngle: 0, clockwise: true)
            arch.lineWidth = line * 0.62
            arch.lineCapStyle = .round
            UIColor.black.setStroke()
            arch.stroke()
        }
    }()

    private static func disc(diameter: CGFloat, colour: UIColor) -> SKTexture {
        let pad: CGFloat = 2
        return draw(CGSize(width: diameter + pad * 2, height: diameter + pad * 2)) { _ in
            colour.setFill()
            UIBezierPath(ovalIn: CGRect(x: pad, y: pad, width: diameter, height: diameter)).fill()
        }
    }

    private static func outlined(_ path: UIBezierPath, fill: UIColor) {
        fill.setFill()
        path.fill()
        UIColor.black.setStroke()
        path.lineWidth = line
        path.lineJoinStyle = .miter
        path.stroke()
    }

    private static func draw(_ size: CGSize,
                             _ actions: @escaping (UIGraphicsImageRendererContext) -> Void) -> SKTexture {
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image(actions: actions)
        let texture = SKTexture(image: image)
        texture.usesMipmaps = true
        return texture
    }
}

/// The moving parts on one figure, hung off its sprite. The sprite itself is
/// the body; its mirror (xScale) flips the parts with it, so the eyes always
/// sit towards the way the figure faces.
final class PlayerFigure {

    static let helmetName = "helmet"

    let helmet = SKSpriteNode()
    /// What the figure is wearing (Dec 2026) - see Skin.
    let skin: Skin
    /// The skin's ears, antennae and the like, behind and in front of the head.
    /// Hidden under a helmet - Heath chose "hide under helmet".
    private(set) var headLayers: [SKSpriteNode] = []
    private let eyeLine = SKNode()
    private var eyes: [SKNode] = []
    private var pupils: [SKSpriteNode] = []
    private var whites: [SKSpriteNode] = []
    private var happies: [SKSpriteNode] = []
    /// Punk's angry lids, if any - put away while the eyes are happy.
    private var lids: [SKSpriteNode] = []
    /// Each eye's size against the usual one: 1, except the alien's big eye.
    private var eyeScales: [CGFloat] = []

    private let kx: CGFloat
    private let ky: CGFloat
    private(set) var tier: HelmetTier = .none

    /// Where the helmet sits on the head. It only ever moves UP from here,
    /// never down, so it can never come down over the eyes.
    private var helmetRest = CGPoint.zero

    /// Where the pupils are now, in canvas pixels from the middle of the eye.
    private var gaze = CGPoint(x: PlayerArt.pupilRest, y: 0)

    init(on sprite: SKSpriteNode, skin: Skin = .classic) {
        kx = sprite.size.width / PlayerArt.canvas.width
        ky = sprite.size.height / PlayerArt.canvas.height
        self.skin = skin
        sprite.texture = PlayerArt.bodyTexture(for: skin)

        sprite.addChild(eyeLine)
        eyeLine.zPosition = 0.01

        for (index, spec) in PlayerArt.eyes(for: skin).enumerated() {
            let s = spec.diameter / PlayerArt.eyeDiameter
            let eye = SKNode()
            eye.position = CGPoint(x: (spec.x - PlayerArt.canvas.width / 2) * kx, y: 0)
            eyeLine.addChild(eye)

            let white = SKSpriteNode(texture: PlayerArt.eyeWhite,
                                     size: CGSize(width: (PlayerArt.eyeDiameter + 4) * s * kx,
                                                  height: (PlayerArt.eyeDiameter + 4) * s * ky))
            eye.addChild(white)

            let pupil = SKSpriteNode(texture: PlayerArt.pupil,
                                     size: CGSize(width: (PlayerArt.pupilDiameter + 4) * s * kx,
                                                  height: (PlayerArt.pupilDiameter + 4) * s * ky))
            pupil.zPosition = 0.001
            eye.addChild(pupil)

            let happy = SKSpriteNode(texture: PlayerArt.happyEye,
                                     size: CGSize(width: (PlayerArt.eyeDiameter + 4) * s * kx,
                                                  height: (PlayerArt.eyeDiameter + 4) * s * ky))
            happy.zPosition = 0.002
            happy.isHidden = true
            eye.addChild(happy)

            if skin.angryEyes {
                let lid = SKSpriteNode(texture: PlayerArt.angryLid(for: skin, innerOnRight: index == 0),
                                       size: CGSize(width: PlayerArt.lidSide * s * kx,
                                                    height: PlayerArt.lidSide * s * ky))
                lid.zPosition = 0.0015
                eye.addChild(lid)
                lids.append(lid)
            }

            eyes.append(eye)
            pupils.append(pupil)
            whites.append(white)
            happies.append(happy)
            eyeScales.append(s)
        }
        placePupils()

        // The skin's extras, on their own wider canvas - see PlayerArt.headCanvas.
        // The back sits just under the body, so the body's outline runs across
        // the roots of the ears the way it does in the art.
        let head = PlayerArt.headCanvas
        let headSize = CGSize(width: head.width * kx, height: head.height * ky)
        let headCentre = CGPoint(x: (head.midX - PlayerArt.canvas.width / 2) * kx,
                                 y: (PlayerArt.canvas.height - head.midY) * ky)
        let extras: [(SKTexture?, CGFloat)] = [(PlayerArt.backTexture(for: skin), -0.01),
                                               (PlayerArt.frontTexture(for: skin), 0.005)]
        for case let (texture?, z) in extras {
            let layer = SKSpriteNode(texture: texture, size: headSize)
            layer.position = headCentre
            layer.zPosition = z
            sprite.addChild(layer)
            headLayers.append(layer)
        }

        helmet.name = PlayerFigure.helmetName
        // Pinned at the middle of the brim, so any tilt pivots there and the
        // brim never swings down over the eyes.
        let brim = PlayerArt.helmetCentre.y
        helmet.anchorPoint = CGPoint(x: 0.5, y: (PlayerArt.helmetCanvasHeight - brim)
                                                / PlayerArt.helmetCanvasHeight)
        helmet.size = CGSize(width: PlayerArt.canvas.width * kx,
                             height: PlayerArt.helmetCanvasHeight * ky)
        helmetRest = CGPoint(x: 0, y: (PlayerArt.canvas.height - brim) * ky)
        helmet.position = helmetRest
        helmet.zPosition = 0.02
        sprite.addChild(helmet)

        setHelmet(.none)
        startBlinking()
    }

    // MARK: - Dressing

    func setHelmet(_ tier: HelmetTier) {
        self.tier = tier
        helmet.texture = PlayerArt.helmet(tier)
        helmet.isHidden = tier == .none
        helmet.removeAction(forKey: "clank")
        helmet.position = helmetRest
        helmet.zRotation = 0
        helmet.setScale(1)
        helmet.alpha = 1
        helmet.colorBlendFactor = 0
        // Ears and antennae go under a helmet, and come back without one.
        for layer in headLayers { layer.isHidden = tier != .none }

        // The eyes sit a little lower under a brim, as they do in the art.
        let y = tier == .none ? PlayerArt.eyeYBare : PlayerArt.eyeYHelmet
        eyeLine.position = CGPoint(x: 0, y: (PlayerArt.canvas.height - y) * ky)
    }

    // MARK: - Moving every frame

    /// Turns the eyes towards a direction in the figure's own space, where +x
    /// is the way it faces. Eased rather than snapped, so a quick turn reads as
    /// a glance.
    func look(towards direction: CGVector, dt: TimeInterval) {
        let length = (direction.dx * direction.dx + direction.dy * direction.dy).squareRoot()
        let target: CGPoint
        if length > 0.01 {
            target = CGPoint(x: direction.dx / length * PlayerArt.pupilReach.width,
                             y: direction.dy / length * PlayerArt.pupilReach.height)
        } else {
            target = CGPoint(x: PlayerArt.pupilRest, y: 0)
        }
        let ease = CGFloat(1 - exp(-dt * 14))
        gaze.x += (target.x - gaze.x) * ease
        gaze.y += (target.y - gaze.y) * ease
        placePupils()
    }

    private func placePupils() {
        for (pupil, s) in zip(pupils, eyeScales) {
            pupil.position = CGPoint(x: gaze.x * kx * s, y: gaze.y * ky * s)
        }
    }

    // MARK: - Moments

    /// A better helmet going on (Nov 2026): it drops onto the head from above,
    /// lands with a squash and springs back to shape. `weight` 0...1 makes the
    /// rarer ones fall from higher and land harder.
    func equipHelmet(weight: CGFloat) {
        guard tier != .none else { return }
        helmet.removeAction(forKey: "clank")
        helmet.zRotation = 0
        // Smaller and calmer than it was (Nov 2026): Heath, "the helmets are
        // still looking too big when first getting equipped".
        helmet.setScale(1.06)
        helmet.alpha = 0
        helmet.position = CGPoint(x: helmetRest.x, y: helmetRest.y + (50 + 40 * weight) * ky)
        // No tint, flash or glow (Nov 2026): a rarity tint read darker, a
        // white flash and halo did not feel right either. Heath chose "keep it
        // minimal" - the drop and the squash are the moment.
        helmet.colorBlendFactor = 0
        let squash = 0.05 + 0.03 * weight
        helmet.run(.sequence([
            .group([.fadeIn(withDuration: 0.06),
                    Motion.eased(.move(to: helmetRest, duration: 0.16), Motion.cubicIn),
                    Motion.eased(.scale(to: 1, duration: 0.16), Motion.cubicIn)]),
            Motion.eased(.scaleX(to: 1 + squash, y: 1 - squash, duration: 0.05), Motion.cubicOut),
            Motion.eased(.scaleX(to: 1, y: 1, duration: 0.28)) { Motion.backOut($0, overshoot: 1.6) }
        ]), withKey: "clank")
        cheer()
    }

    /// Hit: the helmet knocks up off the head and drops back, with a slight
    /// tilt about its brim. Up, never down, so it stays clear of the eyes.
    func flinch() {
        helmet.removeAction(forKey: "clank")
        helmet.position = helmetRest
        helmet.zRotation = 0
        // Back to its own size and fully shown: a hit landing mid-way through
        // the equip drop used to stop it squashed or still swollen - the
        // "funky" Cosmic helmet (Nov 2026).
        helmet.setScale(1)
        helmet.alpha = 1
        let knock = CGFloat(18) * ky
        helmet.run(.sequence([
            .group([.moveTo(y: helmetRest.y + knock, duration: 0.05),
                    .rotate(toAngle: -0.08, duration: 0.05)]),
            .group([.moveTo(y: helmetRest.y, duration: 0.12),
                    .rotate(toAngle: 0, duration: 0.12)])
        ]), withKey: "clank")
    }

    /// A happy moment: the eyes close into happy arches briefly, popping in
    /// a little big, then open again. No blinking while they are shut - a blink
    /// squashing a smile reads as a wince.
    func cheer() {
        eyeLine.removeAction(forKey: "blink")
        eyeLine.removeAction(forKey: "cheer")
        eyeLine.yScale = 1

        let show = SKAction.run { [weak self] in
            guard let self else { return }
            for white in self.whites { white.isHidden = true }
            for pupil in self.pupils { pupil.isHidden = true }
            for lid in self.lids { lid.isHidden = true }
            for happy in self.happies {
                happy.isHidden = false
                happy.removeAllActions()
                happy.setScale(0.6)
                happy.run(.sequence([.scale(to: 1.15, duration: 0.09),
                                     .scale(to: 1, duration: 0.12)]))
            }
        }
        let hide = SKAction.run { [weak self] in
            guard let self else { return }
            for white in self.whites { white.isHidden = false }
            for pupil in self.pupils { pupil.isHidden = false }
            for lid in self.lids { lid.isHidden = false }
            for happy in self.happies { happy.isHidden = true }
            self.startBlinking()
        }
        eyeLine.run(.sequence([show, .wait(forDuration: 0.55), hide]), withKey: "cheer")
    }

    /// The win (Nov 2026): happy eyes that STAY shut, for the victory dance -
    /// see ActorRenderer.celebrate. No blinking; nothing opens them again.
    func beam() {
        eyeLine.removeAction(forKey: "blink")
        eyeLine.removeAction(forKey: "cheer")
        eyeLine.yScale = 1
        for white in whites { white.isHidden = true }
        for pupil in pupils { pupil.isHidden = true }
        for lid in lids { lid.isHidden = true }
        for happy in happies {
            happy.isHidden = false
            happy.removeAllActions()
            happy.setScale(0.6)
            happy.run(.sequence([.scale(to: 1.2, duration: 0.1),
                                 .scale(to: 1, duration: 0.14)]))
        }
    }

    /// Opens the eyes again after beam() - for the win replay, which shows
    /// the moment before anybody was celebrating (Nov 2026).
    func unbeam() {
        for white in whites { white.isHidden = false }
        for pupil in pupils { pupil.isHidden = false }
        for lid in lids { lid.isHidden = false }
        for happy in happies { happy.isHidden = true }
        startBlinking()
    }

    /// A blink every few seconds, at its own random pace, so a crowd of figures
    /// never blinks together.
    private func startBlinking() {
        let blink = SKAction.sequence([.scaleY(to: 0.1, duration: 0.05),
                                       .scaleY(to: 1, duration: 0.07)])
        eyeLine.run(.repeatForever(.sequence([
            .wait(forDuration: 3.4, withRange: 3),
            blink,
            // Now and then, a double blink.
            .wait(forDuration: 0.12, withRange: 0.1)
        ])), withKey: "blink")
    }
}
