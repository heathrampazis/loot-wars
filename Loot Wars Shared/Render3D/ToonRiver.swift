//
//  ToonRiver.swift
//  Loot Wars
//
//  The river and its bridges in 3D (Dec 2026), kept simple this time: flat
//  cartoon bands - a sandy bank, a darker rim, the water and a deeper middle
//  - with a few soft streaks drifting downstream (Stage3D.syncRiver), and
//  plank bridges with rails. See River in Core/Grid.
//

import SceneKit
import simd
import UIKit

extension ToonModels {

    static let riverSand = Toon.h("#E4D29E")
    static let riverRim = Toon.h("#4D90C2")
    static let riverWater = Toon.h("#76C8EE")
    static let riverDeep = Toon.h("#5DB2E2")
    static let bridgeBeam = Toon.h("#8E6240")
    static let bridgePlank = Toon.h("#C79262")
    static let bridgePlankDark = Toon.h("#B6824F")

    /// A flat band `halfWidth` either side of the course, `y` up, in scene
    /// coordinates.
    static func ribbon(_ course: [Vec2], halfWidth: Float, y: Float) -> Mesh {
        var mesh = Mesh()
        guard course.count > 1 else { return mesh }
        var left: [F3] = [], right: [F3] = []
        for index in course.indices {
            let before = course[max(0, index - 1)], after = course[min(course.count - 1, index + 1)]
            var t = after - before
            if t.length < 0.0001 { t = Vec2(x: 1, y: 0) }
            t = t.normalized()
            let n = Vec2(x: -t.y, y: t.x)
            let p = course[index]
            let l = p + n * Double(halfWidth), r = p - n * Double(halfWidth)
            left.append(F3(Float(l.x), y, -Float(l.y)))
            right.append(F3(Float(r.x), y, -Float(r.y)))
        }
        for index in 0..<(course.count - 1) {
            mesh.quad(left[index], right[index], right[index + 1], left[index + 1], F3(0, 1, 0))
        }
        return mesh
    }

    /// The river's banks and bed as one flat model: a sandy bank either side
    /// and darker wet sand under the water, which shows through it.
    static func riverBed(_ course: [Vec2], halfWidth: Double) -> SCNNode {
        let builder = ToonBuilder(scale: 1)
        let h = Float(halfWidth)
        builder.add(ribbon(course, halfWidth: h + 0.42, y: 0.012), Toon.X(), riverSand, 0)
        builder.add(ribbon(course, halfWidth: h + 0.06, y: 0.02), Toon.X(), Toon.h("#C9C29A"), 0)
        builder.add(ribbon(course, halfWidth: h * 0.8, y: 0.021), Toon.X(), Toon.h("#8DB3A0"), 0)
        builder.add(ribbon(course, halfWidth: h * 0.45, y: 0.022), Toon.X(), Toon.h("#5E8F94"), 0)
        return builder.node(castsShadow: false)
    }

    /// The water (Dec 2026, fifth go: "the water still doesnt look right or
    /// transparent, the white in it feels like a fish scale ... still looks
    /// flat like a texture rather than a wavy dynamic water model"). A real
    /// moving surface: a dense strip (a vertex every 0.2 tiles along, 15
    /// across) lifted into a gentle crown and rolled by four travelling
    /// waves, with its normals worked out from those waves so the sun and the
    /// night light catch the slopes as they move. Flat and low at the banks,
    /// and calmed flat under each bridge (bridgeAlong). The colour shader
    /// reads the same waves: clear teal, see-through (more at the banks),
    /// slopes towards the light a shade lighter and away a shade darker. No
    /// white inside the water - only a wavy foam line at each bank.
    static func riverWater(_ course: [Vec2], lengths: [Double], halfWidth: Double,
                           bridgesAlong: [Double] = []) -> (node: SCNNode, material: SCNMaterial) {
        // A point every 0.2 tiles, so the waves have vertices to move.
        var dense: [Vec2] = [], denseLengths: [Double] = []
        for index in 0..<max(0, course.count - 1) {
            let a = course[index], b = course[index + 1]
            let span = lengths[index + 1] - lengths[index]
            let steps = max(1, Int((span / 0.2).rounded(.up)))
            for step in 0..<steps {
                let f = Double(step) / Double(steps)
                dense.append(a + (b - a) * f)
                denseLengths.append(lengths[index] + span * f)
            }
        }
        if let last = course.last, let end = lengths.last {
            dense.append(last)
            denseLengths.append(end)
        }

        var points: [SCNVector3] = [], normals: [SCNVector3] = [], uvs: [CGPoint] = []
        var colours: [SCNVector4] = []
        var indices: [UInt32] = []
        let w = halfWidth + 0.04
        let across = 15
        for index in dense.indices {
            let before = dense[max(0, index - 1)], after = dense[min(dense.count - 1, index + 1)]
            var t = after - before
            if t.length < 0.0001 { t = Vec2(x: 1, y: 0) }
            t = t.normalized()
            let n = Vec2(x: -t.y, y: t.x)
            let p = dense[index]
            for step in 0..<across {
                let side = 1 - 2 * Double(step) / Double(across - 1)
                let q = p + n * (w * side)
                points.append(SCNVector3(Float(q.x), 0.03, -Float(q.y)))
                normals.append(SCNVector3(0, 1, 0))
                uvs.append(CGPoint(x: denseLengths[index], y: side))
                // The way across, for the wave shader's slopes.
                colours.append(SCNVector4(Float(n.x * 0.5 + 0.5), Float(n.y * 0.5 + 0.5), 0, 1))
            }
        }
        let a = UInt32(across)
        for index in 0..<max(0, dense.count - 1) {
            for step in 0..<(across - 1) {
                let i = UInt32(index) * a + UInt32(step)
                indices += [i, i + 1, i + a + 1, i, i + a + 1, i + a]
            }
        }
        let colourData = colours.withUnsafeBufferPointer { Data(buffer: $0) }
        let colourSource = SCNGeometrySource(data: colourData, semantic: .color, vectorCount: colours.count,
                                             usesFloatComponents: true, componentsPerVector: 4,
                                             bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0,
                                             dataStride: MemoryLayout<SCNVector4>.stride)
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: points),
                                             SCNGeometrySource(normals: normals),
                                             SCNGeometrySource(textureCoordinates: uvs),
                                             colourSource],
                                   elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        let material = SCNMaterial()
        material.lightingModel = .blinn
        material.isDoubleSided = true
        material.blendMode = .alpha
        material.writesToDepthBuffer = false
        material.transparency = 1
        // A plain white picture (a texture, not a colour), so the strip's
        // coordinates reach the shaders.
        material.diffuse.contents = UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }
        material.specular.contents = UIColor(white: 0.45, alpha: 1)
        material.shininess = 45
        material.shaderModifiers = [.geometry: waveShader, .surface: waterColourShader]
        material.setValue(Float(0), forKey: "flowTime")
        material.setValue(Float(lengths.last ?? 1), forKey: "flowLength")
        material.setValue(Float(w), forKey: "halfWide")
        var calm = bridgesAlong.prefix(4).map { Float($0) }
        while calm.count < 4 { calm.append(-1000) }
        material.setValue(NSValue(scnVector4: SCNVector4(calm[0], calm[1], calm[2], calm[3])), forKey: "bridgeAlong")
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.castsShadow = false
        node.renderingOrder = 5
        return (node, material)
    }

    /// The water's shape: a crown from bank to bank and four travelling
    /// waves, none at the banks or under a bridge. Normals from the waves'
    /// own slopes. waveSum (the colour shader's copy is waveSumS) must match.
    private static let waveShader = """
    #pragma arguments
    float flowTime;
    float halfWide;
    float4 bridgeAlong;
    #pragma declaration
    float3 waveSum(float s, float a, float t) {
        float2 p = float2(s, a);
        float2 k1 = float2(2.1, 0.8);
        float2 k2 = float2(1.2, -1.6);
        float2 k3 = float2(3.3, 2.4);
        float2 k4 = float2(0.6, 0.35);
        float p1 = dot(k1, p) - 1.7 * t;
        float p2 = dot(k2, p) - 1.2 * t;
        float p3 = dot(k3, p) - 2.4 * t;
        float p4 = dot(k4, p) - 0.9 * t;
        float h = 0.025 * sin(p1) + 0.018 * sin(p2) + 0.008 * sin(p3) + 0.02 * sin(p4);
        float2 g = 0.025 * cos(p1) * k1 + 0.018 * cos(p2) * k2 + 0.008 * cos(p3) * k3 + 0.02 * cos(p4) * k4;
        return float3(h, g.x, g.y);
    }
    float waveCalm(float s, float4 b) {
        float c = smoothstep(1.0, 2.2, abs(s - b.x));
        c = min(c, smoothstep(1.0, 2.2, abs(s - b.y)));
        c = min(c, smoothstep(1.0, 2.2, abs(s - b.z)));
        c = min(c, smoothstep(1.0, 2.2, abs(s - b.w)));
        return c;
    }
    #pragma body
    float2 uv = _geometry.texcoords[0];
    float across = clamp(uv.y, -1.0, 1.0);
    float edge = 1.0 - across * across;
    float calm = waveCalm(uv.x, bridgeAlong);
    float2 side = _geometry.color.xy * 2.0 - 1.0;
    float3 acrossDir = float3(side.x, 0.0, -side.y);
    float3 alongDir = float3(side.y, 0.0, side.x);
    float3 w = waveSum(uv.x, across * halfWide, flowTime);
    float lift = edge * calm;
    _geometry.position.y += 0.07 * lift + w.x * lift;
    float dEdge = -2.0 * across / max(0.3, halfWide);
    float hs = w.y * lift;
    float ha = w.z * lift + (0.07 + w.x) * calm * dEdge;
    _geometry.normal = normalize(float3(0.0, 1.0, 0.0) - alongDir * hs - acrossDir * ha);
    """

    /// Clear teal, see-through, shaded by the same waves; a wavy foam line
    /// at each bank and nothing white inside; faded out past the ends.
    private static let waterColourShader = """
    #pragma arguments
    float flowLength;
    float flowTime;
    float halfWide;
    float4 bridgeAlong;
    #pragma declaration
    float wHash(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }
    float wNoise(float2 p) {
        float2 i = floor(p);
        float2 f = fract(p);
        float2 s = f * f * (3.0 - 2.0 * f);
        float a = wHash(i), b = wHash(i + float2(1.0, 0.0));
        float c = wHash(i + float2(0.0, 1.0)), d = wHash(i + float2(1.0, 1.0));
        return mix(mix(a, b, s.x), mix(c, d, s.x), s.y);
    }
    float wFbm(float2 p) {
        return 0.6 * wNoise(p) + 0.3 * wNoise(p * 2.1 + float2(5.2, 1.3)) + 0.1 * wNoise(p * 4.3 + float2(9.1, 3.7));
    }
    float3 waveSumS(float s, float a, float t) {
        float2 p = float2(s, a);
        float2 k1 = float2(2.1, 0.8);
        float2 k2 = float2(1.2, -1.6);
        float2 k3 = float2(3.3, 2.4);
        float2 k4 = float2(0.6, 0.35);
        float p1 = dot(k1, p) - 1.7 * t;
        float p2 = dot(k2, p) - 1.2 * t;
        float p3 = dot(k3, p) - 2.4 * t;
        float p4 = dot(k4, p) - 0.9 * t;
        float h = 0.025 * sin(p1) + 0.018 * sin(p2) + 0.008 * sin(p3) + 0.02 * sin(p4);
        float2 g = 0.025 * cos(p1) * k1 + 0.018 * cos(p2) * k2 + 0.008 * cos(p3) * k3 + 0.02 * cos(p4) * k4;
        return float3(h, g.x, g.y);
    }
    float waveCalmS(float s, float4 b) {
        float c = smoothstep(1.0, 2.2, abs(s - b.x));
        c = min(c, smoothstep(1.0, 2.2, abs(s - b.y)));
        c = min(c, smoothstep(1.0, 2.2, abs(s - b.z)));
        c = min(c, smoothstep(1.0, 2.2, abs(s - b.w)));
        return c;
    }
    #pragma body
    float2 uv = _surface.diffuseTexcoord;
    float across = clamp(uv.y, -1.0, 1.0);
    float d = abs(across);
    float t = flowTime;
    float lift = (1.0 - across * across) * waveCalmS(uv.x, bridgeAlong);
    float3 w = waveSumS(uv.x, across * halfWide, t);
    float crest = clamp(w.x * lift / 0.06, -1.0, 1.0);
    float slope = clamp(dot(float2(w.y, w.z) * lift, normalize(float2(-0.6, 0.8))) / 0.08, -1.0, 1.0);
    float depth = 1.0 - smoothstep(0.1, 0.95, d);

    float3 shallow = float3(0.40, 0.80, 0.78);
    float3 deep = float3(0.10, 0.49, 0.63);
    float3 col = mix(shallow, deep, depth);
    col *= 1.0 + 0.14 * slope;
    col = mix(col, float3(0.50, 0.86, 0.86), max(0.0, crest) * 0.22);

    float foam = 0.0;
    if (d > 0.76) {
        float wobble = wFbm(float2(uv.x * 2.2 - t * 0.35, across * 2.0 + t * 0.15)) - 0.5;
        foam = smoothstep(0.86, 0.88, d + wobble * 0.14);
    }
    col = mix(col, float3(0.96, 0.99, 1.0), foam);

    float alpha = mix(0.32, 0.62, depth) + max(0.0, crest) * 0.06;
    alpha = max(alpha, foam);
    float ends = smoothstep(0.0, 8.0, uv.x) * smoothstep(0.0, 8.0, flowLength - uv.x);
    _surface.diffuse = float4(col, alpha * ends);
    """

    /// A rock standing out of the river (Dec 2026, from the reference
    /// pictures), with blobs of white foam where it meets the water.
    static func riverRock(_ variant: Int) -> SCNNode {
        let v = variant % 3
        return cached("river-rock-\(v)", scale: 1, shadow: false) { g in
            let s = Float(v)
            let stone = [Toon.h("#9AA3AE"), Toon.h("#B4BBC3"), Toon.h("#C9B496")][v]
            let r: Float = 0.3 + 0.07 * s
            g.add(boulder(r, seed: 11 + s * 3, base: 0.7), Toon.X(F3(0, r * 0.35, 0), F3(0, 35 * s, 0), F3(1, 0.85, 0.9)), stone)
            for k in 0..<10 {
                let a = Float(k) / 10 * 2 * Float.pi + s
                let out = r * 1.02 + 0.04 * sin(Float(k) * 2.3 + s)
                let size = 0.06 + 0.035 * abs(sin(Float(k) * 1.7 + s))
                g.add(Toon.rcyl(size, 0.008, 0.004, 16, 2), Toon.X(F3(cos(a) * out, 0.1, sin(a) * out)), riverFoam, 3)
            }
            g.add(Toon.rcyl(0.035, 0.008, 0.004, 12, 2), Toon.X(F3(r * 1.45, 0.1, r * 0.3)), riverFoam, 3)
            g.add(Toon.rcyl(0.028, 0.008, 0.004, 12, 2), Toon.X(F3(-r * 0.4, 0.1, -r * 1.5)), riverFoam, 3)
        }
    }

    /// A stone lying on the river bed, seen through the water.
    static func riverStone(_ variant: Int) -> SCNNode {
        let v = variant % 3
        return cached("river-stone-\(v)", scale: 1, shadow: false) { g in
            let s = Float(v)
            let stone = [Toon.h("#A9BDB4"), Toon.h("#C3CEC2"), Toon.h("#93AAA6")][v]
            g.add(boulder(0.3 + 0.08 * s, seed: 21 + s * 5, base: 0.2), Toon.X(F3(0, 0.024, 0), F3(0, 50 * s, 0), F3(1, 0.04, 0.75)), stone, 0)
        }
    }

    static let riverFoam = Toon.h("#F6FCFF")

    /// A soft streak on the water.
    static func riverStreak() -> SCNNode {
        cached("river-streak", scale: 1, shadow: false) { g in
            g.add(Toon.rbox(0.5, 0.01, 0.07, 0.035, 2), Toon.X(F3(0, 0.04, 0)), F3(1, 1, 1), 3)
        }
    }

    /// A plank bridge `length` across the water (plus a little onto each
    /// bank), two tiles wide, laid along local x. Low, so people walk on it.
    static func bridge(length: Double) -> SCNNode {
        let span = Float(length) + 1.2
        return cached("river-bridge-\(Int((span * 10).rounded()))", scale: 1) { g in
            g.add(Toon.rbox(span, 0.08, 2.2, 0.03, 2), Toon.X(F3(0, 0.0, 0)), bridgeBeam, 1)
            var x = -span / 2 + 0.17
            var index = 0
            while x < span / 2 - 0.1 {
                g.add(Toon.rbox(0.3, 0.05, 2.1, 0.02, 2), Toon.X(F3(x, 0.05, 0)),
                      index % 2 == 0 ? bridgePlank : bridgePlankDark, 1)
                x += 0.34
                index += 1
            }
            for side in [-1.05, 1.05] as [Float] {
                g.add(Toon.rbox(span, 0.08, 0.08, 0.03, 2), Toon.X(F3(0, 0.55, side)), bridgeBeam, 1)
                var post = -span / 2 + 0.15
                while post <= span / 2 - 0.1 {
                    g.add(Toon.rbox(0.1, 0.5, 0.1, 0.03, 2), Toon.X(F3(post, 0.3, side)), bridgeBeam, 1)
                    post += max(0.6, (span - 0.3) / max(1, (span / 0.9).rounded()))
                }
            }
        }
    }
}
