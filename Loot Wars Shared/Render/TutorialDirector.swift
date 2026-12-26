//
//  TutorialDirector.swift
//  Loot Wars
//
//  The tutorial match on screen (Dec 2026, 3D only): your first match. What it
//  teaches, and how it makes sure you get there, is all in Core -
//  TutorialLessons. This puts its words on the card, its arrow on the map and
//  a ring round the stick it means, and nothing else.
//

import SpriteKit
import UIKit

final class TutorialDirector {

    /// The prompt, for GameScene to hang under the match panel.
    let prompt = TutorialPromptNode()
    /// Round the stick a lesson is about - see GameScene.placeTutorialFocus.
    let focusRing = TutorialFocusNode()

    private let lessons = TutorialLessons(teamName: { RenderPalette.colourName(for: $0) })

    /// The lessons are over and the match is yours.
    var isFree: Bool { lessons.isFree }
    var focus: TutorialLessons.Focus? { live ? lessons.focus : nil }

    private var live = false
    private var shownStep: TutorialLessons.Step?
    private var shown = ""
    /// Words waiting to go up, and for how long they have been the same: a
    /// moment, so standing right on the edge of something never makes the card
    /// flicker between two of them.
    private var waiting = ""
    private var waited: TimeInterval = 0
    private var freeFor: TimeInterval = 0

    /// Whether this match is the tutorial: your first in 3D.
    static var wanted: Bool { Stage3D.wanted && !Prefs.tutorialDone }

    /// - Parameters:
    ///   - live: the match is under way - after GO, before the end.
    ///   - raidReady: the RAID tag is up.
    func update(world: World, events: [WorldEvent], dt: TimeInterval, live: Bool, raidReady: Bool) {
        self.live = live
        guard live else {
            Stage3D.shared.guide = nil
            return
        }
        lessons.update(world: world, events: events, dt: dt, raidReady: raidReady)
        Stage3D.shared.guide = lessons.guide

        if shownStep != lessons.step {
            // One done: a tick, and on to the next.
            if shownStep != nil {
                prompt.tick()
                SoundPlayer.shared.play(.collect)
            }
            shownStep = lessons.step
            prompt.setProgress(lessons.number, of: TutorialLessons.count)
            if lessons.isFree { Prefs.tutorialDone = true }
        }

        let words = lessons.title + "\n" + lessons.detail
        waited = words == waiting ? waited + dt : 0
        waiting = words
        if words != shown, waited > 0.15, !lessons.title.isEmpty {
            shown = words
            prompt.show(lessons.title, detail: lessons.detail)
        }

        if lessons.isFree {
            freeFor += dt
            if freeFor > 5 { prompt.dismiss() }
        }
    }
}

/// The tutorial's prompt: a dark rounded card under the match panel with what
/// to do now in large type and how underneath. Pops in with each new step, and
/// a green tick flashes when one is done.
final class TutorialPromptNode: SKNode {

    private let plate = SKShapeNode()
    private let title = SKLabelNode()
    private let detail = SKLabelNode()
    private let tag = SKLabelNode()
    private static let size = CGSize(width: 380, height: 70)

    override init() {
        super.init()
        zPosition = 1060
        isHidden = true
        let size = TutorialPromptNode.size
        plate.path = CGPath(roundedRect: CGRect(x: -size.width / 2, y: -size.height / 2,
                                                width: size.width, height: size.height),
                            cornerWidth: 18, cornerHeight: 18, transform: nil)
        plate.fillColor = SKColor(red: 0.05, green: 0.04, blue: 0.1, alpha: 0.78)
        plate.strokeColor = SKColor(white: 1, alpha: 0.14)
        plate.lineWidth = 1.5
        addChild(plate)
        for label in [title, detail, tag] {
            label.verticalAlignmentMode = .center
            label.horizontalAlignmentMode = .center
            label.zPosition = 1
            addChild(label)
        }
        tag.attributedText = MenuButtonNode.text("TUTORIAL", size: 9, weight: .heavy,
                                                 colour: RenderPalette.menuPlay.face)
        tag.position = CGPoint(x: 0, y: size.height / 2 - 11)
        title.position = CGPoint(x: 0, y: 3)
        detail.position = CGPoint(x: 0, y: -20)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// "TUTORIAL  3/13" on the card's top edge - or just "TUTORIAL".
    func setProgress(_ number: Int?, of total: Int) {
        let words = number.map { "TUTORIAL  \($0)/\(total)" } ?? "TUTORIAL"
        tag.attributedText = MenuButtonNode.text(words, size: 9, weight: .heavy,
                                                 colour: RenderPalette.menuPlay.face)
    }

    func show(_ text: String, detail words: String) {
        isHidden = false
        title.attributedText = MenuButtonNode.text(text, size: 19, weight: .heavy, colour: .white)
        detail.attributedText = MenuButtonNode.text(words, size: 12.5, weight: .semibold,
                                                    colour: SKColor(white: 1, alpha: 0.82))
        let fit = min(1, (TutorialPromptNode.size.width - 24) / max(1, detail.frame.width))
        detail.setScale(fit)
        removeAction(forKey: "show")
        alpha = 0
        setScale(0.85)
        run(.group([.fadeIn(withDuration: 0.15), Motion.pop(to: 1, duration: 0.34, overshoot: 2.2)]),
            withKey: "show")
    }

    /// A step done: a green tick pops over the card.
    func tick() {
        let mark = SKLabelNode()
        mark.attributedText = MenuButtonNode.text("\u{2713}", size: 30, weight: .heavy,
                                                  colour: RenderPalette.menuPlay.face)
        mark.verticalAlignmentMode = .center
        mark.position = CGPoint(x: TutorialPromptNode.size.width / 2 - 26, y: 0)
        mark.zPosition = 3
        mark.setScale(0)
        addChild(mark)
        mark.run(.sequence([Motion.pop(to: 1, duration: 0.25, overshoot: 2.4),
                            .wait(forDuration: 0.4), .fadeOut(withDuration: 0.25), .removeFromParent()]))
    }

    func dismiss() {
        guard !isHidden, action(forKey: "dismiss") == nil else { return }
        run(.sequence([.fadeOut(withDuration: 0.3), .hide()]), withKey: "dismiss")
    }
}

/// A ring round the control on screen the tutorial is asking for (Dec 2026):
/// one breathing on it in the tutorial green, and a fainter one spreading out
/// from it every second or so, so a beginner's eye finds the stick or button
/// the prompt means.
final class TutorialFocusNode: SKNode {

    private let ring = SKShapeNode()
    private let ripple = SKShapeNode()
    private var radius: CGFloat = 0

    override init() {
        super.init()
        zPosition = 1055
        isHidden = true
        let colour = RenderPalette.menuPlay.face
        for shape in [ring, ripple] {
            shape.fillColor = .clear
            shape.strokeColor = colour
            addChild(shape)
        }
        ring.lineWidth = 4
        ripple.lineWidth = 2.5
        ring.run(.repeatForever(.sequence([
            Motion.eased(.scale(to: 1.07, duration: 0.5), Motion.inOut),
            Motion.eased(.scale(to: 1, duration: 0.5), Motion.inOut)
        ])))
        ripple.run(.repeatForever(.sequence([
            .group([.scale(to: 1, duration: 0), .fadeAlpha(to: 0.55, duration: 0)]),
            .group([Motion.eased(.scale(to: 1.4, duration: 0.9), Motion.cubicOut), .fadeOut(withDuration: 0.9)]),
            .wait(forDuration: 0.3)
        ])))
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Rings something this big, in points.
    func fit(_ size: CGFloat) {
        guard abs(size - radius) > 0.5 else { return }
        radius = size
        let path = CGPath(ellipseIn: CGRect(x: -size, y: -size, width: size * 2, height: size * 2),
                          transform: nil)
        ring.path = path
        ripple.path = path
    }
}
