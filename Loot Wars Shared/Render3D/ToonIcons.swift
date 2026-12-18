//
//  ToonIcons.swift
//  Loot Wars
//
//  The 3D items as flat pictures (Dec 2026), for the hotbar, the shop, the
//  buttons and the token counter in a 3D match - the front-on renders from the
//  HTML (icon_front.html): straight on, orthographic, the same toon light and
//  outline, the power-ups untilted, the chest turned a little. Each is rendered
//  once off screen, cropped to the item, and kept.
//
//  ItemArt hands these out instead of the 2D art while a 3D match is on; in 2D
//  and in the menus nothing changes.
//

import Foundation
import Metal
import simd
import SceneKit
import SpriteKit
import UIKit

enum ToonIcons {

    private static var cache: [Pickup: SKTexture] = [:]
    private static var renderer: SCNRenderer?
    private static let scene = SCNScene()
    private static let camera = SCNNode()

    /// Pixels square each picture is rendered at, before cropping.
    private static let pixels: CGFloat = 256

    /// The HTML icons used a 0.03 outline; the builder's width is Toon.line / scale.
    private static let outlineScale: Float = Toon.line / 0.03

    /// The 3D picture of a pickup, or nil for anything with no 3D model (it then
    /// keeps its 2D art).
    static func texture(for pickup: Pickup) -> SKTexture? {
        let key: Pickup
        if case .token(let value) = pickup {
            key = .token(value >= GameConfig.Arcade.goldenValue ? GameConfig.Arcade.goldenValue : 1)
        } else {
            key = pickup
        }
        if let made = cache[key] { return made }
        guard let image = render(key) else { return nil }
        let texture = SKTexture(image: image)
        texture.usesMipmaps = true
        cache[key] = texture
        return texture
    }

    /// The ticket, for the token counter.
    static func token() -> SKTexture {
        texture(for: .token(1)) ?? SKTexture(imageNamed: "Token")
    }

    /// Every picture a match can need, rendered up front (under the intro cover).
    static func prepare() {
        var all: [Pickup] = [.token(1)]
        for tier in HelmetTier.allCases where tier != .none { all.append(.item(.helmet(tier))) }
        for tier in BlasterTier.allCases { all.append(.item(.blaster(tier))) }
        for perk in Perk.allCases { all.append(.item(.perk(perk))) }
        let others: [ItemType] = [.bomb, .stink, .foam, .fireworks, .bandage, .medkit, .chest, .arcade(.full), .arcade(.mini),
                                  .turret, .spikes, .sticky]
        for type in others { all.append(.item(type)) }
        for pickup in all { _ = texture(for: pickup) }
    }

    // MARK: - Models, as icon_front.html built them

    private static func build(_ pickup: Pickup, _ g: TG) -> Bool {
        switch pickup {
        case .token(let value):
            ToonModels.ticket(g.sub(Toon.X(F3(0, 0, 0), F3(0, 0, -8), 1)),
                              golden: value >= GameConfig.Arcade.goldenValue)
            return true
        case .item(let type):
            switch type {
            case .helmet(let tier):
                let shown = tier == .none ? HelmetTier.common : tier
                ToonModels.helmetItem(Toon.col(PlayerArt.colour(of: shown)), g)
            case .blaster(let tier):
                ToonModels.gunItem(tier, g, line: gunLine)
            case .bomb:
                ToonModels.bombItem(g)
            case .stink:
                ToonModels.stinkItem(g)
            case .foam:
                ToonModels.foamItem(g)
            case .fireworks:
                ToonModels.fireworkItem(g)
            case .popper:
                ToonModels.popperItem(g)
            case .bandage:
                ToonModels.bandageItem(g)
            case .medkit:
                ToonModels.medkitItem(g)
            case .perk(.overdrive):
                ToonModels.discoItem(ToonModels.discoSilver, ToonModels.IC.grey, Toon.h("#3C4252"), g, picture: true)
            case .perk(.ultimate):
                ToonModels.discoItem(ToonModels.discoMythic, ToonModels.IC.yellow, Toon.h("#3E2C72"), g, picture: true)
            case .perk(let perk):
                ToonModels.candy(ToonModels.candyColour(perk), g, tilted: false)
            case .chest:
                ToonModels.chest(g.sub(Toon.X(F3(0, 0, 0), F3(0, -18, 0), 1)), scale: 1)
            case .turret:
                let team = ItemArt.viewer ?? TeamID.all[0]
                let view = g.sub(Toon.X(F3(0, 0, 0), F3(18, -28, 0), 1))
                ToonModels.addTurretBase(view, team)
                ToonModels.addTurretHead(view.sub(Toon.X(F3(0, 0.82, 0), F3(0, 30, 0), 1)), team)
            case .reinforce:
                ToonModels.reinforceItem(g.sub(Toon.X(F3(0, -0.3, 0), F3(24, -32, 0), 1.25)), ItemArt.viewer ?? TeamID.all[0])
            case .wall:
                ToonModels.wallItem(g.sub(Toon.X(F3(0, -0.3, 0), F3(24, -32, 0), 1.25)))
            case .sticky:
                ToonModels.addStickyGoo(g.sub(Toon.X(F3(0, 0, 0), F3(38, -20, 0), 1)))
            case .spikes:
                let team = ItemArt.viewer ?? TeamID.all[0]
                let view = g.sub(Toon.X(F3(0, 0, 0), F3(38, -20, 0), 1))
                ToonModels.addSpikePlate(view, team)
                ToonModels.addSpikeTeeth(view)
            case .arcade(.mini):
                // The kiosk you can put in your base (Dec 2026).
                let view = g.sub(Toon.X(F3(0, 0, 0), F3(0, -18, 0), 1))
                ToonModels.addKiosk(view)
                ToonModels.kioskPictureFlair(view)
            case .arcade:
                ToonModels.arcade(g.sub(Toon.X(F3(0, 0, 0), F3(0, -18, 0), 1)), scale: 1)
            default:
                return false
            }
            return true
        }
    }

    // MARK: - Rendering

    private static func setUp() -> SCNRenderer? {
        if let made = renderer { return made }
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let made = SCNRenderer(device: device, options: nil)
        scene.background.contents = UIColor.clear
        let lens = SCNCamera()
        lens.usesOrthographicProjection = true
        lens.zNear = 1
        lens.zFar = 60
        camera.camera = lens
        scene.rootNode.addChildNode(camera)
        made.scene = scene
        made.pointOfView = camera
        renderer = made
        return made
    }

    private static var looks: [String: SKTexture] = [:]

    /// A helmet's picture looking left, ahead and right - the hotbar's
    /// helmet glances about now and then (Dec 2026).
    static func helmetLooks(_ tier: HelmetTier) -> [SKTexture]? {
        let shown = tier == .none ? HelmetTier.common : tier
        guard let ahead = texture(for: .item(.helmet(shown))) else { return nil }
        var frames: [SKTexture] = []
        for look: Float in [-1, 0, 1] {
            if look == 0 {
                frames.append(ahead)
                continue
            }
            let key = "\(shown)-\(look)"
            if let made = looks[key] {
                frames.append(made)
                continue
            }
            guard let image = snapshot({ root in
                ToonModels.helmetItem(Toon.col(PlayerArt.colour(of: shown)), posed(root, for: .item(.helmet(shown))), look: look)
            }) else { return nil }
            let made = SKTexture(image: image)
            made.usesMipmaps = true
            looks[key] = made
            frames.append(made)
        }
        return frames
    }

    // MARK: - A disco ball turning (Dec 2026)

    /// "disco balls should rotate around like a real disco ball in the item
    /// card", then "really slow and subtle and high FPS". The ball itself
    /// turns in 3D on its own leaning axis - its cap with it - while the
    /// sparkles stay put, drawn off screen at the still picture's exact
    /// framing and size, so it sits where the picture did. One render per
    /// ball per frame, however many cards are showing it.
    private final class Turner {
        let renderer: SCNRenderer
        let spinner: SCNNode
        let pixels: CGSize
        var stamp: Double = -1
        var texture: SKTexture?
        init(renderer: SCNRenderer, spinner: SCNNode, pixels: CGSize) {
            self.renderer = renderer
            self.spinner = spinner
            self.pixels = pixels
        }
    }
    private static var turners: [Bool: Turner] = [:]
    /// Seconds for one whole turn.
    static let discoTurn: Double = 32

    /// Whether this item's picture turns.
    static func turns(_ type: ItemType) -> Bool {
        switch type {
        case .perk(.overdrive), .perk(.ultimate): return true
        default: return false
        }
    }

    /// The turning disco ball's picture at `time`, nil for anything else.
    static func discoFrame(_ type: ItemType, at time: Double) -> SKTexture? {
        let mythical: Bool
        switch type {
        case .perk(.overdrive): mythical = false
        case .perk(.ultimate): mythical = true
        default: return nil
        }
        guard let turner = turners[mythical] ?? makeTurner(type, mythical: mythical) else { return nil }
        turners[mythical] = turner
        if abs(time - turner.stamp) < 0.012, let made = turner.texture { return made }
        turner.stamp = time
        let angle = (time.truncatingRemainder(dividingBy: discoTurn)) / discoTurn * 2 * .pi
        turner.spinner.eulerAngles = SCNVector3(0, Float(angle), 0)
        let image = turner.renderer.snapshot(atTime: 0, with: turner.pixels, antialiasingMode: .multisampling4X)
        let texture = SKTexture(image: image)
        turner.texture = texture
        return texture
    }

    private static func discoBuild(_ g: TG, mythical: Bool, parts: ToonModels.DiscoParts) {
        if mythical {
            ToonModels.discoItem(ToonModels.discoMythic, ToonModels.IC.yellow, Toon.h("#3E2C72"), g,
                                 picture: true, parts: parts)
        } else {
            ToonModels.discoItem(ToonModels.discoSilver, ToonModels.IC.grey, Toon.h("#3C4252"), g,
                                 picture: true, parts: parts)
        }
    }

    private static func smoothedNode(_ builder: ToonBuilder) -> SCNNode {
        let node = builder.node(castsShadow: false)
        node.enumerateHierarchy { child, _ in
            guard let geometry = child.geometry else { return }
            geometry.materials = geometry.materials.map { ToonMaterials.smoothed($0) }
        }
        return node
    }

    private static func makeTurner(_ type: ItemType, mythical: Bool) -> Turner? {
        // The still picture, drawn again only to learn its framing and crop.
        guard snapshot({ root in discoBuild(posed(root, for: .item(type)), mythical: mythical, parts: .all) }) != nil,
              let frame = lastFrame, let crop = lastCrop,
              let device = MTLCreateSystemDefaultDevice() else { return nil }

        let scene = SCNScene()
        scene.background.contents = UIColor.clear

        // The ball and its cap, turning about the ball's own axis, leant as
        // the picture leans it.
        let lean = SCNNode()
        lean.simdTransform = Toon.X(F3(0, 0, 0), discoLean, 1)
        let spinner = SCNNode()
        let ball = ToonBuilder(scale: outlineScale)
        discoBuild(ball.root, mythical: mythical, parts: .ball)
        spinner.addChildNode(smoothedNode(ball))
        lean.addChildNode(spinner)
        scene.rootNode.addChildNode(lean)

        // The sparkles, still.
        let sparkles = ToonBuilder(scale: outlineScale)
        discoBuild(posed(sparkles.root, for: .item(type)), mythical: mythical, parts: .sparkles)
        scene.rootNode.addChildNode(smoothedNode(sparkles))

        // The still's camera, narrowed to the part of it the crop kept.
        let side = Float(pixels)
        let midX = Float(crop.midX), midY = Float(crop.midY)
        let lens = SCNCamera()
        lens.usesOrthographicProjection = true
        lens.zNear = 1
        lens.zFar = 60
        lens.orthographicScale = Double(frame.half * Float(crop.height) / side)
        let eye = SCNNode()
        eye.camera = lens
        eye.position = SCNVector3(frame.cx + (midX - side / 2) / (side / 2) * frame.half,
                                  frame.cy - (midY - side / 2) / (side / 2) * frame.half, 20)
        scene.rootNode.addChildNode(eye)

        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = eye
        renderer.autoenablesDefaultLighting = false
        return Turner(renderer: renderer, spinner: spinner,
                      pixels: CGSize(width: crop.width.rounded(), height: crop.height.rounded()))
    }

    /// The framing and crop of the last picture taken - for the turner.
    private static var lastFrame: (cx: Float, cy: Float, half: Float)?
    private static var lastCrop: CGRect?

    private static var crate: SKTexture?

    /// The golden supply crate, turned a little - for the supply compass.
    static func supplyCrate() -> SKTexture? {
        if let made = crate { return made }
        guard let image = snapshot({ root in
            ToonModels.esky(root.sub(Toon.X(F3(0, 0, 0), F3(14, -20, 0), 1)), kind: .supply, scale: 1)
        }) else { return nil }
        let texture = SKTexture(image: image)
        texture.usesMipmaps = true
        crate = texture
        return texture
    }

    private static var trophies: [Int: SKTexture] = [:]

    /// The results card's trophy as a 3D picture (Dec 2026): a plain cup on a
    /// stem and a dark plinth, in gold, silver or bronze, turned a little.
    static func trophy(place: Int) -> SKTexture? {
        let place = min(max(place, 0), 2)
        if let made = trophies[place] { return made }
        // The 2D trophy's own shapes and colours (ResultsNode.trophyTexture),
        // drawn round: 1 unit = 100 of its 128 px, the base's foot at y = 0.
        let colours: [(face: Col, shade: Col)] = [
            (Col(1.00, 0.76, 0.10), Col(0.89, 0.60, 0.00)),   // gold
            (Col(0.80, 0.84, 0.89), Col(0.60, 0.66, 0.73)),   // silver
            (Col(0.88, 0.58, 0.33), Col(0.73, 0.44, 0.22))    // bronze
        ]
        let face = colours[place].face, shade = colours[place].shade
        func bezier(_ p0: F2, _ p1: F2, _ p2: F2, _ p3: F2, _ t: Float) -> F2 {
            let u = 1 - t
            let a = p0 * (u * u * u) + p1 * (3 * u * u * t)
            return a + p2 * (3 * u * t * t) + p3 * (t * t * t)
        }
        let image = snapshot { root in
            let g = root.sub(Toon.X(F3(0, 0, 0), F3(10, -14, 0), 1))
            // Base and stem.
            g.add(Toon.rbox(0.56, 0.18, 0.36, 0.06, 8), Toon.X(F3(0, 0.09, 0)), face)
            g.add(Toon.rcyl(0.08, 0.24, 0.02, 20, 4), Toon.X(F3(0, 0.27, 0)), face)
            // The cup: straight sides, then a curve down to the stem.
            var cup: [F2] = []
            for k in 0...10 {
                cup.append(bezier(F2(0, 0.34), F2(0.18, 0.34), F2(0.32, 0.52), F2(0.32, 0.78), Float(k) / 10))
            }
            cup.append(F2(0.32, 1.02))
            cup.append(F2(0, 1.02))
            g.add(Toon.lathe(cup, 40), Toon.X(), face)
            // Its open top.
            g.add(Toon.rcyl(0.27, 0.02, 0.01, 32, 2), Toon.X(F3(0, 1.021, 0)), shade, 0)
            // The handles: round loops out from the rim, in the darker colour.
            for side: Float in [-1, 1] {
                var last: F2?
                for k in 0...12 {
                    let q = bezier(F2(0.3, 0.88), F2(0.58, 0.9), F2(0.56, 0.56), F2(0.26, 0.56), Float(k) / 12)
                    let p = F2(q.x * side, q.y)
                    g.add(Toon.sphere(0.05, 12), Toon.X(F3(p.x, p.y, 0)), shade)
                    if let last {
                        let d = p - last
                        let mid = (p + last) / 2
                        let angle = atan2(d.y, d.x) * 180 / .pi
                        g.add(Toon.rcyl(0.05, simd_length(d), 0.01, 12, 2),
                              Toon.X(F3(mid.x, mid.y, 0), F3(0, 0, angle - 90)), shade)
                    }
                    last = p
                }
            }
        }
        guard let image else { return nil }
        let texture = SKTexture(image: image)
        texture.usesMipmaps = true
        trophies[place] = texture
        return texture
    }

    private static func render(_ pickup: Pickup) -> UIImage? {
        // Nothing to draw for a pickup with no 3D model: it keeps its 2D art.
        guard build(pickup, ToonBuilder(scale: outlineScale).root) else { return nil }
        var decal: SCNNode?
        if pickup == .item(.foam) { decal = ToonModels.canDecal(Stage3D.questionMaterial(1, white: true)) }
        if pickup == .item(.stink) { decal = ToonModels.canDecal(Stage3D.skullMaterial(0, white: true)) }
        // Blasters are small and full of thin pipes, so a 0.03 line swamped
        // them (Dec 2026: "the shop icon outlines are too thick for the
        // blaster images") - inked at the held gun's weight instead.
        var ink = outlineScale
        if case .item(.blaster) = pickup { ink = Toon.line / gunLine }
        return snapshot(decal: decal, ink: ink) { root in _ = build(pickup, posed(root, for: pickup)) }
    }

    /// How an item stands for its picture (Dec 2026). Heath picked "a mix
    /// between the current and option B" of three card mock-ups: still
    /// nearly straight on, but turned a little (16 degrees round, 6 tipped
    /// toward you) so it reads as a 3D thing rather than a flat badge - and
    /// a blaster raised 16 degrees, muzzle up, instead of lying flat ("the
    /// positioning of blasters should look better").
    /// Then: "power ups, medkit/bandage, bombs can go back to how they were
    /// front facing. disco balls need to be angling center and pointing top
    /// left" - so those face front again, and a disco ball leans its cap 22
    /// degrees to the top left, tipped 10 toward you so the cap shows.
    /// Things that already stand at their own angle (chest, machines,
    /// traps, tickets) keep it.
    private static let cardTurn = F3(6, -16, 0)
    private static let gunRaise: Float = 16
    private static let discoLean = F3(10, 0, 22)
    private static let kioskTurn = F3(12, -14, 0)

    private static func posed(_ root: TG, for pickup: Pickup) -> TG {
        guard case .item(let type) = pickup else { return root }
        switch type {
        case .arcade(.mini):
            // Turned further and tipped so the striped canopy shows.
            return root.sub(Toon.X(F3(0, 0, 0), kioskTurn, 1))
        case .chest, .turret, .sticky, .spikes, .arcade, .reinforce, .wall,
             .bomb, .stink, .foam, .bandage, .medkit:
            return root
        case .perk(.overdrive), .perk(.ultimate):
            return root.sub(Toon.X(F3(0, 0, 0), discoLean, 1))
        case .perk:
            return root
        case .blaster:
            return root.sub(Toon.X(F3(0, 0, 0), cardTurn, 1)).sub(Toon.X(F3(0, 0, 0), F3(0, 0, gunRaise), 1))
        default:
            return root.sub(Toon.X(F3(0, 0, 0), cardTurn, 1))
        }
    }

    /// Whether this texture is the 3D picture drawn for this pickup - so
    /// ItemArt can size the 3D pictures on their own terms.
    static func isPicture(_ texture: SKTexture, of pickup: Pickup) -> Bool {
        cache[pickup] === texture
    }

    /// The outline a blaster icon is drawn with, in model units.
    private static let gunLine: Float = 0.016

    private static func snapshot(decal: SCNNode? = nil, ink: Float = outlineScale, _ make: (TG) -> Void) -> UIImage? {
        let builder = ToonBuilder(scale: ink)
        make(builder.root)
        guard let renderer = setUp() else { return nil }
        let model = builder.node(castsShadow: false)
        // Item pictures are softly shaded, Brawl Stars style, outline kept
        // (Dec 2026) - the world keeps its banded toon.
        model.enumerateHierarchy { node, _ in
            guard let geometry = node.geometry else { return }
            geometry.materials = geometry.materials.map { ToonMaterials.smoothed($0) }
        }
        if let decal {
            // The can's aluminium sleeve comes with its decal, and wants the
            // pictures' soft shading too.
            decal.enumerateHierarchy { node, _ in
                guard let geometry = node.geometry else { return }
                geometry.materials = geometry.materials.map { ToonMaterials.smoothed($0) }
            }
            model.addChildNode(decal)
        }
        scene.rootNode.addChildNode(model)
        defer { model.removeFromParentNode() }

        // Framed on the model itself, straight on from the front.
        let (low, high) = model.boundingBox
        let pad = Toon.line * 2
        let cx = (low.x + high.x) / 2, cy = (low.y + high.y) / 2
        let half = max(high.x - low.x, high.y - low.y) / 2 + pad
        camera.position = SCNVector3(cx, cy, 20)
        camera.camera?.orthographicScale = Double(half)
        lastFrame = (cx, cy, half)
        lastCrop = nil

        let shot = renderer.snapshot(atTime: 0, with: CGSize(width: pixels, height: pixels),
                                     antialiasingMode: .multisampling4X)
        return cropped(shot)
    }

    /// The picture cut down to what was drawn, so every item fills its slot the
    /// same way however much of the square it covered.
    private static func cropped(_ image: UIImage) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let w = cg.width, h = cg.height
        var data = [UInt8](repeating: 0, count: w * h * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let found: CGRect? = data.withUnsafeMutableBytes { raw -> CGRect? in
            guard let context = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: w * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            let bytes = raw.bindMemory(to: UInt8.self)
            var minX = w, minY = h, maxX = -1, maxY = -1
            var massX = 0.0, massY = 0.0, mass = 0.0
            for y in 0..<h {
                for x in 0..<w {
                    let alpha = bytes[(y * w + x) * 4 + 3]
                    guard alpha > 8 else { continue }
                    minX = min(minX, x)
                    maxX = max(maxX, x)
                    minY = min(minY, y)
                    maxY = max(maxY, y)
                    let a = Double(alpha)
                    massX += Double(x) * a
                    massY += Double(y) * a
                    mass += a
                }
            }
            guard maxX >= minX, maxY >= minY, mass > 0 else { return nil }
            // Centred on what the eye takes as the middle (Dec 2026: "everything
            // needs to be centered well"): most of the way from the middle of
            // the box to the middle of the drawn weight, so a bomb's fuse or a
            // blaster's grip no longer pulls the body off centre. The square
            // grows on the light side to keep that point in the middle.
            let boxX = Double(minX + maxX) / 2, boxY = Double(minY + maxY) / 2
            let midX = boxX + (massX / mass - boxX) * ToonIcons.massPull
            let midY = boxY + (massY / mass - boxY) * ToonIcons.massPull
            let halfW = max(midX - Double(minX), Double(maxX) - midX) + 2.5
            let halfH = max(midY - Double(minY), Double(maxY) - midY) + 2.5
            // A bitmap context's first row in memory is the image's top row.
            return CGRect(x: midX - halfW, y: midY - halfH, width: halfW * 2, height: halfH * 2)
        }
        guard let rect = found else { return image }
        lastCrop = rect
        let outW = Int(rect.width.rounded(.up)), outH = Int(rect.height.rounded(.up))
        guard outW > 0, outH > 0,
              let out = CGContext(data: nil, width: outW, height: outH, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        // Drawn with the wanted square at the context's origin. The context
        // counts up from the bottom, the rows above from the top.
        out.draw(cg, in: CGRect(x: -rect.minX, y: rect.maxY - CGFloat(h), width: CGFloat(w), height: CGFloat(h)))
        guard let cut = out.makeImage() else { return image }
        return UIImage(cgImage: cut)
    }

    /// How far a picture is centred toward its drawn weight rather than its
    /// box: 0 is the box, 1 the weight.
    private static let massPull: Double = 0.6
}
