//
//  MomentArt.swift
//  Loot Wars
//
//  Full-screen washes for the big moments (Nov 2026): the dream border
//  round the win replay, and the dark edge that closes in while you are
//  down. Both hang off the camera, so they cover the screen whatever it
//  is looking at - see GameScene.
//

import SpriteKit
import UIKit

enum MomentArt {

    /// A soft edge of `colour`: clear through the middle, the colour coming in
    /// from `inner` (a share of the way from the middle to a corner) and full
    /// by the corners. Stretched to the screen, so it is drawn square.
    static func vignette(_ colour: UIColor, inner: CGFloat, strength: CGFloat) -> SKTexture {
        let side: CGFloat = 256
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let centre = CGPoint(x: side / 2, y: side / 2)
            let reach = side / 2 * sqrt(2)
            let colours = [colour.withAlphaComponent(0).cgColor,
                           colour.withAlphaComponent(strength * 0.45).cgColor,
                           colour.withAlphaComponent(strength).cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                            colors: colours,
                                            locations: [inner, inner + (1 - inner) * 0.55, 1]) else { return }
            context.cgContext.drawRadialGradient(gradient, startCenter: centre, startRadius: 0,
                                                 endCenter: centre, endRadius: reach,
                                                 options: [.drawsAfterEndLocation])
        }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        return texture
    }

    /// The replay's dream: a dark haze in from the edges, over the blur.
    /// Black since Nov 2026 - it was lilac-white. Heath: "the dreamy blur
    /// should be black to be a bit more dramatic".
    static let dreamHaze = vignette(UIColor(red: 0.02, green: 0.01, blue: 0.04, alpha: 1),
                                    inner: 0.45, strength: 0.88)

    /// Being down: a dark edge closing in.
    static let downEdge = vignette(UIColor(red: 0.08, green: 0.02, blue: 0.06, alpha: 1),
                                   inner: 0.25, strength: 0.85)

    /// The hit that takes you down: a red edge, flashed once.
    static let hitEdge = vignette(UIColor(red: 1, green: 0.16, blue: 0.2, alpha: 1),
                                  inner: 0.35, strength: 0.9)

    /// A soft dark pool, darkest in the middle and gone well before its edge -
    /// something for words to sit over without a card (Nov 2026).
    static let softPool: SKTexture = {
        let side: CGFloat = 128
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let centre = CGPoint(x: side / 2, y: side / 2)
            let colours = [UIColor(white: 0, alpha: 0.55).cgColor,
                           UIColor(white: 0, alpha: 0.32).cgColor,
                           UIColor(white: 0, alpha: 0).cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                            colors: colours, locations: [0, 0.55, 1]) else { return }
            context.cgContext.drawRadialGradient(gradient, startCenter: centre, startRadius: 0,
                                                 endCenter: centre, endRadius: side / 2, options: [])
        }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        return texture
    }()

    /// Shows a texture only towards the edges, fading in smoothly from the
    /// middle - so the blurred map shows round the border and the sharp one
    /// in the middle. For the replay's blur.
    static let edgeOnly: SKShader = {
        let source = """
        void main() {
            vec4 colour = texture2D(u_texture, v_tex_coord);
            vec2 from = (v_tex_coord - vec2(0.5)) * vec2(u_aspect, 1.0);
            float reach = length(from) / (0.5 * length(vec2(u_aspect, 1.0)));
            float edge = smoothstep(0.42, 0.95, reach);
            gl_FragColor = colour * edge;
        }
        """
        let shader = SKShader(source: source)
        shader.uniforms = [SKUniform(name: "u_aspect", float: 1.5)]
        return shader
    }()
}
