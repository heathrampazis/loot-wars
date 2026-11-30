//
//  RespawnBanner.swift
//  Loot Wars
//
//  Shown only while the local player is dead.
//
//  Without it, dying is just your sprite vanishing with no explanation - the one
//  moment in the game where the player most needs telling what is happening.
//

import SpriteKit

final class RespawnBanner: SKNode {

    private let panel = SKShapeNode(path: CGPath(
        roundedRect: CGRect(x: -120, y: -34, width: 240, height: 68),
        cornerWidth: 16, cornerHeight: 16, transform: nil))

    private let title = GameLabel(fontNamed: "AvenirNext-Bold")
    private let countdown = GameLabel(fontNamed: "AvenirNext-Bold")

    override init() {
        super.init()
        zPosition = 1200
        isHidden = true

        // A plain plate a touch darker than the rest of the HUD. Glass was
        // tried here and is off - see GlassBackdrop.respawn.
        panel.fillColor = GlassBackdrop.respawn ? RenderPalette.shopPanel : RenderPalette.respawnPanel
        panel.strokeColor = .clear
        if GlassBackdrop.respawn, let path = panel.path {
            panel.addChild(GlassNode(path: path, always: true))
        }
        addChild(panel)

        title.text = "RESPAWNING"
        title.fontSize = 15
        title.fontColor = .white
        title.alpha = 0.75
        title.verticalAlignmentMode = .center
        title.position = CGPoint(x: 0, y: 17)
        addChild(title)

        countdown.fontSize = 30
        countdown.fontColor = .white
        countdown.verticalAlignmentMode = .center
        countdown.position = CGPoint(x: 0, y: -13)
        addChild(countdown)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Whether it is meant to be up, so it eases in and out once each way
    /// rather than snapping (Nov 2026). Heath: "the respawn / game over
    /// screen when getting killed needs to be more seamless".
    private var shown = false
    private var lastNumber: String?

    func update(with world: World) {
        guard let player = world.localPlayer, let remaining = player.respawnTimer else {
            if shown { disappear() }
            return
        }

        if !shown { appear() }

        // Out of lives: no countdown, just where you finished. Final already -
        // everyone still in is ahead of you, everyone out before you is behind.
        if player.isOut {
            title.text = "YOU'RE OUT"
            let place = world.standings.firstIndex { $0.team == player.team } ?? 0
            countdown.text = ResultsNode.ordinal(place + 1)
            return
        }

        // Coming back for the last time. Said here, while there is time to
        // read it, rather than once you are back and busy.
        title.text = player.onLastLife ? "NO FLAG: LAST LIFE" : "RESPAWNING"
        let number = "\(max(1, Int(remaining.rounded(.up))))"
        countdown.text = number
        // Each second ticking over gets a small pop.
        if number != lastNumber {
            if lastNumber != nil { Motion.punch(countdown, by: 0.22, rest: 1) }
            lastNumber = number
        }
    }

    /// Eases in a beat after you go down, under the ELIMINATED words.
    private func appear() {
        shown = true
        lastNumber = nil
        removeAction(forKey: "fade")
        isHidden = false
        alpha = 0
        setScale(0.92)
        run(.sequence([
            .wait(forDuration: 0.35),
            .group([Motion.eased(.fadeIn(withDuration: 0.3), Motion.cubicOut),
                    Motion.eased(.scale(to: 1, duration: 0.35)) { Motion.backOut($0, overshoot: 1.6) }])
        ]), withKey: "fade")
    }

    private func disappear() {
        shown = false
        removeAction(forKey: "fade")
        run(.sequence([
            .group([Motion.eased(.fadeOut(withDuration: 0.25), Motion.cubicIn),
                    Motion.eased(.scale(to: 0.94, duration: 0.25), Motion.cubicIn)]),
            .hide()
        ]), withKey: "fade")
    }

    /// Eases away - the results coming up over it.
    func dismiss() {
        guard !isHidden else { return }
        disappear()
    }
}
