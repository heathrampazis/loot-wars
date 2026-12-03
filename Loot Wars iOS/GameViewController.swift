//
//  GameViewController.swift
//  Loot Wars
//
//  Created by Heath Rampazis on 28/8/2026.
//

import UIKit
import SpriteKit
import SceneKit
import GameplayKit

class GameViewController: UIViewController {

    /// The SpriteKit view from the storyboard: the whole game, and in 3D the HUD
    /// over a see-through scene.
    private var skView: SKView?

    /// The 3D world (Dec 2026), BEHIND the SpriteKit view. Hidden unless a 3D
    /// match is on - see Stage3D.
    private let sceneView = SCNView(frame: .zero)

    override func loadView() {
        super.loadView()
        guard let storyboardView = view as? SKView else { return }
        skView = storyboardView

        // See-through, so the 3D world shows where the scene draws nothing. A
        // 2D match paints its own background and looks exactly as before.
        storyboardView.allowsTransparency = true
        storyboardView.isOpaque = false
        storyboardView.backgroundColor = .clear

        let container = UIView(frame: storyboardView.frame)
        container.backgroundColor = .black
        container.isMultipleTouchEnabled = true
        sceneView.frame = container.bounds
        storyboardView.frame = container.bounds
        container.addSubview(sceneView)
        container.addSubview(storyboardView)
        view = container
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        sceneView.frame = view.bounds
        skView?.frame = view.bounds
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        Stage3D.shared.attach(sceneView)

        // The menu, not a match. A game that starts before anybody has agreed to
        // play gives you no moment to arrive in and no way to stop without killing
        // the app - and the world is built by GameScene when the menu asks for it,
        // so nothing about a match exists until somebody presses PLAY.
        guard let skView else { return }
        skView.presentScene(MenuScene.newMenuScene())
        
        skView.ignoresSiblingOrder = true
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        // Loot Wars is landscape only - the map needs the width.
        return .landscape
    }

    override var prefersStatusBarHidden: Bool {
        return true
    }
}
