//
//  ToonMountain.swift
//  Loot Wars
//
//  The big mountain (Dec 2026), from the cosy mockup: rounded terraces of pale
//  violet rock with turf hanging over their edges, five peaks under drooping
//  caps of snow, pines and a little cabin. See Mountain in Core/Grid for the
//  ground it stands on. (Steps, a cave, flowers and a waterfall were taken off:
//  Heath.)
//
//  The numbers are the mockup's own, brought down to size by `wide` and `tall`.
//  Local coordinates: the middle of the oval on the ground is the origin, +z is
//  towards the camera, y is up.
//

import SceneKit
import simd
import UIKit

enum ToonMountain {

    /// The mockup's mountain, across and up, to the game's size: 17 -> 9.6,
    /// which is Mountain.halfWidth.
    private static let wide: Float = 0.565
    private static let tall: Float = 0.62

    /// A point given in the mockup's coordinates.
    private static func at(_ x: Float, _ y: Float, _ z: Float) -> F3 {
        F3((x + 2) * wide, y * tall, (z + 46) * wide)
    }

    // MARK: - Terraces

    private struct Tier {
        let x: Float, z: Float      // middle
        let rx: Float, rz: Float    // half width and depth
        let low: Float, top: Float
        let turn: Float             // where its lobes fall
        let lobes: Float            // how lobed it is
    }

    /// The lowest is what you walk into: its turn and lobes are in Mountain.share
    /// (Core) too, and must be changed in both.
    private static let tiers: [Tier] = [
        Tier(x: -2, z: -46, rx: 17, rz: 10.8, low: 0, top: 2.5, turn: 1, lobes: 0.3),
        Tier(x: -3.6, z: -47.2, rx: 13.4, rz: 8.6, low: 2.4, top: 5.1, turn: 2.4, lobes: 1),
        Tier(x: -2.2, z: -48.2, rx: 10, rz: 6.7, low: 5, top: 7.9, turn: 0.4, lobes: 1),
        Tier(x: -4.4, z: -49.2, rx: 6.6, rz: 5, low: 7.8, top: 10.8, turn: 3.1, lobes: 1)
    ]

    private static func lobe(_ a: Float, _ turn: Float, _ much: Float) -> Float {
        let two = 0.09 * sin(2 * a + turn)
        let three = 0.08 * sin(3 * a + turn * 1.7)
        let five = 0.045 * sin(5 * a + turn * 2.3)
        return 1 + much * (two + three + five)
    }

    /// A tier's front edge (its z) at a given x.
    private static func front(_ tier: Int, _ x: Float) -> Float {
        let t = tiers[tier]
        var best = Float.infinity, found = t.z
        for i in 0...200 {
            let a = Float(i) / 200 * Float.pi
            let l = lobe(a, t.turn, t.lobes)
            let gap = abs(t.x + t.rx * l * cos(a) - x)
            if gap < best { best = gap; found = t.z + t.rz * l * sin(a) }
        }
        return found
    }

    // MARK: - Shapes

    /// A solid from rings of points, bottom to top, each a function of the way
    /// round. Smooth round the outside; where two bands meet at more than
    /// about fifty degrees the edge between them stays crisp.
    static func loft(_ rings: [(Float) -> F3], _ around: Int) -> Mesh {
        let points: [[F3]] = rings.map { ring in
            (0...around).map { ring(Float($0) / Float(around) * 2 * Float.pi) }
        }
        // Each band's face normals, then each column's between its two faces.
        var bands: [[F3]] = []
        for band in 0..<(rings.count - 1) {
            let low = points[band], high = points[band + 1]
            var faces: [F3] = []
            for j in 0..<around {
                let across = (low[j + 1] - low[j]) + (high[j + 1] - high[j])
                let up = (high[j] - low[j]) + (high[j + 1] - low[j + 1])
                faces.append(simd_cross(up, across))
            }
            bands.append((0...around).map { j in
                Toon.norm(Toon.norm(faces[(j + around - 1) % around]) + Toon.norm(faces[j % around]))
            })
        }
        var mesh = Mesh()
        for band in bands.indices {
            let base = mesh.P.count
            for j in 0...around {
                var under = bands[band][j], over = bands[band][j]
                if band > 0, simd_dot(under, bands[band - 1][j]) > 0.62 { under = Toon.norm(under + bands[band - 1][j]) }
                if band < bands.count - 1, simd_dot(over, bands[band + 1][j]) > 0.62 { over = Toon.norm(over + bands[band + 1][j]) }
                mesh.P.append(points[band][j])
                mesh.N.append(under)
                mesh.P.append(points[band + 1][j])
                mesh.N.append(over)
            }
            for j in 0..<around {
                let a = base + j * 2, b = a + 1, c = a + 2, d = a + 3
                mesh.I.append(contentsOf: [a, c, b, b, c, d])
            }
        }
        return mesh
    }

    /// A lumpy boulder with soft faces.
    static func lump(_ r: Float, _ k: Float) -> Mesh {
        Toon.grid(14, 9) { u, v in
            let a = u * 2 * Float.pi, b = v * Float.pi
            let n = F3(sin(b) * cos(a), cos(b), sin(b) * sin(a))
            let one = 0.09 * sin(n.x * 3.1 + k * 2.3), two = 0.08 * sin(n.y * 3.7 + k), three = 0.09 * sin(n.z * 3.3 + k * 1.7)
            return (n * (r * (1 + one + two + three)), n)
        }
    }

    private static let rock = Toon.h("#B9B3C6"), rockDark = Toon.h("#A7A1B8")
    private static let snow = Toon.h("#F1F6FB"), turf = Toon.h("#C0DD7A")

    /// A peak and the snow on it. In the mockup's coordinates.
    private static func peak(_ g: TG, x: Float, z: Float, r: Float, low: Float, top: Float, turn: Float) {
        let height = top - low
        func round(_ a: Float) -> Float { r * lobe(a, turn, 1) * (1 + 0.05 * sin(a * 7 + turn)) }
        func ring(_ share: Float, _ up: Float) -> (Float) -> F3 {
            return { a in
                let l = round(a) * share
                return at(x + l * cos(a), low + height * up, z + l * sin(a))
            }
        }
        g.add(loft([ring(1.05, -0.03), ring(1, 0.06), ring(0.8, 0.3), ring(0.72, 0.36), ring(0.5, 0.62),
                    ring(0.26, 0.86), ring(0.1, 0.97), ring(0, 0.985)], 40), Toon.X(), rock, 1)

        // The snow's lower edge, drooping further in some places than others.
        func hem(_ share: Float, _ add: Float) -> (Float) -> F3 {
            return { a in
                let droop: Float = 0.07 * sin(a * 5 + turn), ripple: Float = 0.05 * sin(a * 9 + 1)
                let v: Float = 0.47 + droop + ripple + add
                let f: Float
                if v < 0.36 { f = 0.72 }
                else if v < 0.62 { f = 0.72 - (v - 0.36) / 0.26 * 0.22 }
                else { f = 0.5 - (v - 0.62) / 0.24 * 0.24 }
                let l = round(a) * f * share
                return at(x + l * cos(a), low + height * v, z + l * sin(a))
            }
        }
        g.add(loft([hem(1.0, -0.01), hem(1.12, 0), hem(1.12, 0.035), ring(0.52, 0.66), ring(0.31, 0.86),
                    ring(0.15, 0.985), ring(0, 1.02)], 40), Toon.X(), snow, 1)
    }

    // MARK: - The whole thing

    /// The rock, snow, trees and cabin as one model; the turf on top of
    /// each terrace, checkered like the ground.
    struct Built {
        let node: SCNNode
        let materials: [SCNMaterial]
    }

    /// Built once - under the black intro cover, the first time - and moved to
    /// wherever each match's mountain is.
    static let model: Built = build()

    private static func build() -> Built {
        let root = SCNNode()
        let builder = ToonBuilder(scale: 1)
        let g = builder.root

        for (k, t) in tiers.enumerated() {
            let height = t.top - t.low
            func edge(_ share: Float, _ y: @escaping (Float) -> Float, rough: Float = 0) -> (Float) -> F3 {
                return { a in
                    var part = share
                    if rough > 0 {
                        part += 0.016 * sin(a * rough + Float(k))
                        part += 0.012 * sin(a * (rough + 6))
                    }
                    let l = lobe(a, t.turn, t.lobes) * part
                    return at(t.x + t.rx * l * cos(a), y(a), t.z + t.rz * l * sin(a))
                }
            }
            func level(_ y: Float) -> (Float) -> Float { return { _ in y } }
            // The rock, with a ledge half way up.
            g.add(loft([edge(1.035, level(t.low - 0.1), rough: 11), edge(1.03, level(t.low + height * 0.36), rough: 11),
                        edge(1.0, level(t.low + height * 0.46), rough: 13), edge(1.005, level(t.low + height * 0.78), rough: 13),
                        edge(0.97, level(t.top - 0.2)), edge(0, level(t.top - 0.2))], 60),
                  Toon.X(), k % 2 == 0 ? rock : rockDark, 1)
            // The turf - snow on the highest - hanging over it.
            func drip(_ a: Float) -> Float {
                let one: Float = 0.2 * sin(a * 17 + Float(k)), two: Float = 0.12 * sin(a * 29)
                return t.top - 0.62 - one - two
            }
            let hang: [(Float) -> F3] = [edge(0.98, drip), edge(1.03, { drip($0) + 0.06 }), edge(1.035, level(t.top - 0.2)),
                                         edge(1.015, level(t.top - 0.05)), edge(0.98, level(t.top)), edge(0, level(t.top))]
            g.add(loft(hang, 90), Toon.X(), k == 3 ? snow : turf, 1)
        }

        for p in [(-4.6, -49.6, 4.9, 10.6, 19.4, 2), (-10.4, -48.6, 3.5, 7.7, 13.6, 4), (2.9, -49.4, 3.3, 7.7, 12.6, 6),
                  (-15.4, -49.4, 3.9, 2.4, 11.4, 1), (9.6, -50, 4.1, 2.4, 12, 5)] as [(Float, Float, Float, Float, Float, Float)] {
            peak(g, x: p.0, z: p.1, r: p.2, low: p.3, top: p.4, turn: p.5)
        }

        // Boulders leaning on the walls.
        for b in [(0, -16.4, 1.5), (0, -3.4, 1.1), (0, 2.6, 1.3), (0, 10.6, 1.7), (1, -13.2, 1.2), (1, -2.4, 0.9), (1, 7.2, 1.3),
                  (2, -6.4, 0.9), (2, 4.6, 1.0)] as [(Int, Float, Float)] {
            let (k, x, r) = b
            // The ones on the ground are set well back, so they only just stand
            // out of the face - you cannot be stopped by them.
            let out: Float = k == 0 ? -0.72 : 0.25
            let spot = at(x, tiers[k].low + 0.05, front(k, x) + out * r)
            let beside = x + 1.05 * r
            let size = r * wide
            var pebble: F3 = spot + F3(size * 1.05, 0, size * 0.3)
            if k == 0 { pebble = at(beside, tiers[k].low + 0.05, front(k, beside) - 0.3 * r) }
            g.add(lump(size, x), Toon.X(spot + F3(0, size * 0.42, 0), F3(0, 0, 0), F3(1.15, 1.05, 0.85)), k % 2 == 0 ? rockDark : rock, 1)
            g.add(lump(size * 0.55, x + 2), Toon.X(pebble + F3(0, size * 0.2, 0)), k % 2 == 0 ? rock : rockDark, 1)
        }

        // Pines, fewer and smaller the higher you look.
        for p in [(0, -17, 0.95), (0, -15.2, 1.15), (0, -12.8, 0.8), (0, 10.4, 0.9), (0, 12.6, 1.1), (0, -4.6, 0.75),
                  (0, 4.4, 1), (0, 2.7, 0.75), (1, 1.6, 0.85),
                  (1, -13.4, 0.85), (1, -11.6, 1), (1, 7.4, 0.95), (1, 9, 0.75),
                  (2, -10.6, 0.7), (2, -8.9, 0.8), (2, 5, 0.62)] as [(Int, Float, Float)] {
            let (k, x, s) = p
            let spot = at(x, tiers[k].top, front(k, x) - 1.35)
            ToonModels.addScenery(.pine, to: g.sub(Toon.X(spot, F3(0, x * 40, 0), F3(0.72 * s, 0.78 * s, 0.72 * s))))
        }

        cabin(g.sub(Toon.X(at(-9.4, tiers[1].top, front(1, -9.4) - 1.9), F3(0, 6, 0), F3(0.44, 0.44, 0.44))))
        root.addChildNode(builder.node(castsShadow: false))

        // The checkered turf, which is a picture of the ground's own rather
        // than one flat colour, with the next terrace's shade across it.
        var materials: [SCNMaterial] = []
        for k in 0...2 {
            let top = turfTop(k)
            root.addChildNode(top.node)
            materials.append(top.material)
        }
        return Built(node: root, materials: materials)
    }

    /// A cabin with a green roof, a yellow door and a chimney.
    private static func cabin(_ g: TG) {
        let plaster = Toon.h("#F8E8C6"), beam = Toon.h("#A9713F"), stone = Toon.h("#B9C1CC")
        g.add(Toon.rbox(3.3, 0.42, 2.7, 0.12, 4), Toon.X(F3(0, 0.21, 0)), stone, 1)
        g.add(Toon.rbox(3, 1.6, 2.4, 0.08, 4), Toon.X(F3(0, 1.1, 0)), plaster, 1)
        for x in [-1.5, 1.5] as [Float] {
            for z in [-1.2, 1.2] as [Float] { g.add(Toon.rbox(0.3, 1.6, 0.3, 0.08, 3), Toon.X(F3(x, 1.1, z)), beam, 1) }
            // The gable ends.
            let gable: [F2] = [F2(-1.2, 0), F2(1.2, 0), F2(0, 1.0)]
            g.add(Toon.extrudePoly(gable, 0.2), Toon.X(F3(x * 0.96, 1.85, 0), F3(0, 90, 0)), plaster, 1)
        }
        for side in [-1, 1] as [Float] {
            for k in 0..<4 {
                let u = (Float(k) + 0.5) / 4
                g.add(Toon.rbox(3.7, 0.26, 0.72, 0.1, 3),
                      Toon.X(F3(0, 3.05 - u * 1.72 * 0.82, side * u * 1.72), F3(side * 35, 0, 0)),
                      k % 2 == 0 ? Toon.h("#69AF79") : Toon.h("#7CC08A"), 1)
            }
        }
        g.add(Toon.rbox(3.85, 0.32, 0.46, 0.14, 4), Toon.X(F3(0, 3.18, 0)), Toon.h("#7CC08A"), 1)
        g.add(Toon.rbox(0.8, 1.3, 0.12, 0.05, 3), Toon.X(F3(0.55, 0.95, 1.24)), Toon.h("#F2B33D"), 1)
        g.add(Toon.rbox(0.9, 0.8, 0.12, 0.05, 3), Toon.X(F3(-0.7, 1.25, 1.24)), beam, 1)
        g.add(Toon.rbox(0.66, 0.56, 0.08, 0.03, 3), Toon.X(F3(-0.7, 1.25, 1.3)), Toon.h("#FFE08A"), 3)
        g.add(Toon.rbox(0.55, 1.5, 0.55, 0.1, 4), Toon.X(F3(0.95, 3.0, -0.6)), stone, 1)
        g.add(Toon.rbox(0.72, 0.2, 0.72, 0.07, 4), Toon.X(F3(0.95, 3.8, -0.6)), Toon.h("#A2ACBA"), 1)
    }

    // MARK: - Turf

    /// The top of one terrace.
    private static func turfTop(_ k: Int) -> (node: SCNNode, material: SCNMaterial) {
        let t = tiers[k], around = 90
        let middle = at(t.x, t.top, t.z) + F3(0, 0.008, 0)
        var points = [SCNVector3(middle.x, middle.y, middle.z)]
        var indices: [UInt32] = []
        for j in 0...around {
            let a = Float(j) / Float(around) * 2 * Float.pi
            let l = lobe(a, t.turn, t.lobes) * 0.978
            let edge = at(t.x + t.rx * l * cos(a), t.top, t.z + t.rz * l * sin(a))
            let p = F3(edge.x, middle.y, edge.z)
            points.append(SCNVector3(p.x, p.y, p.z))
            if j > 0 { indices += [0, UInt32(j + 1), UInt32(j)] }
        }
        let normals = [SCNVector3](repeating: SCNVector3(0, 1, 0), count: points.count)
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: normals)],
                                   elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        let material = DressingMaterial.make(turfShader, seeThrough: false)
        // The terrace above, in this model's own coordinates.
        let above = tiers[k + 1]
        let centre = at(above.x, above.top, above.z)
        material.setValue(NSValue(scnVector4: SCNVector4(centre.x, centre.z, above.rx * wide, above.rz * wide)), forKey: "turfAbove")
        material.setValue(SCNVector3(above.turn, above.lobes, (above.top - t.top) * tall), forKey: "turfShape")
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.castsShadow = false
        return (node, material)
    }

    static let turfShader = """
    #pragma arguments
    float3 dayTint;
    float3 turfOrigin;
    float4 turfAbove;
    float3 turfShape;
    #pragma body
    float3 world = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
    float3 c = mix(float3(0.753, 0.867, 0.478), float3(0.686, 0.800, 0.443),
                   abs(fmod(floor(world.x) + floor(world.z), 2.0)));
    float shade = 0.0;
    for (int i = 0; i < 6; i++) {
        float h = turfShape.z * float(i) / 5.0;
        float2 p = (world.xz - turfOrigin.xz - float2(0.425, -0.51) * h - turfAbove.xy) / turfAbove.zw;
        float a = atan2(p.y, p.x);
        float turn = turfShape.x;
        float l = 1.0 + turfShape.y * (0.09 * sin(2.0 * a + turn) + 0.08 * sin(3.0 * a + turn * 1.7) + 0.045 * sin(5.0 * a + turn * 2.3));
        if (length(p) < l * 1.03) { shade = 1.0; }
    }
    c *= mix(float3(1.0), float3(0.64, 0.71, 0.92), shade);
    float3 o = max(c * dayTint, float3(0.0));
    float3 lin = mix(o / 12.92, pow((o + 0.055) / 1.055, float3(2.4)), step(float3(0.04045), o));
    _output.color = float4(lin, 1.0);
    """

}
