//
//  WorldDressing.swift
//  Loot Wars
//
//  What a round map is set in (Dec 2026): the mist round the edge, the mountain,
//  the water, and the jetty and rowing boat on the pond. Heath: "Instead of the world border, utilise the mist around
//  the map."
//
//  Stage3D owns one, builds it at the start of a match and calls sync every
//  frame. A map without a rim (How to Play) gets none of it.
//
//  Flowers, reeds, pink trees and hot air balloons were here for a day and went:
//  "its too much".
//

import SceneKit
import simd
import UIKit

/// A material that colours itself with one of the mockup's shaders. The light is
/// in the shader (dayTint), so SceneKit's own lighting is off, as it is for the
/// toon materials.
enum DressingMaterial {

    /// A plain picture, so a model's texture coordinates reach its shader.
    private static let blank: UIImage = {
        UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }
    }()

    static func make(_ shader: String, seeThrough: Bool) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.isDoubleSided = true
        material.diffuse.contents = blank
        if seeThrough {
            material.blendMode = .alpha
            material.writesToDepthBuffer = false
            // SceneKit only blends a material it can tell is see-through, and it
            // cannot tell from the shader: without this (and the shader's
            // #pragma transparent) every clear part is drawn solid black.
            material.transparency = 0.99
        }
        material.shaderModifiers = [.fragment: shader]
        material.setValue(SCNVector3(1, 1, 1), forKey: "dayTint")
        material.setValue(Float(0), forKey: "flowTime")
        return material
    }
}

final class WorldDressing {

    let root = SCNNode()

    /// The mist's own colour in daylight - also what shows past everything.
    static let mistColour = F3(0.80, 0.885, 0.925)

    /// The sea at its deepest.
    static let seaColour = F3(0.221, 0.549, 0.726)

    private(set) var isOn = false
    private var atSea = false

    // MARK: - State

    /// Materials lit by the time of day, and the ones that also flow.
    private var lit: [SCNMaterial] = []
    private var flowing: [SCNMaterial] = []
    /// The clouds, and the sheet of mist over the ground's edge.
    private var cloud: SCNMaterial?
    private var sheet: SCNMaterial?
    private var mistRing: SCNNode?
    private var boat: SCNNode?
    private var boatTurn: Float = 0
    private var sail: SCNNode?

    // MARK: - Building

    func clear() {
        for child in root.childNodes { child.removeFromParentNode() }
        lit = []
        flowing = []
        cloud = nil
        sheet = nil
        mistRing = nil
        boat = nil
        sail = nil
        isOn = false
    }

    /// `shore`: the sea, a beach and a lighthouse round the map; without one, fog.
    /// `shade` makes a soft dark patch for things to stand on.
    func build(map: TileMap, river: River?, shore: ToonIsland.Shore?, shade: () -> SCNNode) {
        clear()
        guard let rim = map.rim else { return }
        isOn = true

        atSea = shore != nil
        if river != nil || shore != nil,
           let water = ToonModels.water(river, width: map.width, height: map.height, island: shore) {
            root.addChildNode(water.node)
            lit.append(water.material)
            flowing.append(water.material)
        }
        if let river { moor(river) }
        if let mountain = rim.mountain { raise(mountain) }
        guard let shore else { return lay(rim) }
        root.addChildNode(ToonIsland.spot(shore, shade: shade))
        let light = ToonIsland.lighthouse()
        // South of the map it stands further off, or it would lean over the
        // beach on the screen.
        let turn = shore.cove.angle + shore.cove.side * Cove.lightTurn
        let spot = rim.centre + Vec2.fromAngle(turn) * (rim.radius + (sin(turn) < -0.3 ? 6.4 : 5.2))
        light.position = SCNVector3(Float(spot.x), 0, -Float(spot.y))
        root.addChildNode(light)

        let sailing = ToonIsland.sailingBoat()
        let mooring = shore.spot(out: 7.6, along: -0.8)
        sailing.position = SCNVector3(Float(mooring.x), 0, -Float(mooring.y))
        root.addChildNode(sailing)
        sail = sailing
    }

    /// What shows past everything: the fog, or the deep sea, in this light.
    func backdrop(_ tint: F3, mist: F3) -> UIColor {
        WorldDressing.colour(atSea ? WorldDressing.seaColour * tint : WorldDressing.mistColour * mist)
    }

    private func raise(_ mountain: Mountain) {
        let model = ToonMountain.model
        let spot = SCNVector3(Float(mountain.centre.x), 0, -Float(mountain.centre.y))
        model.node.position = spot
        root.addChildNode(model.node)
        for material in model.materials { material.setValue(spot, forKey: "turfOrigin") }
        lit += model.materials
    }

    /// The jetty, and a rowing boat tied up just off the end of it.
    private func moor(_ river: River) {
        guard let jetty = river.jetty, let lake = river.shape.lake else { return }
        let out = jetty.along, side = Vec2(x: -out.y, y: out.x)
        let deck = ToonModels.jetty(length: jetty.length)
        deck.position = SCNVector3(Float(jetty.centre.x), 0, -Float(jetty.centre.y))
        // Its local x runs out over the water.
        deck.eulerAngles = SCNVector3(0, Float(atan2(out.y, out.x)), 0)
        root.addChildNode(deck)

        // Off to whichever side has the most water, a little past the end.
        let choices = [side, side * -1].map { way in lake + out * 0.7 + way * 1.5 }
        guard let spot = choices.min(by: { river.shape.depth(at: $0) < river.shape.depth(at: $1) }) else { return }
        let model = ToonModels.rowingBoat()
        model.position = SCNVector3(Float(spot.x), 0.02, -Float(spot.y))
        boatTurn = Float(atan2(out.y, out.x)) + 0.5
        model.eulerAngles = SCNVector3(0, boatTurn, 0)
        root.addChildNode(model)
        boat = model
    }

    // MARK: Mist

    /// The ground fading into mist at the edge, and fat soft clouds rolling
    /// slowly round it.
    private func lay(_ rim: MapRim) {
        let centre = SCNVector3(Float(rim.centre.x), 0, -Float(rim.centre.y))
        // A plain see-through material rather than a shader: one flat colour,
        // and a picture of how thick the mist is.
        let mist = SCNMaterial()
        mist.lightingModel = .constant
        mist.isDoubleSided = true
        mist.blendMode = .alpha
        mist.writesToDepthBuffer = false
        mist.diffuse.contents = WorldDressing.colour(WorldDressing.mistColour)
        mist.transparencyMode = .aOne
        mist.transparent.contents = WorldDressing.fade(radius: rim.radius)
        mist.transparent.magnificationFilter = .linear
        mist.transparent.minificationFilter = .linear
        let band = WorldDressing.band(from: Float(rim.radius) - 3)
        band.materials = [mist]
        let floor = SCNNode(geometry: band)
        floor.position = SCNVector3(centre.x, 0.034, centre.z)
        floor.castsShadow = false
        floor.renderingOrder = 2
        root.addChildNode(floor)
        sheet = mist

        let cloud = DressingMaterial.make(WorldDressing.cloudShader, seeThrough: false)
        cloud.isDoubleSided = false
        self.cloud = cloud
        let ring = SCNNode()
        ring.position = centre
        var roll = SeededRandom(seed: 0xC10D_5000)
        let slices = 20
        // Only their tops: the rest is under the ground. Fine enough that no
        // corner shows in their outlines.
        let small = WorldDressing.dome(22, 7), big = WorldDressing.dome(28, 9)
        for slice in 0..<slices {
            for far in [false, true] {
                var mesh = Mesh()
                let count = far ? 11 : 9
                for index in 0..<count {
                    let r = Float.random(in: 0...1, using: &roll)
                    let size: Float = far ? 1.9 + r * 2.4 : 0.9 + r * 0.75
                    let deep = Float.random(in: 0...1, using: &roll)
                    // The nearest ones keep just off the edge, so nobody
                    // standing at it is hidden.
                    let out: Float = far ? 5 + pow(deep, 0.8) * 24 : 0.35 + size * 1.1 + deep * 2.6
                    let step: Float = (Float(index) + Float.random(in: 0.1...0.9, using: &roll)) / Float(count)
                    let a: Float = (Float(slice) + step) / Float(slices) * 2 * Float.pi
                    let reach = Float(rim.radius) + out
                    let spot = F3(cos(a) * reach, 0.05, sin(a) * reach)
                    let shape = F3(size * 1.25, size * 0.72, size * 1.1)
                    mesh.append(Toon.transformed(far ? big : small, Toon.X(spot, F3(0, r * 90, 0), shape)))
                }
                ring.addChildNode(WorldDressing.node(mesh, cloud))
            }
        }
        root.addChildNode(ring)
        mistRing = ring
    }

    /// The top of a ball, down to just past its middle.
    private static func dome(_ around: Int, _ down: Int) -> Mesh {
        Toon.grid(around, down) { u, v in
            let a = u * 2 * Float.pi, b = v * Float.pi * 0.53
            let n = F3(sin(b) * cos(a), cos(b), sin(b) * sin(a))
            return (n, n)
        }
    }

    private static func node(_ mesh: Mesh, _ material: SCNMaterial) -> SCNNode {
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: mesh.P.map { SCNVector3($0.x, $0.y, $0.z) }),
                                             SCNGeometrySource(normals: mesh.N.map { SCNVector3($0.x, $0.y, $0.z) })],
                                   elements: [SCNGeometryElement(indices: outward(mesh), primitiveType: .triangles)])
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.castsShadow = false
        return node
    }

    /// The triangles all facing the way their normals do.
    private static func outward(_ mesh: Mesh) -> [UInt32] {
        var result: [UInt32] = []
        result.reserveCapacity(mesh.I.count)
        var k = 0
        while k + 2 < mesh.I.count {
            let a = mesh.I[k], b = mesh.I[k + 1], c = mesh.I[k + 2]
            k += 3
            let face = simd_cross(mesh.P[b] - mesh.P[a], mesh.P[c] - mesh.P[a])
            if simd_length(face) < 1e-10 { continue }
            if simd_dot(face, mesh.N[a] + mesh.N[b] + mesh.N[c]) >= 0 {
                result += [UInt32(a), UInt32(b), UInt32(c)]
            } else {
                result += [UInt32(a), UInt32(c), UInt32(b)]
            }
        }
        return result
    }

    /// How wide the sheet of mist is, in tiles: past the end of the ground.
    private static let sheetSide: Double = 120

    /// The sheet itself: flat, with a hole in the middle where the map is, so
    /// nothing is drawn over the fighting.
    private static func band(from inner: Float) -> SCNGeometry {
        let outer = Float(sheetSide) / 2, around = 96
        var points: [SCNVector3] = [], uvs: [CGPoint] = [], indices: [UInt32] = []
        for step in 0...around {
            let a = Float(step) / Float(around) * 2 * Float.pi
            for reach in [inner, outer] {
                let x = cos(a) * reach, z = sin(a) * reach
                points.append(SCNVector3(x, 0, z))
                uvs.append(CGPoint(x: CGFloat(x / (outer * 2) + 0.5), y: CGFloat(z / (outer * 2) + 0.5)))
            }
            if step > 0 {
                let k = UInt32(step * 2)
                indices += [k - 2, k, k - 1, k - 1, k, k + 1]
            }
        }
        let normals = [SCNVector3](repeating: SCNVector3(0, 1, 0), count: points.count)
        return SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: normals),
                                     SCNGeometrySource(textureCoordinates: uvs)],
                           elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }

    static func colour(_ c: F3) -> UIColor {
        let held = simd_clamp(c, F3(0, 0, 0), F3(1, 1, 1))
        return UIColor(red: CGFloat(held.x), green: CGFloat(held.y), blue: CGFloat(held.z), alpha: 1)
    }

    /// How thick the mist is over the sheet, in the picture's alpha: clear over
    /// the map, coming in over its last two tiles, solid from the edge outwards.
    private static func fade(radius: Double) -> UIImage? {
        if let held = fades[radius] { return held }
        let side = 512
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        let tile = sheetSide / Double(side)
        for y in 0..<side {
            let dy = (Double(y) + 0.5) * tile - sheetSide / 2
            for x in 0..<side {
                let dx = (Double(x) + 0.5) * tile - sheetSide / 2
                let out = (dx * dx + dy * dy).squareRoot() - radius
                if out > 1 { continue }
                var thick = 0.0
                if out > -3 {
                    let past = out + 0.35 * sin(atan2(dy, dx) * 11)
                    let k = max(0, min(1, (past + 2.1) / 2.6))
                    thick = k * k * (3 - 2 * k)
                }
                let value = UInt8(thick * 255)
                let at = (y * side + x) * 4
                pixels[at] = value
                pixels[at + 1] = value
                pixels[at + 2] = value
                pixels[at + 3] = value
            }
        }
        var image: UIImage?
        pixels.withUnsafeMutableBytes { raw in
            if let context = CGContext(data: raw.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                       bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
               let made = context.makeImage() {
                image = UIImage(cgImage: made)
            }
        }
        if let image { fades[radius] = image }
        return image
    }

    private static var fades: [Double: UIImage] = [:]

    static let cloudShader: String = {
        let L = Toon.norm(Toon.lightDirection)
        return """
        #pragma arguments
        float3 dayTint;
        #pragma body
        float3 world = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
        float3 nW = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
        float d = dot(nW, float3(\(L.x), \(L.y), \(L.z)));
        float3 c = mix(float3(0.735, 0.835, 0.90), float3(0.865, 0.93, 0.955), smoothstep(-0.05, 0.35, d));
        c = mix(c, float3(0.93, 0.965, 0.975), smoothstep(0.62, 0.7, d));
        c = mix(float3(0.80, 0.885, 0.925), c, smoothstep(-0.1, 0.9, world.y));
        float3 o = max(c * dayTint, float3(0.0));
        float3 lin = mix(o / 12.92, pow((o + 0.055) / 1.055, float3(2.4)), step(float3(0.04045), o));
        _output.color = float4(lin, 1.0);
        """
    }()

    // MARK: - Every frame

    func sync(time: Double) {
        guard isOn else { return }
        let clock = Float(time.truncatingRemainder(dividingBy: 2000))
        for material in flowing { material.setValue(clock, forKey: "flowTime") }
        mistRing?.eulerAngles = SCNVector3(0, clock * 0.006, 0)
        if let sail {
            sail.position.y = 0.04 * sin(clock * 1.1)
            sail.eulerAngles = SCNVector3(0.05 * sin(clock * 0.9), 0.5 + 0.12 * sin(clock * 0.2), 0.02 * sin(clock * 0.7))
        }
        // Bobbing, and swinging a little on its rope.
        if let boat {
            boat.position.y = 0.02 + 0.025 * sin(clock * 1.1)
            boat.eulerAngles = SCNVector3(0.045 * sin(clock * 0.9), boatTurn + 0.1 * sin(clock * 0.35), 0.02 * sin(clock * 0.7))
        }
    }

    // MARK: - Light

    /// The time of day's light. The mist keeps paler than the ground at sunset,
    /// where the full orange turned it to mud.
    func setLight(_ tint: F3, mist: F3) {
        let day = SCNVector3(tint.x, tint.y, tint.z), pale = SCNVector3(mist.x, mist.y, mist.z)
        for material in lit { material.setValue(day, forKey: "dayTint") }
        cloud?.setValue(pale, forKey: "dayTint")
        sheet?.diffuse.contents = WorldDressing.colour(WorldDressing.mistColour * mist)
    }
}
