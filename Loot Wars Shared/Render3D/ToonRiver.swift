//
//  ToonRiver.swift
//  Loot Wars
//
//  The river in 3D (Dec 2026). Heath, of the cosy mockup: "I want to add this
//  exact same water model to the Skirmish game. I want the water to look exactly
//  like the way it does in these mock ups." So this is that water, line for line:
//  clear shallows over a sandy checkered bed, a deeper blue middle, slow soft
//  glints, an earth bank showing on the far side, the near and left banks
//  throwing a little shade, and a thin dark line round it all.
//
//  How it works: WaterShape (Core) says how far any point is from the bank. That
//  is baked once a match into a small picture - a number a texel, four texels a
//  tile - and the shader reads it, so the edge is crisp at any zoom, and river,
//  pool and lake are one sheet of water with no joins.
//
//  It is flat on purpose. Three earlier goes at a moving surface are in the
//  project's notes; this is the look that was asked for.
//

import Metal
import SceneKit
import simd
import UIKit

extension ToonModels {

    static let bridgeBeam = Toon.h("#8E6240")
    static let bridgePlank = Toon.h("#C79262")
    static let bridgePlankDark = Toon.h("#B6824F")

    /// Tiles of ground past the grid's edge that the water's picture covers.
    private static let waterMargin = 12
    /// Texels a tile.
    private static let waterDetail = 4
    /// The furthest from a bank that is told apart, in tiles.
    static let waterReach: Float = 11

    /// The whole of the water as one flat node, and its material - whose
    /// flowTime and dayTint are kept up to date by WorldDressing. `island` is
    /// the shore of a map with the sea round it: then the sea is part of it, out
    /// to well past anything the camera sees. It reads a picture of how far each
    /// point is from the water's edge, and how far on to the beach.
    static func water(_ river: River?, width: Int, height: Int, island: ToonIsland.Shore? = nil) -> (node: SCNNode, material: SCNMaterial)? {
        guard let device = MTLCreateSystemDefaultDevice() else { return nil }
        let margin = waterMargin, detail = waterDetail
        let side = max(width, height) + margin * 2
        let texels = side * detail

        // How far each texel is from the course, near it; the rest is far.
        let near = 5.5
        var gaps = [Float](repeating: 99, count: texels * texels)
        gaps.withUnsafeMutableBufferPointer { gaps in
            guard let course = river?.shape.course else { return }
            for index in 0..<(course.count - 1) {
                let a = course[index], b = course[index + 1]
                let abx = b.x - a.x, aby = b.y - a.y
                let squared = max(0.000001, abx * abx + aby * aby)
                func texel(_ v: Double) -> Int { Int((v + Double(margin)) * Double(detail)) }
                let x0 = max(0, texel(min(a.x, b.x) - near)), x1 = min(texels - 1, texel(max(a.x, b.x) + near))
                let y0 = max(0, texel(min(a.y, b.y) - near)), y1 = min(texels - 1, texel(max(a.y, b.y) + near))
                guard x0 <= x1, y0 <= y1 else { continue }
                for y in y0...y1 {
                    let py = (Double(y) + 0.5) / Double(detail) - Double(margin) - a.y
                    for x in x0...x1 {
                        let px = (Double(x) + 0.5) / Double(detail) - Double(margin) - a.x
                        let t = min(1, max(0, (px * abx + py * aby) / squared))
                        let dx = px - abx * t, dy = py - aby * t
                        let gap = Float((dx * dx + dy * dy).squareRoot())
                        let at = y * texels + x
                        if gap < gaps[at] { gaps[at] = gap }
                    }
                }
            }
        }

        // The banks wander a little, as the mockup's did.
        func wander(_ x: Double, _ y: Double) -> Double {
            let one: Double = sin(x + 1.3) * cos(y * 0.86 - 0.6)
            let two: Double = sin(x * 1.8 - y * 1.4 + 2)
            return 0.12 * one + 0.06 * two
        }
        // Two numbers a texel: the water's edge, then how far on to the beach it is.
        var packed = [UInt16](repeating: 0, count: texels * texels * 2)
        func pack(_ value: Double) -> UInt16 {
            UInt16(max(0, min(1, value / Double(waterReach * 2) + 0.5)) * 65535)
        }
        var wet = [Bool](repeating: false, count: side * side)
        for y in 0..<texels {
            for x in 0..<texels {
                let at = y * texels + x
                let point = Vec2(x: (Double(x) + 0.5) / Double(detail) - Double(margin),
                                 y: (Double(y) + 0.5) / Double(detail) - Double(margin))
                var depth = 99.0, sandy = -99.0
                if let shape = river?.shape, gaps[at] < Float(near) {
                    depth = shape.depth(at: point, fromCourse: Double(gaps[at])) - wander(point.x, point.y)
                }
                // The sea is nowhere near the middle of the map.
                if let island, (point - island.rim.centre).length > island.rim.radius - 9 {
                    let land = island.land(at: point)
                    sandy = land + island.sandWide(at: point)
                    depth = WaterShape.join(depth, -land, 2.4)
                }
                packed[at * 2] = pack(depth)
                packed[at * 2 + 1] = pack(sandy)
                if depth < 0.4 { wet[(y / detail) * side + x / detail] = true }
            }
        }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Unorm, width: texels,
                                                                  height: texels, mipmapped: false)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { return nil }
        packed.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            texture.replace(region: MTLRegionMake2D(0, 0, texels, texels), mipmapLevel: 0,
                            withBytes: base, bytesPerRow: texels * 2 * MemoryLayout<UInt16>.stride)
        }

        // Only the tiles with water in or beside them are drawn.
        var points: [SCNVector3] = [], normals: [SCNVector3] = [], uvs: [CGPoint] = [], indices: [UInt32] = []
        for row in 0..<side {
            for col in 0..<side where wet[row * side + col] {
                let base = UInt32(points.count)
                let x = Float(col - margin), z = -Float(row - margin)
                for (dx, dz) in [(0, 0), (1, 0), (1, -1), (0, -1)] as [(Float, Float)] {
                    points.append(SCNVector3(x + dx, 0, z + dz))
                    normals.append(SCNVector3(0, 1, 0))
                    uvs.append(CGPoint(x: CGFloat(dx), y: CGFloat(-dz)))
                }
                indices += [base, base + 1, base + 2, base, base + 2, base + 3]
            }
        }
        if island != nil {
            // Four big pieces round the outside, on out to the horizon.
            let low = -Float(margin), high = Float(side - margin), far: Float = 110
            for (x0, x1, y0, y1) in [(low - far, high + far, high, high + far), (low - far, high + far, low - far, low),
                                     (low - far, low, low, high), (high, high + far, low, high)] {
                let base = UInt32(points.count)
                for (x, y) in [(x0, y0), (x1, y0), (x1, y1), (x0, y1)] {
                    points.append(SCNVector3(x, 0, -y))
                    normals.append(SCNVector3(0, 1, 0))
                    uvs.append(.zero)
                }
                indices += [base, base + 1, base + 2, base, base + 2, base + 3]
            }
        }
        guard !indices.isEmpty else { return nil }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: points),
                                             SCNGeometrySource(normals: normals),
                                             SCNGeometrySource(textureCoordinates: uvs)],
                                   elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        let material = DressingMaterial.make(waterShader, seeThrough: true)
        material.setValue(SCNVector3(Float(margin), Float(margin), 1 / Float(side)), forKey: "riverField")
        material.setValue(SCNMaterialProperty(contents: texture), forKey: "riverMap")
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.position = SCNVector3(0, 0.02, 0)
        node.castsShadow = false
        node.renderingOrder = 1
        return (node, material)
    }

    /// The mockup's water. gap is how far a point is from the bank - negative in
    /// the water - and north and shaded are the same a little way off, for the
    /// far bank's earth and the near bank's shade. The sea joins on to it at the
    /// shoreline (see ToonIsland): deeper, with no banks, and soft pale lines of
    /// swell coming in over the shallows. The banks narrow to nothing as the river
    /// comes to the beach.
    static let waterShader = """
    #pragma arguments
    float flowTime;
    float3 dayTint;
    float3 riverField;
    texture2d<float> riverMap;
    #pragma transparent
    #pragma body
    float3 world = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
    float2 q = world.xz;
    float t = flowTime;
    float fw = fwidth(q.x) + fwidth(q.y) * 0.3;
    float e = fw * 0.6 + 0.015;
    constexpr sampler soft(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = float2(q.x + riverField.x, riverField.y - q.y) * riverField.z;
    float2 up = float2(0.0, 0.55) * riverField.z;
    float2 left = float2(-0.3, -0.4) * riverField.z;
    float2 here = (riverMap.sample(soft, uv, level(0.0)).rg - 0.5) * 22.0;
    float gap = here.x;
    float sandy = smoothstep(-2.2, 0.2, here.y);
    float d = max(0.0, -gap);
    float2 w = q + float2(sin(q.y * 1.3 + t * 0.7), cos(q.x * 1.1 + t * 0.6)) * 0.09;
    float north = (riverMap.sample(soft, uv + up, level(0.0)).r - 0.5) * 22.0;
    float shaded = (riverMap.sample(soft, uv + left, level(0.0)).r - 0.5) * 22.0;

    float3 bed = mix(float3(0.92, 0.86, 0.66), float3(0.86, 0.80, 0.59), abs(fmod(floor(w.x) + floor(w.y), 2.0)));
    float3 deep = mix(float3(0.46, 0.86, 0.86), float3(0.20, 0.64, 0.80), smoothstep(0.3, 3.0, d));
    deep = mix(deep, float3(0.13, 0.51, 0.74), smoothstep(4.0, 11.0, d));
    float3 r = mix(bed, deep, mix(0.38, 0.88, smoothstep(0.1, mix(2.4, 3.6, sandy), d)));
    float net = sin(w.x * 1.7 + sin(w.y * 1.3 + t * 0.8) * 1.3) + sin(w.y * 1.9 + sin(w.x * 1.1 - t * 0.6) * 1.4);
    r += float3(0.03, 0.055, 0.05) * smoothstep(0.5, 1.9, net) * (1.0 - 0.6 * smoothstep(3.5, 9.0, d));
    r += float3(0.13, 0.10, 0.08) * sandy * smoothstep(0.55, 0.95, sin(d * 2.3 + t * 0.8 + 0.5 * sin(q.x * 0.6 + q.y * 0.5)))
        * (1.0 - smoothstep(0.6, 4.2, d));
    r = mix(r, r * float3(0.72, 0.80, 0.93), smoothstep(-e, e, shaded - sandy * 0.52) * 0.8 * (1.0 - sandy));
    r = mix(r, float3(0.69, 0.51, 0.345), smoothstep(-e, e, north - sandy * 0.6));
    float line = 1.0 - smoothstep(-e, e, abs(gap) - max(0.04, fw * 0.7));
    r = mix(r, float3(0.33, 0.27, 0.20), line * 0.85 * (1.0 - sandy));

    float a = 1.0 - smoothstep(-e, e, gap - 0.04);
    if (a < 0.02) { discard_fragment(); }
    float3 o = max(r * dayTint, float3(0.0));
    float3 lin = mix(o / 12.92, pow((o + 0.055) / 1.055, float3(2.4)), step(float3(0.04045), o));
    _output.color = float4(lin * a, a);
    """

    /// Wider than the two tiles you can walk, so the circle round your feet
    /// stays on the planks.
    static let bridgeWidth: Float = 2.7
    /// How far a bridge goes past the water, both ends together.
    static let bridgeSpare: Float = 1.2
    /// How high its planks are once Stage3D has put it down.
    static let bridgeTop: Float = 0.175

    /// A plank bridge `length` across the water (plus a little onto each
    /// bank), laid along local x. Low, so people walk on it.
    static func bridge(length: Double) -> SCNNode {
        let span = Float(length) + bridgeSpare
        return cached("river-bridge-\(Int((span * 10).rounded()))", scale: 1, shadow: false) { g in
            g.add(Toon.rbox(span, 0.08, bridgeWidth, 0.03, 2), Toon.X(F3(0, 0.0, 0)), bridgeBeam, 1)
            var x = -span / 2 + 0.17
            var index = 0
            while x < span / 2 - 0.1 {
                g.add(Toon.rbox(0.3, 0.05, bridgeWidth - 0.1, 0.02, 2), Toon.X(F3(x, 0.05, 0)),
                      index % 2 == 0 ? bridgePlank : bridgePlankDark, 1)
                x += 0.34
                index += 1
            }
            for side in [-bridgeWidth / 2 + 0.05, bridgeWidth / 2 - 0.05] {
                g.add(Toon.rbox(span, 0.08, 0.08, 0.03, 2), Toon.X(F3(0, 0.55, side)), bridgeBeam, 1)
                var post = -span / 2 + 0.15
                while post <= span / 2 - 0.1 {
                    g.add(Toon.rbox(0.1, 0.5, 0.1, 0.03, 2), Toon.X(F3(post, 0.3, side)), bridgeBeam, 1)
                    post += max(0.6, (span - 0.3) / max(1, (span / 0.9).rounded()))
                }
            }
        }
    }

    /// The jetty's width: one tile to walk, and room for the circle round your
    /// feet. It is as high, and goes as far past its tiles, as a bridge.
    static let jettyWidth: Float = 1.7

    /// The mockup's jetty: planks on stout round posts, laid along local x with
    /// the bank at the -x end, where a board slopes down to the grass.
    static func jetty(length: Double) -> SCNNode {
        let span = Float(length) + bridgeSpare
        return cached("jetty-\(Int((span * 10).rounded()))", scale: 1, shadow: false) { g in
            let post = Toon.h("#8A5834")
            let count = max(3, Int((span / 0.42).rounded()))
            let step = span / Float(count)
            for k in 0..<count {
                let x = -span / 2 + (Float(k) + 0.5) * step
                g.add(Toon.rbox(step * 0.94, 0.13, jettyWidth, 0.045, 4), Toon.X(F3(x, bridgeTop - 0.065, 0)),
                      k % 2 == 0 ? Toon.h("#C98C54") : Toon.h("#D79C63"), 1)
            }
            g.add(Toon.rbox(0.5, 0.08, jettyWidth * 0.94, 0.03, 3), Toon.X(F3(-span / 2 - 0.2, 0.075, 0), F3(0, 0, 17)),
                  Toon.h("#D79C63"), 1)
            for x in [-span / 2 + 0.45, 0.15, span / 2 - 0.14] {
                for z in [-jettyWidth / 2 - 0.03, jettyWidth / 2 + 0.03] {
                    g.add(Toon.rcyl(0.115, 0.56, 0.05, 18, 4), Toon.X(F3(x, 0.2, z)), post, 1)
                }
            }
        }
    }

    /// The mockup's red rowing boat, about two tiles long, its bow at +x.
    static func rowingBoat() -> SCNNode {
        cached("rowing-boat", scale: 1, shadow: false) { g in
            let hull = fillet([F2(-1.1, -0.42), F2(0.7, -0.42), F2(1.35, 0), F2(0.7, 0.42), F2(-1.1, 0.42)],
                              [0.28, 0.3, 0.2, 0.3, 0.28], 5)
            let inside = fillet([F2(-0.92, -0.29), F2(0.62, -0.29), F2(1.05, 0), F2(0.62, 0.29), F2(-0.92, 0.29)],
                                [0.2, 0.2, 0.12, 0.2, 0.2], 4)
            let b = g.sub(Toon.X(F3(-0.1, 0, 0), F3(0, 0, 0), 0.92))
            b.add(slab(hull, 0.42, 0.11, 4), Toon.X(F3(0, 0.17, 0), F3(-90, 0, 0)), Toon.h("#E76F5A"), 1)
            b.add(slab(inside, 0.05, 0.02, 2), Toon.X(F3(0, 0.37, 0), F3(-90, 0, 0)), Toon.h("#8E4A3C"), 0)
            for x in [-0.45, 0.3] as [Float] {
                b.add(Toon.rbox(0.22, 0.08, 0.74, 0.03, 3), Toon.X(F3(x, 0.415, 0)), Toon.h("#F4E2BA"), 1)
            }
        }
    }
}
