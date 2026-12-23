//
//  PartySheetContent.swift
//  Skirmish
//
//  The Party card on the title screen (Dec 2026): make a party or join one with
//  a code, then the lobby - the code to share, who is in, and START. The joining
//  up itself is Party's.
//
//  The code is typed on a keypad of its own rather than the phone's keyboard,
//  which in landscape covers more than half the screen, and which has letters
//  that no code uses.
//

import SpriteKit
import UIKit

final class PartySheetContent: MenuSheetContent {

    let node = SKNode()

    /// What is on the card changed size: lay it out again.
    var onResize: (() -> Void)?
    /// START: the host's match, from this phone.
    var onStart: (() -> Void)?
    /// The share sheet, with this message in it.
    var onShare: ((String) -> Void)?

    private static let keys = Party.letters
    private static let codeLength = Party.codeLength
    private static let rows = PartyRules.mostPlayers

    private enum Page: Equatable {
        case choose, type, wait, lobby
        /// Something went wrong, and what.
        case trouble(String)
    }

    private var page: Page = .choose
    private var typed = ""
    private var width: CGFloat = 0
    private var buttons: [(node: MenuButtonNode, act: () -> Void)] = []
    private var keypad: [(key: Character, node: SKShapeNode, area: CGRect)] = []
    private var codeTiles: [SKLabelNode] = []
    private var codeArea: CGRect = .zero
    private var copied: SKLabelNode?
    /// Taken once a button is on its way down, so a second tap does nothing.
    private var busy = false

    private var party: Party { .shared }

    /// In a lobby, a stray tap beside the card must not leave the party.
    var holdsOpen: Bool { page == .lobby || page == .wait || page == .type }

    func preferredCardWidth(for screen: CGSize) -> CGFloat? { min(screen.width * 0.86, 540) }

    // MARK: - Which page

    /// Opened from the menu, or on the way back from a match.
    func begin() {
        typed = ""
        busy = false
        if let words = party.farewell {
            party.farewell = nil
            page = .trouble(words)
        } else {
            page = PartySheetContent.page(for: party.stage)
        }
    }

    private static func page(for stage: Party.Stage) -> Page {
        switch stage {
        case .none: return .choose
        case .joining: return .wait
        case .lobby, .match: return .lobby
        }
    }

    /// The party changed: somebody came or went, or it got through.
    func refresh() {
        if let words = party.farewell {
            party.farewell = nil
            page = .trouble(words)
            SoundPlayer.shared.play(.error)
        } else if party.stage != .none {
            page = PartySheetContent.page(for: party.stage)
        } else {
            return
        }
        busy = false
        onResize?()
    }

    /// The card was shut.
    func closed() {
        party.leave()
        party.farewell = nil
        page = .choose
    }

    // MARK: - Laying out

    func layOut(width: CGFloat, maxHeight: CGFloat) -> CGFloat {
        self.width = width
        node.removeAllChildren()
        buttons = []
        keypad = []
        codeTiles = []
        codeArea = .zero
        copied = nil

        switch page {
        case .choose: return layOutChoose()
        case .type: return layOutKeypad(maxHeight: maxHeight)
        case .wait: return layOutWords(party.code.isEmpty ? "Signing in to Game Center..." : "Looking for party \(party.code)...",
                                       button: nil)
        case .trouble(let words): return layOutWords(words, button: "OK")
        case .lobby: return layOutLobby(maxHeight: maxHeight)
        }
    }

    private func layOutChoose() -> CGFloat {
        let wide = (width - 16) / 2
        add("CREATE", width: wide, height: 64, tone: RenderPalette.menuPlay,
            at: CGPoint(x: -(wide + 16) / 2, y: -44)) { [weak self] in
            self?.page = .wait
            Party.shared.create()
            self?.onResize?()
        }
        add("JOIN", width: wide, height: 64, tone: RenderPalette.menuInfo,
            at: CGPoint(x: (wide + 16) / 2, y: -44)) { [weak self] in
            self?.typed = ""
            self?.page = .type
            self?.busy = false
            self?.onResize?()
        }
        return 88
    }

    private func layOutWords(_ words: String, button: String?) -> CGFloat {
        let label = write(words, size: 16, weight: .bold, at: CGPoint(x: 0, y: -34))
        label.numberOfLines = 0
        label.preferredMaxLayoutWidth = width - 20
        guard let button else { return 76 }
        add(button, width: 180, height: 50, tone: RenderPalette.menuPlay, at: CGPoint(x: 0, y: -104)) { [weak self] in
            self?.page = .choose
            self?.busy = false
            self?.onResize?()
        }
        return 144
    }

    private func layOutKeypad(maxHeight: CGFloat) -> CGFloat {
        let tall = min(52, maxHeight * 0.2)
        addCode(typed, middle: CGPoint(x: -30, y: -tall / 2 - 2), tile: CGSize(width: tall * 0.94, height: tall))

        let columns = 8, rows = 4
        let gap: CGFloat = 6
        let top = -tall - 16
        let keyHeight = min(40, (maxHeight + top - gap * CGFloat(rows)) / CGFloat(rows))
        let keyWidth = (width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        for (index, key) in PartySheetContent.keys.enumerated() {
            let column = index % columns, row = index / columns
            let spot = CGPoint(x: -width / 2 + keyWidth / 2 + CGFloat(column) * (keyWidth + gap),
                               y: top - keyHeight / 2 - CGFloat(row) * (keyHeight + gap))
            let plate = PanelArt.plate(size: CGSize(width: keyWidth, height: keyHeight), corner: 9)
            plate.position = spot
            node.addChild(plate)
            let label = SKLabelNode()
            label.attributedText = PartySheetContent.ink(String(key), size: 18, weight: .heavy)
            label.verticalAlignmentMode = .center
            label.zPosition = 1
            plate.addChild(label)
            keypad.append((key, plate, CGRect(x: spot.x - (keyWidth + gap) / 2, y: spot.y - (keyHeight + gap) / 2,
                                              width: keyWidth + gap, height: keyHeight + gap)))
        }
        return -top + (keyHeight + gap) * CGFloat(rows) - gap
    }

    private func layOutLobby(maxHeight: CGFloat) -> CGFloat {
        let rowGap: CGFloat = 6
        let bottom: CGFloat = 52
        let rowHeight = min(38, (maxHeight - bottom - 14) / CGFloat(PartySheetContent.rows) - rowGap)
        let listHeight = CGFloat(PartySheetContent.rows) * (rowHeight + rowGap) - rowGap
        let left = width * 0.42, right = width - left - 18
        let leftX = -width / 2 + left / 2, rightX = width / 2 - right / 2

        // The code, and a way to send it.
        write("PARTY CODE", size: 12, weight: .heavy, at: CGPoint(x: leftX, y: -8), faint: true)
        let count = CGFloat(PartySheetContent.codeLength)
        let tile = CGSize(width: min(44, (left - 6 * (count - 1)) / count), height: min(50, listHeight * 0.34))
        addCode(party.code, middle: CGPoint(x: leftX, y: -24 - tile.height / 2), tile: tile)
        codeArea = CGRect(x: leftX - left / 2, y: -30 - tile.height, width: left, height: tile.height + 30)
        let shareHeight = min(44, listHeight - tile.height - 52)
        add("SHARE CODE", width: left - 6, height: shareHeight, tone: RenderPalette.menuInfo,
            at: CGPoint(x: leftX, y: -listHeight + shareHeight / 2)) { [weak self] in
            self?.busy = false
            self?.onShare?("Join my Skirmish party! Tap Party, then Join, and enter this code: \(Party.shared.code)")
        }
        copied = write("Tap the code to copy it", size: 11, weight: .semibold,
                       at: CGPoint(x: leftX, y: -24 - tile.height - 12), faint: true)

        // Who is in.
        for index in 0..<PartySheetContent.rows {
            let y = -rowHeight / 2 - CGFloat(index) * (rowHeight + rowGap)
            addRow(party.members.first { $0.place == index }, size: CGSize(width: right, height: rowHeight),
                   at: CGPoint(x: rightX, y: y))
        }

        // The host starts it; everybody else waits for them.
        let foot = -listHeight - 14 - bottom / 2
        if party.isHost, !party.friends.isEmpty {
            add("START", width: width, height: bottom, tone: RenderPalette.menuPlay,
                at: CGPoint(x: 0, y: foot)) { [weak self] in self?.onStart?() }
        } else {
            let words: String
            if party.isHost {
                words = "Waiting for a friend to join"
            } else if party.stage == .match {
                words = "Starting..."
            } else {
                words = "Waiting for \(party.host?.name ?? "the host") to start"
            }
            write(words, size: 15, weight: .bold, at: CGPoint(x: 0, y: foot), faint: true)
        }
        return listHeight + 14 + bottom
    }

    private func addRow(_ member: Party.Member?, size: CGSize, at spot: CGPoint) {
        let plate = PanelArt.plate(size: size, corner: 10)
        plate.position = spot
        node.addChild(plate)

        let name = SKLabelNode()
        name.horizontalAlignmentMode = .left
        name.verticalAlignmentMode = .center
        name.position = CGPoint(x: -size.width / 2 + 12, y: 0)
        name.zPosition = 1
        plate.addChild(name)

        guard let member else {
            plate.alpha = 0.55
            name.attributedText = PartySheetContent.ink("Empty", size: 14, weight: .semibold, faint: true)
            return
        }
        let you = member.place == party.place
        name.attributedText = PartySheetContent.ink(you ? "\(member.name) (you)" : member.name, size: 15, weight: .bold)
        let tag = SKLabelNode()
        let words = member.place == 0 ? "HOST" : "LVL \(member.level)"
        tag.attributedText = PartySheetContent.ink(words, size: 11, weight: .heavy, faint: true)
        tag.horizontalAlignmentMode = .right
        tag.verticalAlignmentMode = .center
        tag.position = CGPoint(x: size.width / 2 - 12, y: 0)
        tag.zPosition = 1
        plate.addChild(tag)
        // A long name gives way to the tag.
        let room = size.width - 34 - tag.frame.width
        if name.frame.width > room { name.setScale(max(0.6, room / name.frame.width)) }
    }

    /// The code in tiles, with blanks for what is not typed yet.
    private func addCode(_ code: String, middle: CGPoint, tile: CGSize) {
        let letters = Array(code), gap: CGFloat = 6
        let count = CGFloat(PartySheetContent.codeLength)
        let whole = tile.width * count + gap * (count - 1)
        for index in 0..<PartySheetContent.codeLength {
            let plate = SKShapeNode(rect: CGRect(x: -tile.width / 2, y: -tile.height / 2,
                                                 width: tile.width, height: tile.height), cornerRadius: 10)
            plate.fillColor = RenderPalette.menuInk
            plate.strokeColor = .clear
            plate.position = CGPoint(x: middle.x - whole / 2 + tile.width / 2 + CGFloat(index) * (tile.width + gap),
                                     y: middle.y)
            node.addChild(plate)
            let label = SKLabelNode()
            label.verticalAlignmentMode = .center
            label.zPosition = 1
            label.attributedText = PartySheetContent.letter(letters.indices.contains(index) ? letters[index] : nil,
                                                            size: tile.height * 0.56)
            plate.addChild(label)
            codeTiles.append(label)
        }
        guard page == .type else { return }
        // Rubs out the last one.
        let rub = MenuButtonNode(label: "DEL", width: 64, height: tile.height * 0.84, tone: RenderPalette.menuDanger)
        rub.position = CGPoint(x: middle.x + whole / 2 + 52, y: middle.y)
        rub.zPosition = 1
        node.addChild(rub)
        buttons.append((rub, { [weak self] in
            self?.busy = false
            self?.typed = String(self?.typed.dropLast() ?? "")
            self?.showTyped(tileHeight: tile.height)
        }))
    }

    private func showTyped(tileHeight: CGFloat) {
        let letters = Array(typed)
        for (index, label) in codeTiles.enumerated() {
            label.attributedText = PartySheetContent.letter(letters.indices.contains(index) ? letters[index] : nil,
                                                            size: tileHeight * 0.56)
        }
    }

    // MARK: - Touches

    func tap(at point: CGPoint) {
        guard !busy else { return }
        for (button, act) in buttons
        where button.contains(localPoint: CGPoint(x: point.x - button.position.x, y: point.y - button.position.y)) {
            busy = true
            SoundPlayer.shared.play(.select)
            button.press(then: act)
            return
        }
        if let key = keypad.first(where: { $0.area.contains(point) }) {
            press(key.key, key.node)
            return
        }
        if page == .lobby, codeArea.contains(point) {
            UIPasteboard.general.string = party.code
            SoundPlayer.shared.play(.select)
            Haptics.shared.play(.success)
            copied?.attributedText = PartySheetContent.ink("Copied!", size: 11, weight: .heavy)
        }
    }

    private func press(_ key: Character, _ plate: SKShapeNode) {
        guard typed.count < PartySheetContent.codeLength else { return }
        SoundPlayer.shared.play(.select)
        plate.removeAllActions()
        plate.run(.sequence([.scale(to: 0.86, duration: 0.04), .scale(to: 1, duration: 0.1)]))
        typed.append(key)
        if let label = codeTiles.indices.contains(typed.count - 1) ? codeTiles[typed.count - 1] : nil {
            label.attributedText = PartySheetContent.letter(key, size: (label.parent?.frame.height ?? 50) * 0.56)
            Motion.punch(label, by: 0.3, rest: 1)
        }
        guard typed.count == PartySheetContent.codeLength else { return }
        // The last one: straight in.
        busy = true
        node.run(.sequence([.wait(forDuration: 0.25), .run { [weak self] in
            guard let self else { return }
            self.page = .wait
            Party.shared.join(self.typed)
        }]), withKey: "join")
    }

    // MARK: - Bits

    private func add(_ words: String, width: CGFloat, height: CGFloat, tone: RenderPalette.MenuTone,
                     at spot: CGPoint, act: @escaping () -> Void) {
        let button = MenuButtonNode(label: words, width: width, height: height, tone: tone)
        button.position = spot
        button.zPosition = 1
        node.addChild(button)
        buttons.append((button, act))
    }

    @discardableResult
    private func write(_ words: String, size: CGFloat, weight: UIFont.Weight, at spot: CGPoint,
                       faint: Bool = false) -> SKLabelNode {
        let label = SKLabelNode()
        label.attributedText = PartySheetContent.ink(words, size: size, weight: weight, faint: faint)
        label.verticalAlignmentMode = .center
        label.position = spot
        node.addChild(label)
        return label
    }

    private static func ink(_ words: String, size: CGFloat, weight: UIFont.Weight, faint: Bool = false) -> NSAttributedString {
        let middle = NSMutableParagraphStyle()
        middle.alignment = .center
        return NSAttributedString(string: words, attributes: [
            .font: GameFont.of(size: size, weight: weight),
            .foregroundColor: faint ? SKColor(white: 0, alpha: 0.48) : RenderPalette.menuInk,
            .paragraphStyle: middle
        ])
    }

    private static func letter(_ letter: Character?, size: CGFloat) -> NSAttributedString {
        MenuButtonNode.text(letter.map(String.init) ?? "\u{2013}", size: size, weight: .black,
                            colour: letter == nil ? SKColor(white: 1, alpha: 0.35) : .white)
    }
}
