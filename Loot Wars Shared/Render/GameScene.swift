//
//  GameScene.swift
//  Loot Wars
//
//  The seam between the simulation and SpriteKit, and it is allowed to do exactly
//  four things:
//
//    1. turn input into Commands
//    2. run the fixed-step loop
//    3. hand the world to the renderers
//    4. lay out the UI
//
//  If this file starts growing game rules, they belong in a system in Core instead.
//  Notice that tapping a tile does not place a block here - it asks for one.
//  BuildSystem decides whether it happens.
//

import SpriteKit

final class GameScene: SKScene {

    // MARK: - Simulation

    private var world: World!

    /// Commands raised by one-off input (taps), waiting for the next tick.
    private var queuedCommands: [Command] = []

    // MARK: - Rendering

    private let worldLayer = SKNode()

    /// The dark over a night match, or nil by day - see NightOverlay.
    private var night: NightOverlay?
    private let tileRenderer = TileMapRenderer()
    private let claimRenderer = ClaimRenderer()
    private let arcadePadRenderer = ArcadePadRenderer()
    private let treeRenderer = TreeRenderer()
    private let blockRenderer = BlockRenderer()
    private let arcadeRenderer = ArcadeRenderer()
    private let turretRenderer = TurretRenderer()
    private let wallDamageRenderer = WallDamageRenderer()
    private let lootboxRenderer = LootboxRenderer()
    private let supplyRenderer = SupplyDropRenderer()
    private let supplyCompass = SupplyCompassNode()

    /// Says so when you take somebody out - see KillBannerNode.
    private let killBanner = KillBannerNode()
    /// The match's big moments, said big - see AnnouncementNode.
    private let announcement = AnnouncementNode()
    /// The in-match tips - build your walls, loot their chest, hold to sell,
    /// your flag is up. Off (Dec 2026): the tutorial has taught them.
    static let matchTips = false

    /// Counts down the quiet after a raid - see RebuildTimerNode.
    private let rebuildTimer = RebuildTimerNode()
    /// Counts down the build phase (Dec 2026) - see World.inGrace.
    private let graceTimer: RebuildTimerNode = {
        let timer = RebuildTimerNode()
        timer.title = "BUILD PHASE"
        timer.doneTitle = "FIGHT!"
        return timer
    }()
    private var warnedNoWallsAt: CFTimeInterval = -100

    /// Points home when home is off screen - see BaseCompassNode.
    private let baseCompass = BaseCompassNode()

    /// Whether the base was being raided last frame, so the alarm sounds once
    /// when a raid starts rather than every frame of it.
    private var wasRaided = false

    /// What the next kill banner should say, when the kill was more than a kill.
    /// Set by the bounty and defence events, which arrive just ahead of it.
    private var killTitle: String?

    /// Your bounty last frame, so the moment one appears on you can be said.
    private var lastBounty = 0

    /// How many supply drops this screen has already called out, so each one is
    /// announced once, on the frame it lands.
    private var supplyDropsAnnounced = 0

    /// Drops already called out as open, so each one is only shouted about once.
    private var supplyDropsCalledOpen: Set<LootboxID> = []
    private let chestRenderer = ChestRenderer()
    private let spikeRenderer = SpikeRenderer()
    private let flagRenderer = FlagRenderer()

    /// Whether the player can put walls up or take them down by hand. Off (Nov
    /// 2026): your base builds itself as you walk its outline, and that is the
    /// only way. Heath: "the player should only be able to build walls on the
    /// base automatically by walking around". See AssistSystem.
    private static let manualBuilding = false

    /// Whether the leaderboard is on screen at all. Off (Nov 2026).
    private static let showsLeaderboard = true

    private let groundItemRenderer = GroundItemRenderer()
    private let bombRenderer = BombRenderer()
    private let projectileRenderer = ProjectileRenderer()
    private let actorRenderer = ActorRenderer()
    private let gasRenderer = GasRenderer()
    private let effectsRenderer = EffectsRenderer()
    private let placementGhost = PlacementGhost()
    private let blueprint = BlueprintRenderer()
    private let cameraController = CameraController()

    /// Every control and panel, hung off the camera and scaled up on a big screen
    /// so it covers the same share of it as on a phone - see InterfaceScale.
    /// Everything under it is laid out in uiSize rather than size.
    private let hud = SKNode()

    /// How much bigger the interface is drawn here. One on a phone.
    private var uiScale: CGFloat { InterfaceScale.factor(for: size) }

    /// The screen in the interface's own points.
    private var uiSize: CGSize { InterfaceScale.size(for: size) }

    /// The map revision the block layer was last drawn from, so it is only rebuilt
    /// when a tile actually changed.
    private var drawnMapRevision = -1

    // MARK: - UI

    /// Twin sticks: walk with the left, aim and fire with the right.
    ///
    /// Aiming used to be a side effect of walking, which meant you could never
    /// shoot at anything you were not walking towards - and neither could a bot.
    /// Every fight collapsed into two actors marching into each other.
    private let moveStick = JoystickNode()
    ///
    /// The aim stick, always in the bottom-right corner, and the button for your
    /// own chest, which appears in the heal button's spot above it when you are at
    /// your chest. It used to replace the aim stick, which took your shooting away
    /// whenever you walked past a crate or your chest.
    private let aimStick = JoystickNode(glyph: Glyphs.crosshair)
    private let openButton = ActionButtonNode(glyph: Glyphs.chest,
                                              radius: HealButtonNode.radius,
                                              grabRadius: HealButtonNode.grabRadius,
                                              // The HUD's black, like every in-game
                                              // button (Nov 2026) - see throwButton.
                                              fill: RenderPalette.hudPanel,
                                              glass: true, shadow: true)

    /// What that corner is currently for.
    private enum CornerAction: Equatable {
        case aim
        case lootbox
        /// Your own: opens the storage panel. Somebody else's is not on this
        /// button at all - it is shot open, so it belongs to the blaster rather
        /// than to a corner control. See GameConfig.Chest.health.
        case chest(ChestID)
    }

    private var cornerAction: CornerAction = .aim

    private let leaderboard = LeaderboardNode()

    /// The clock and your purse, one row, top middle. The purse lives in there
    /// rather than out here because the panel owns its layout; see MatchPanelNode
    /// for why those two numbers share a plate.
    private let matchPanel = MatchPanelNode()

    /// Opens the shop. A button, on its own, in the top-left corner - where the
    /// health panel used to be.
    ///
    /// It was briefly a wide plate with the purse standing inside it, on the theory
    /// that tapping your own balance should open the shop. What that actually did
    /// was put a 132-point slab in the corner of the map and leave the two numbers
    /// you read mid-fight - the clock and the purse - at opposite ends of the
    /// screen. A button is a button and a readout is a readout.
    ///
    /// 40 rather than 34, because standing on its own it was the hardest thing on
    /// the top edge to find. It also wore a gold ring for one revision, on the
    /// theory that an outline is what separates a control from a readout when they
    /// share a fill - and it does, but it read as loot in the corner of the map and
    /// was the loudest thing on the screen for the thing you press least often.
    /// Plain and bigger, which was what was asked for first.
    ///
    /// 80 points square costs the corner 12 points of height, which everything
    /// below it inherits through cornerBottom. On an SE - where that gap is
    /// tightest - the shop panel still clears the corner by 18 and the floor by 30.
    private static let shopButtonRadius: CGFloat = 40

    private let shopButton = ActionButtonNode(glyph: Glyphs.shoppingBag,
                                              radius: shopButtonRadius, grabRadius: 50,
                                              shape: .roundedSquare,
                                              fill: RenderPalette.hudPanel,
                                              // Grown with the plate, at the same
                                              // 0.73 the button has always worn.
                                              glyphSize: 58,
                                              glass: true, shadow: true,
                                              // The word under the bag, in the
                                              // title screen's lettering.
                                              caption: "SHOP")
    private let shopPanel = ShopPanelNode()

    /// One offer, unprompted, for a few seconds - see QuickBuyNode.
    private let quickBuy = QuickBuyNode()

    /// The base upgrade tag beside you - see BaseUpgradeNode.
    private let baseUpgrade = BaseUpgradeNode()

    /// "TAP TO RAID" over the enemy wall square a bomb in your bag would open
    /// from where you stand (Dec 2026) - see updateRaidMark.
    private let raidTag = MapTagNode.raid()
    /// A token over the kiosk in reach - tap it to shop (Dec 2026).
    private let shopTag = MapTagNode.shop()
    /// OPEN over your own chest in reach - tap it to open it (Dec 2026).
    private let chestTag = MapTagNode.chest()
    /// Where a stink or foam bomb is worth throwing, when one is (Dec 2026) -
    /// see updateThrowMark.
    private let stinkTag = MapTagNode.stink()
    private let foamTag = MapTagNode.foam()
    private var throwSpot: (spot: Vec2, slot: Int, foam: Bool)?
    /// When the shown spot was picked - it stays put on the ground until it
    /// stops being worth it or goes stale (Dec 2026: "foam and gas indicators
    /// shouldnt lock to players, it should lock to ground areas").
    private var throwSpotSince: TimeInterval = 0
    /// The best spot in your base for a trap, turret or kiosk in your bag, and
    /// its PLACE tag (Dec 2026) - see updatePlaceAssist.
    private var placeSuggestion: (type: ItemType, origin: GridPoint)?
    private var placeTag: MapTagNode?
    private var placeTappedAt: TimeInterval = -10
    private var throwTappedAt: TimeInterval = -10
    private var raidWall: GridPoint?
    private var raidTappedAt: TimeInterval = -10

    /// Teaches the one gesture nothing on screen suggests: hold a slot to drop it.
    private let hint = HintNode()

    /// Whether tips are on for this match - read once, from Settings.
    private let tipsOn = Prefs.tipsOn

    /// The hold hint's whole budget for a match.
    ///
    /// One showing, spent only on the moment that earns it: walking over something
    /// and not picking it up - which is the moment a full bag stops being an
    /// abstraction. After that it is gone for the rest of the match, one successful
    /// hold retires it early, and Prefs retires it for good: every lesson in this
    /// game is shown on a first match and never again.
    private var holdHintsLeft = 1
    private var hasUsedHold = false

    /// Whether a wall has been laid THIS MATCH, which is the only thing the build
    /// reminder asks about.
    ///
    /// There used to be a budget beside this, and a count of walls laid, and a flag
    /// in Prefs saying the gesture had been learned for good. All three existed to
    /// retire a lesson, and the reminder is not a lesson - it is the answer to "why
    /// is my base still open", which is a question a player can ask in their tenth
    /// match as easily as their first.
    private var hasBuilt = false

    /// Whether the player was standing in their own claim last frame, so the build
    /// hint fires on ARRIVING home rather than once per frame while standing there.
    /// The same shape as wasBlocked, and for the same reason: a hint is a reaction
    /// to a moment, and "being at home" is a state.
    private var wasHome = false

    /// The same pair, for walking up to somebody else's chest.
    ///
    /// This one exists because a control was REMOVED. Standing at an enemy chest
    /// used to put a crowbar glyph on the corner button, and that button was the
    /// whole of how anybody learned that a chest could be taken. A chest is shot
    /// open now, so the corner keeps the aim stick and there is nothing on screen
    /// to discover - which is fine once you know and impossible before.
    ///
    /// Twice, and it does not expire with the early window the way the selling
    /// lesson does. Raiding happens when a raid happens, which for a player still
    /// finding their feet is often well past the first minute, and a lesson that
    /// has timed out before the situation it teaches has arisen is not a lesson.
    private var wasAtEnemyChest = false
    private var raidHintsLeft = 2

    /// Who killed you, while you are waiting to come back - see aimCamera.
    private var killedBy: ActorID?

    /// Whether the player was already standing on something they could not take.
    ///
    /// The hint fires on the EDGE - the step onto the item - rather than the whole
    /// time somebody is standing on it. Otherwise walking a line of loot with a
    /// full bag re-arms the message over and over and it never leaves the screen,
    /// which is exactly how a two-second hint turns into a permanent one.
    private var wasBlocked = false

    /// When the shop button next waves at somebody who has not been in.
    private var nextNudge: TimeInterval = 0
    private let results = ResultsNode()

    /// The confetti cannons over the win (Nov 2026). The VICTORY! ribbon that
    /// went with them was removed - see VictoryConfettiNode.
    private let victoryConfetti = VictoryConfettiNode()

    /// 3, 2, 1, GO! (Nov 2026) - see startCountdown.
    private let countdown = CountdownNode()

    /// The win replay: what it plays, and the film bars round it (Nov 2026) -
    /// see startReplay.
    private let replayRecorder = ReplayRecorder()
    private let replayFrame = ReplayFrameNode()

    /// The replay's dream border (Nov 2026): the map blurred round the edges,
    /// with a lilac-white haze over it, and the soft flash that cuts in and
    /// out of it. On the camera, under the HUD.
    private let replayDream = SKSpriteNode()
    private let replayHaze = SKSpriteNode(texture: MomentArt.dreamHaze)
    private let replayVeil = SKSpriteNode(color: SKColor(red: 0.97, green: 0.95, blue: 1, alpha: 1),
                                          size: .zero)

    /// The match, blurred, behind the results (Nov 2026) - so the dark glass
    /// card sits over the game it came from rather than over a flat veil.
    /// Kept live, so the dance behind still moves - see refreshGlass.
    private let resultsBlur = SKSpriteNode()

    /// Going down (Nov 2026): ELIMINATED, a red flash, and a dark edge that
    /// stays while you are down - see downMoment.
    private let eliminated = EliminatedNode()
    /// FLAG LOST (Nov 2026) - see flagLostMoment.
    private let flagLost = FlagLostNode()

    /// Where everybody left is, in the final battle (Nov 2026) - see
    /// updateEnemyCompass.
    private let enemyCompass = EnemyCompassNode()
    private var finalBattleCalled = false

    /// The elimination feed, top right (Nov 2026) - see feedLine.
    private let killFeed = KillFeedNode()
    /// Where the feed hangs: under the shop button, and whether it has
    /// stepped down under the quick buy offer - see placeKillFeed.
    private var killFeedTop: CGFloat = 0
    private var killFeedLeft: CGFloat = 0
    private var killFeedLow = false

    /// Knockouts seen this frame, so the elimination that follows them in the
    /// same batch of events is written as OUT.
    private var knockedOutNow: Set<ActorID> = []
    private let hitFlash = SKSpriteNode(texture: MomentArt.hitEdge)
    private let downEdge = SKSpriteNode(texture: MomentArt.downEdge)
    private var downShown = false
    /// 0 up, 1 down, 2 out of lives.
    private var downState = 0

    /// The pause button by the timer, the menu it opens, and whether the match
    /// is stopped. Paused, the world does not step, its animations hold, and
    /// only the menu answers a tap.
    private let pauseButton = PauseButtonNode()

    /// The blurred map behind every control - see GlassBackdrop and GlassNode.
    private let glass = GlassBackdrop()
    private let pauseMenu = PauseMenuNode()
    private var matchPaused = false

    /// The clock in the last ten seconds: a tick each half second, then twice as
    /// fast for the last five. Counted off the match's own time, so a pause
    /// pauses it and nothing ticks after the whistle.
    private var nextTickAt = GameScene.tickFrom
    private var tickIsTock = false
    private static let tickFrom: Double = 10
    private static let tickFastFrom: Double = 5

    private func updateClock() {
        // No clock since flags (Nov 2026) - see Match.timed.
        guard GameConfig.Match.timed, world != nil, !matchDone else { return }
        let left = world.timeRemaining
        guard left > 0 else { return }
        if left > GameScene.tickFrom {
            nextTickAt = GameScene.tickFrom
            return
        }
        guard left <= nextTickAt else { return }

        SoundPlayer.shared.play(tickIsTock ? .tock : .tick)
        tickIsTock.toggle()
        let step = left > GameScene.tickFastFrom ? 0.5 : 0.25
        // From the beat, not from now, so a slow frame does not drift it.
        nextTickAt -= step
        while nextTickAt >= left { nextTickAt -= step }
    }
    private let hotbar = HotbarNode()
    /// Your helmet and blaster, top left (Dec 2026) - see LoadoutNode.
    private let loadout = LoadoutNode()
    private let chestPanel = ChestPanelNode()
    private let respawnBanner = RespawnBanner()

    /// A wash of the perk's own colour over the whole screen, for the instant one
    /// is drunk.
    ///
    /// The one effect in this game that is about the PLAYER rather than about the
    /// world, and the only reason it earns that is what a perk is: a thing you find
    /// twice a match and choose your moment for. Everything else the item does is
    /// drawn on the map and is therefore equally true for a bot - which is correct,
    /// and is also why none of it can ever say "this is happening to YOU".
    ///
    /// Sized from the screen in layOutUI, because the camera zooms and a rectangle
    /// sized once would stop covering the corners the first time somebody opened
    /// the game on an iPad.
    private let perkFlash = SKSpriteNode(color: .white, size: .zero)
    /// The Disco Ball's party on screen while yours runs - see DiscoLightsNode.
    private let discoLights = DiscoLightsNode()
    /// The other power-ups' quieter screen feel - see PerkAmbienceNode.
    private let perkAmbience = PerkAmbienceNode()


    /// The hotbar slot picked out, waiting for a tile.
    ///
    /// ONLY EVER A CHEST OR A MACHINE now. Everything else is spent by the tap that
    /// used to select it - see tapHotbar - so a selection means exactly one thing:
    /// something is waiting to be told where to go.
    ///
    /// Scene state, not world state, and deliberately so: a selection is a thing
    /// this screen remembers between two taps, and the simulation never hears about
    /// it. What crosses into Core is the finished intent - place a chest HERE.
    private var selectedSlot: Int?

    /// Where the thing being placed is currently pointed.
    ///
    /// Scene state like the selection, and for the same reason: an aim is a thing
    /// this screen is holding between two moments of a gesture. What crosses into
    /// Core is the finished intent - put it HERE - and only on release.
    private var ghostOrigin: GridPoint?

    /// One of your own turrets or traps lifted by a hold and being carried
    /// (3D only, Dec 2026). `grab` is where the finger took it, in tiles, so it
    /// moves with the finger rather than jumping to sit under it. `dropped`
    /// counts frames after letting go, while the ghost waits for the move to land.
    private var carry: (type: ItemType, from: GridPoint, grab: Vec2, to: GridPoint, dropped: Int?)?
    /// Whether what is being carried is the placing assistant's ghost rather
    /// than something already standing in the base (Dec 2026).
    private var carryFresh = false

    /// Throws whatever throwable you have picked out, tucked above the corner.
    ///
    /// THIS BUTTON CAME BACK, and it is worth being precise about what was wrong
    /// with it the first time, because "we removed it and put it back" is only not
    /// a circle if something actually changed.
    ///
    /// It used to serve SEVEN item types. Which one it would spend depended on a
    /// selection made on a bar at the other end of the screen, with nothing drawn
    /// between the two to connect them - so the button had no fixed meaning, and
    /// the game had to guess for you what should be in it (see the arming helpers
    /// that went with it). That is what players could not follow, and all of it is
    /// still gone: five of the seven are spent by the tap that used to select them.
    ///
    /// What is left is one job. It exists only while something throwable is in
    /// hand, it wears that thing's own art, and it does the one thing a bomb needs
    /// that a tap cannot do - go off in a direction you chose, with the blaster
    /// still available while you choose it.
    ///
    /// The alternative was putting the throw on the aim stick: pull to aim, release
    /// to throw. It reads beautifully written down and it is wrong in the hand.
    /// Arming a bomb took the trigger away entirely, so you could not shoot back
    /// while holding one, and every touch of the stick became a committed throw
    /// with no way to change your mind - including touches you did not mean, since
    /// a cancelled gesture releases exactly like a deliberate one.
    /// Heals with the best thing you carry - see HealButtonNode.
    private let healButton = HealButtonNode()

    private let throwButton = ActionButtonNode(glyph: Glyphs.lootbox,
                                               radius: 40, grabRadius: 48,
                                               // The HUD's own black (Nov 2026): the
                                               // 60% panel black every other piece of
                                               // the HUD wears - the hotbar, the top
                                               // bar, the shop - rather than the
                                               // lighter stick grey. Heath: it "should
                                               // match the UI on the game, the opaque
                                               // black simple".
                                               fill: RenderPalette.hudPanel,
                                               glass: true, shadow: true)

    /// What the throw button is currently showing, so its glyph is only rebuilt
    /// when the item in hand changes rather than every frame.
    private var throwGlyph: ItemType?

    /// What the ghost is aiming, so a fresh selection starts somewhere sensible
    /// rather than wherever the last one was left pointing.
    private var ghostType: ItemType?

    /// The item picked out of the hotbar that wants a tile, if there is one.
    ///
    /// Asked in three places, so it is one question rather than three spellings of
    /// it - and it reads from the inventory each time, so an item spent, dropped or
    /// stored stops being placeable the same frame.
    private var placingType: ItemType? {
        guard let slot = selectedSlot,
              let type = world?.localPlayer?.inventory.stack(at: slot)?.type,
              type.use == .mapTap else { return nil }
        return type
    }

    /// The slot holding something the aim stick would throw, if one is picked out.
    ///
    /// The mirror of placingType, and it reads from the inventory every time for
    /// the same reason: a bomb spent, dropped or stored stops being throwable on
    /// the same frame, so the stick goes back to shooting without anything having
    /// to remember to put it back.
    private var throwingSlot: Int? {
        guard let slot = selectedSlot,
              let type = world?.localPlayer?.inventory.stack(at: slot)?.type,
              type.use == .thrown else { return nil }
        return slot
    }

    /// The slot holding a heal that has been picked out, if one is. The button
    /// above the corner heals with it - see quickAction.
    private var healingSlot: Int? {
        guard let slot = selectedSlot,
              world?.localPlayer?.inventory.stack(at: slot)?.type.isHealing == true
        else { return nil }
        return slot
    }

    /// How far into a match the drop hint will still offer itself. The opening
    /// third, and no later.
    private static let hintWindow: Double = 0.35

    /// How near an enemy has to be, and how recently you have been shot, for the
    /// screen to stop trying to teach you anything.
    private static let hintCombatRange: Double = 11
    private static let hintCombatQuiet: Double = 4

    /// How long a finger must stay put to become a hold rather than a tap.
    ///
    /// Shorter than the system's half-second long press. This is a game action, not
    /// a context menu, and half a second of nothing happening while you are being
    /// shot at feels like the game has stopped listening.
    private static let holdDuration: TimeInterval = 0.4

    /// The same, for selling off the hotbar - a little longer, because a hold
    /// there now says "SELL +3" and fills up while it waits (HotbarNode.beginHold),
    /// and four tenths was over before anybody could read it. Long enough to see
    /// what is about to happen and let go; short enough not to feel like a menu.
    private static let sellHoldDuration: TimeInterval = 0.65

    private static func holdDuration(for target: PendingPress.Target) -> TimeInterval {
        switch target {
        case .map:    return holdDuration
        case .hotbar: return sellHoldDuration
        }
    }

    #if os(iOS) || os(tvOS)
    /// Which finger owns which control.
    private var moveTouch: UITouch?
    private var aimTouch: UITouch?
    private var throwTouch: UITouch?
    private var healTouch: UITouch?
    private var openTouch: UITouch?

    /// A finger on the shop's cards: a tap (acted on when it lifts) or a swipe
    /// between BUY and SELL, which only becomes clear once it moves.
    private var shopTouch: UITouch?
    private var shopTouchStart: CGPoint = .zero
    private var shopSwiping = false

    /// The finger aiming something onto the map.
    ///
    /// Deliberately NOT a PendingPress. Positioning is a drag, and a drag past the
    /// slop cancels a pending press - so lining a machine up would have quietly
    /// stopped counting as anything. It also has no hold meaning: holding the map
    /// takes a wall down, and doing that while placing a machine on the same spot
    /// is not a gesture anybody wants to discover by accident.
    private var placingTouch: UITouch?

    /// The finger painting a run of wall, and the tiles it has already put one on.
    ///
    /// Not a PendingPress either, and for the same reason placingTouch is not: this
    /// IS the drag a pending press treats as a cancellation. A press on the map has
    /// meant two things - tap to build one, hold to take one down - and a wandering
    /// finger meant neither, which is a whole gesture spent on nothing.
    ///
    /// The set is what keeps a slow finger from queueing the same tile sixty times.
    /// BuildSystem would refuse all but the first, so this is about the commands
    /// and the pops rather than about the walls.
    private var paintTouch: UITouch?
    private var painted: Set<GridPoint> = []

    /// Where the painting finger was last seen, so the gap between two touch
    /// events can be filled in rather than skipped over.
    private var paintedFrom: CGPoint?

    /// A finger that has not yet decided whether it is a tap or a hold.
    ///
    /// One at a time, deliberately. Tapping and holding are opposite meanings of
    /// the same gesture, and two of them resolving at once on different targets is
    /// a class of bug nobody would enjoy reproducing.
    private struct PendingPress {
        enum Target {
            case map
            case hotbar(slot: Int)
        }

        let touch: UITouch
        /// Where the press landed ON SCREEN, in the camera's own space.
        ///
        /// The camera's space rather than the scene's, which is what this used to
        /// be. Two reasons, and the second one was always a bug. The camera is
        /// scaled now, so a scene-space delta is a world measurement and tapSlop -
        /// which is a number of points a thumb moves - would have meant twice as
        /// far on an iPad. And the camera FOLLOWS the player, so a scene-space
        /// origin drifts under a finger that has not moved at all: walk while
        /// holding still and the press would cancel itself. The camera's own space
        /// is neither scaled nor moved by any of that.
        let screenOrigin: CGPoint
        /// Where the press landed on the MAP, captured at press time.
        ///
        /// Not looked up again when the hold fires: the camera follows the player,
        /// so the same point on the screen is a different tile half a second later,
        /// and the wall you pressed is the one you meant.
        let worldOrigin: CGPoint
        let beganAt: TimeInterval
        let target: Target
        /// The hold has already fired, so the release must not act as well.
        var fired = false
    }

    private var pending: PendingPress?

    /// A finger that left a hotbar slot, being watched for a swipe up that
    /// throws the item away (3D, Dec 2026) - see trackSwipe.
    private var swipe: (touch: UITouch, slot: Int, origin: CGPoint, began: TimeInterval)?

    // The slow-frame report (Dec 2026, lag spikes) - see reportSlowFrame.
    private var probeSim: Double = 0
    private var probeSteps = 0
    private var probeLastReport: CFTimeInterval = 0
    private var probeOwn: Double = 0

    /// The finger carrying a defence - see carry.
    private var carryTouch: UITouch?

    /// Slide further than this and it was a drag - neither a tap nor a hold.
    private let tapSlop: CGFloat = 24
    #endif

    // MARK: - Coming in (Nov 2026)

    /// Black over everything for the first few frames, then faded away. The
    /// menu (and Play Again) dip to black before building this scene, so the
    /// match comes up out of the same black - and the first frames, which are
    /// the slowest while textures load, happen under it rather than on screen.
    private var introCover: SKSpriteNode?
    private var introFrames = 0

    private func liftIntroCover() {
        guard let cover = introCover else { return }
        introFrames += 1
        if introFrames <= 3 { warmReplayLook() }
        guard introFrames >= 3, partyIsReady(under: cover) else { return }
        introCover = nil
        replayDream.alpha = 0
        replayHaze.alpha = 0
        cover.run(.sequence([Motion.eased(.fadeOut(withDuration: 0.4), Motion.cubicOut),
                             .removeFromParent()]))
        startCountdown()
    }

    // MARK: - The countdown (Nov 2026)
    //
    // Heath: "When the game begins, it should have a big count down from 3 or
    // something before the game starts just to elevate the beginning of the
    // game. at the moment it kind of just gets straight into it. I want it to
    // transition a little nicer."
    //
    // The match comes up out of black zoomed out over your base, and while
    // 3, 2, 1 lands in the middle of the screen the camera eases in on you.
    // Nothing moves - not you, not the bots - and nothing can be pressed. On
    // GO the controls fade in and the match starts.

    /// False until GO. The world does not step and touches are ignored.
    private var matchLive = false

    /// Your first 3D match is the tutorial (Dec 2026) - see TutorialDirector.
    private var tutorial: TutorialDirector?

    /// How far out the camera starts the countdown, against its usual zoom.
    private static let countdownZoom: CGFloat = 1.12

    /// The controls and panels that wait for GO, and that go away for the win.
    private var matchControls: [SKNode] {
        [moveStick, aimStick, shopButton, hotbar, openButton, throwButton, healButton,
         pauseButton, quickBuy, baseUpgrade, matchPanel]
    }

    private func startCountdown() {
        let base = GridGeometry.zoom(for: size)
        // A gentle push in that has settled by GO (Nov 2026): Heath, on 1.35x
        // easing all the way to GO, "not entirely sure about the zoom, its
        // super close to being right".
        cameraController.node.setScale(base * GameScene.countdownZoom)
        cameraController.node.run(
            Motion.eased(.scale(to: base, duration: CountdownNode.beat * 3 - 0.1), Motion.cubicOut),
            withKey: "cameraZoom")
        countdown.start { [weak self] in self?.goLive() }
    }

    private func goLive() {
        matchLive = true
        for control in matchControls {
            control.run(Motion.eased(.fadeIn(withDuration: 0.3), Motion.cubicOut), withKey: "countdownFade")
        }
    }

    // MARK: - With friends (Dec 2026)
    //
    // The host's scene runs the World as always, with what friends send folded
    // into each step (PartyHost). A friend's scene draws a copy that is kept up
    // to date (PartyGuest). Nothing pauses or slows either way: it is
    // everybody's clock. Out of the match, you watch the rest of it, and the
    // results come up for everybody together.

    enum PartySeat {
        case host
        case friend(PartyStart)
    }

    private var partySeat: PartySeat?
    private var partyHost: PartyHost?
    private var partyGuest: PartyGuest?
    private var isParty: Bool { partySeat != nil }

    /// GO has come from the host.
    private var partyGo = false
    /// When the host stops waiting for a slow phone.
    private var partyWaitFrom: TimeInterval?
    private static let partyPatience: TimeInterval = 15
    /// The host has told everybody how it ended.
    private var partyTold = false
    /// Who you are watching once you are out, and since when you have been.
    private var watching: ActorID?
    private var outSince: TimeInterval?
    /// "WATCHING SAM", or that the host has gone quiet.
    private let partyNote = SKLabelNode()
    private var partyNoteShown = ""

    /// The host's friends' figures: each as far from the ones before as can be,
    /// so nobody starts next door to anybody.
    private static func seats(on map: GeneratedMap, for places: [Int]) -> [Int: ActorID] {
        func home(_ team: TeamID) -> Vec2 { map.claims[team]?.centreTile.center ?? .zero }
        var taken = [map.localTeam], seats = [0: ActorID(map.localTeam.raw)]
        for place in places where place != 0 {
            let free = map.claims.keys.filter { !taken.contains($0) }.sorted { $0.raw < $1.raw }
            func room(_ team: TeamID) -> Double { taken.map { (home($0) - home(team)).length }.min() ?? 0 }
            guard let team = free.max(by: { room($0) < room($1) }) else { break }
            taken.append(team)
            seats[place] = ActorID(team.raw)
        }
        return seats
    }

    /// Called once the World is set up: hands out the bases and listens.
    private func openParty(on generated: GeneratedMap) {
        let party = Party.shared
        party.onEnd = { [weak self] _ in self?.partyEnded() }
        party.onStart = { [weak self] start in
            // The host has gone again while you were still on the results.
            guard let self, self.view != nil else { return }
            Party.shared.enterMatch()
            self.goTo(.friend(start))
        }

        switch partySeat {
        case .host?:
            let friends = party.members.filter { $0.place != 0 }
            let seats = GameScene.seats(on: generated, for: friends.map(\.place))
            let places = seats.keys.sorted()
            let start = PartyStart(generated: generated, places: places, figures: places.compactMap { seats[$0] },
                                   unlocks: world.unlocks, difficulty: world.difficulty, duration: world.duration,
                                   wallsCostItems: world.wallsCostItems, light: Stage3D.timeOfDay.rawValue)
            let host = PartyHost(world: world, start: start,
                                 names: Dictionary(friends.map { ($0.place, $0.name) }, uniquingKeysWith: { a, _ in a }))
            host.send = { place, bytes in Party.shared.send(bytes, to: place) }
            party.onPacket = { [weak host] bytes, place in host?.receive(bytes, from: place) }
            party.onChange = { [weak host] in host?.keep(Party.shared.friends) }
            partyHost = host
            world.setLocalName(Party.shown(Prefs.playerName))
            world.setLocalAssist(true)
            host.sendStart()
        case .friend?:
            let guest = partyGuest
            guest?.send = { bytes in Party.shared.send(bytes, to: nil) }
            guest?.onGo = { [weak self] in self?.partyGo = true }
            party.onPacket = { [weak self] bytes, _ in
                // Settled: the dance, the replay and the results are of the match
                // as it stood.
                guard let self, self.victoryAt == nil, self.results.isHidden else { return }
                self.partyGuest?.receive(bytes)
            }
            party.onChange = nil
        case nil:
            break
        }

        partyNote.verticalAlignmentMode = .center
        partyNote.zPosition = 1040
        hud.addChild(partyNote)
    }

    /// Whether everybody has the map built, so that all the countdowns run
    /// together. Says it is waiting, on the black, meanwhile.
    private func partyIsReady(under cover: SKSpriteNode) -> Bool {
        guard isParty else { return true }
        let now = CACurrentMediaTime()
        if partyWaitFrom == nil {
            partyWaitFrom = now
            partyGuest?.ready(screen: world.visibleHalfExtent)
        }
        if let host = partyHost, !partyGo,
           host.everyoneReady || now - (partyWaitFrom ?? now) > GameScene.partyPatience {
            host.go()
            partyGo = true
        }
        guard !partyGo else {
            cover.removeAllChildren()
            return true
        }
        if cover.children.isEmpty, now - (partyWaitFrom ?? now) > 0.4 {
            let words = SKLabelNode()
            words.attributedText = MenuButtonNode.text("WAITING FOR EVERYONE...", size: 18, weight: .heavy, colour: .white)
            words.verticalAlignmentMode = .center
            words.zPosition = 1
            cover.addChild(words)
        }
        return false
    }

    /// One step of the match: the World's, or on a friend's phone the copy's.
    private func stepWorld(_ dt: Double) {
        let mine = gatherCommands()
        if let guest = partyGuest {
            guest.step(mine[world.localPlayerID] ?? [], dt: dt)
            return
        }
        guard let host = partyHost else { return world.step(commands: mine, dt: dt) }
        world.step(commands: mine.merging(host.commands()) { yours, _ in yours }, dt: dt)
        host.stepped()
    }

    /// The host left, or the line went for good. A match that is already over
    /// here is left alone: the results are still yours to look at.
    private func partyEnded() {
        guard isParty, results.isHidden, victoryAt == nil else { return }
        openMenu()
    }

    /// Out for good in a party match: the ones still in, whoever got you first,
    /// then friends, then anybody.
    private func watched(in world: World) -> Actor? {
        guard isParty, let me = world.localPlayer, me.isOut else {
            watching = nil
            return nil
        }
        if let id = watching, let actor = world.actors[id], !actor.isOut { return actor }
        let left = world.actors.values.filter { !$0.isOut && $0.id != me.id }.sorted { a, b in
            func rank(_ actor: Actor) -> Int { actor.id == killedBy ? 0 : world.isPerson(actor.id) ? 1 : 2 }
            return rank(a) != rank(b) ? rank(a) < rank(b) : a.id.raw < b.id.raw
        }
        watching = left.first?.id
        return left.first
    }

    private func updateParty() {
        guard isParty else { return }
        if outSince == nil, world.localPlayer?.isOut == true, matchLive { outSince = lastUpdateTime }
        // The words over you being out have had their moment.
        if let since = outSince, lastUpdateTime - since > 2.6, !matchDone {
            eliminated.dismiss(animated: true)
            respawnBanner.dismiss()
            if downEdge.action(forKey: "watching") == nil, downEdge.alpha > 0 {
                downEdge.run(.fadeOut(withDuration: 0.4), withKey: "watching")
            }
        }

        var words = ""
        if !matchDone {
            if (partyGuest?.quietFor ?? 0) > 90 {
                words = "WAITING FOR THE HOST..."
            } else if let since = outSince, lastUpdateTime - since > 2.6, let actor = watched(in: world) {
                words = "WATCHING \(actor.name.uppercased())"
            }
        }
        if words != partyNoteShown {
            partyNoteShown = words
            partyNote.isHidden = words.isEmpty
            if !words.isEmpty { Lettering.write(words, on: partyNote, size: 20, maxWidth: 380) }
        }
        partyNote.position = CGPoint(x: 0, y: -uiSize.height / 2 + 46)

        // Nothing for a quarter of a minute: they are not coming back.
        if (partyGuest?.quietFor ?? 0) > 900, !matchDone { Party.shared.loseHost() }

        // The menu does not stay up over the ending.
        if matchDone, matchPaused { resumeMatch() }

        // The last word on how it ended.
        if matchDone, !partyTold {
            partyTold = true
            partyHost?.finish()
        }
    }

    /// Into the next match, by way of the dark.
    private func goTo(_ seat: PartySeat) {
        let cover = SKSpriteNode(color: .black, size: CGSize(width: 6000, height: 6000))
        cover.zPosition = 10_000
        cover.alpha = 0
        cameraController.node.addChild(cover)
        cover.run(.sequence([
            Motion.eased(.fadeIn(withDuration: 0.22), Motion.cubicIn),
            .wait(forDuration: 0.03),
            .run { [weak self] in self?.view?.presentScene(GameScene.newGameScene(party: seat)) }
        ]))
    }

    // MARK: - Fixed timestep

    private var lastUpdateTime: TimeInterval = 0
    private var accumulator: Double = 0

    // MARK: - Setup

    class func newGameScene(party: PartySeat? = nil) -> GameScene {
        // Counted here rather than at the whistle: what it gates is the tutorial,
        // and somebody who quit halfway through their first match has still seen
        // it.
        // Your rank points are worked out on their first read, from whether you
        // have played before - so read them before this counts the match. See
        // Prefs.rankPoints.
        _ = Prefs.rankPoints
        Prefs.matchesStarted += 1

        let scene = GameScene(size: CGSize(width: 1024, height: 768))
        scene.scaleMode = .resizeFill
        scene.partySeat = party
        return scene
    }

    override func didMove(to view: SKView) {
        backgroundColor = RenderPalette.background
        anchorPoint = CGPoint(x: 0.5, y: 0.5)

        // A fresh map every launch. The seed is logged so any map worth keeping -
        // or worth debugging - can be pinned in GameConfig.Map.fixedSeed.
        // Collision shapes for this match: the 3D models' in 3D - see Bodies.
        Bodies.solid = Stage3D.wanted
        GameScene.current = self

        let seed = GameConfig.Map.fixedSeed ?? UInt64.random(in: UInt64.min...UInt64.max)
        print("Skirmish map seed: \(seed)")

        // A friend's match is the host's: the same map, already in it.
        if case .friend(let start)? = partySeat {
            partyGuest = PartyGuest(start: start, place: Party.shared.place)
        }
        let generated: GeneratedMap
        if case .friend(let start)? = partySeat, partyGuest != nil {
            generated = start.generated
        } else {
            generated = MapFactory.generate(seed: seed)
        }
        // The light first: friends are told it with the map.
        if Stage3D.wanted {
            // This match's light, rolled fresh (Dec 2026) - always day for
            // the tutorial, so nothing is hard to see while learning.
            if case .friend(let start)? = partySeat {
                Stage3D.timeOfDay = Stage3D.TimeOfDay(rawValue: start.light) ?? .day
            } else {
                Stage3D.timeOfDay = !isParty && TutorialDirector.wanted ? .day : Stage3D.rollTimeOfDay()
            }
        }
        print("Skirmish map: river \(generated.river != nil ? "yes" : "no"), places \(generated.pois.count), rare sites \(generated.rareSites.count)")
        world = partyGuest?.world ?? World(generated: generated)
        if partyGuest == nil { setUpMatch() }
        if isParty { openParty(on: generated) }

        // Before anything draws an item, so a turret on the floor is in your
        // colour from the first frame - see ItemArt.viewer.
        ItemArt.viewer = world.localPlayer?.team
        drawMatch(generated)
    }

    /// Everything about a match that is decided before its first step. Not a
    /// friend's: the host has decided it.
    private func setUpMatch() {
        // What this match has in it: your level's unlocks, or everything in dev
        // mode - see Progress. Before the first step, so nothing is ever rolled
        // or handed out from a fuller set.
        // With friends, the highest level among you: nobody holds the others back.
        world.unlocks = isParty ? Roadmap.unlocks(atLevel: Party.shared.members.map(\.level).max() ?? Progress.level)
                                : Progress.matchUnlocks
        // And in 3D, without what has no 3D model yet - see Stage3D.withheld.
        if Stage3D.wanted { world.unlocks.withheld = Stage3D.withheld }
        world.duration = Progress.matchLength
        world.sprinting = true
        // 3D only: the flat figure always has a blaster drawn in its hand.
        world.emptyHanded = Stage3D.wanted && GameConfig.Blaster.startsEmptyHanded
        // Walls made of blocks you find (Dec 2026) - the tutorial's too, which
        // starts by finding some.
        // No build phase (Dec 2026: "remove the no build phase") - graceLength
        // stays nought; set it to Match.buildGrace to bring it back.
        let teaching = TutorialDirector.wanted && !isParty
        world.wallsCostItems = true
        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            let count = world.actors[id]?.ai != nil ? GameConfig.Build.botStartingWalls
                                                     : GameConfig.Build.startingWalls
            for _ in 0..<count { _ = world.actors[id]?.inventory.add(.wall) }
        }
        // Your rank's difficulty (Dec 2026) - see Rank. From here the match
        // counts for your rank: walk out and it is last place.
        world.difficulty = Prefs.difficulty
        if teaching {
            // Super easy, and the lessons run it until the end - see
            // TutorialDirector.
            world.difficulty = .easy
            tutorial = TutorialDirector()
        }
        if !isParty { Progress.openRankedMatch() }
        world.setLocalName(Prefs.playerName)
        // You are a player the help is for; how MUCH help is the difficulty's
        // call - see Difficulty.assistAimCone.
        world.setLocalAssist(true)

        // Fresh faces: nobody from the last two matches, then this match's
        // names remembered for the next.
        world.avoidNames(Set(Prefs.recentBotNames))
        Prefs.recentBotNames = world.botNames + Prefs.recentBotNames
    }

    /// Everything that shows it.
    private func drawMatch(_ generated: GeneratedMap) {
        // Bots' bases are no longer built for them on the first frame (Nov
        // 2026): they walk the wall and lay it like you do, and it is the first
        // thing they do - see the opening build in AIBrain.chooseGoal.

        // Before the first frame rather than on whichever frame first needs it -
        // see ArtFit.warm.
        ArtFit.warm(["Chest", "Arcade", "Mini Arcade"])

        tileRenderer.build(from: generated.map, biomes: generated.biomes)
        claimRenderer.build(claims: generated.claims)
        arcadePadRenderer.build(arcades: generated.arcades)
        treeRenderer.build(patches: generated.trees, biomes: generated.biomes)
        effectsRenderer.biomes = generated.biomes
        actorRenderer.biomes = generated.biomes
        arcadeRenderer.build(mapHeight: generated.map.height)
        turretRenderer.build(mapHeight: generated.map.height)
        worldLayer.addChild(tileRenderer.node)
        worldLayer.addChild(claimRenderer.node)
        worldLayer.addChild(arcadePadRenderer.node)

        if world.isNight {
            let overlay = NightOverlay()
            worldLayer.addChild(overlay.node)
            night = overlay
        }

        // On the ground with the claim tint, under everything that stands on it.
        worldLayer.addChild(blueprint.node)

        worldLayer.addChild(actorRenderer.groundNode)
        worldLayer.addChild(treeRenderer.node)
        worldLayer.addChild(blockRenderer.node)
        // Every wall that goes up, heard from where it went up.
        blockRenderer.onWallBuilt = { [weak self] tile in
            guard let self else { return }
            SoundPlayer.shared.play(.block, at: tile.center, heardFrom: self.ears)
            // Yours: a wall going up within arm's reach is one you built.
            if (tile.center - self.ears).length < 2.5 { Haptics.shared.play(.build) }
        }
        worldLayer.addChild(wallDamageRenderer.node)
        worldLayer.addChild(arcadeRenderer.node)
        // Put down: the same thud, then the coin jingle as the gold stars come
        // off it. The jingle is yours only - it is not a sound that carries -
        // so a bot setting one up across the map is just the thud.
        arcadeRenderer.onPlaced = { [weak self] position in
            guard let self else { return }
            SoundPlayer.shared.play(.block, at: position, heardFrom: self.ears)
            guard (position - self.ears).length < 4 else { return }
            self.run(.sequence([.wait(forDuration: 0.12), .run {
                SoundPlayer.shared.play(.token)
            }]))
        }
        arcadeRenderer.onBreak = { [weak self] position in
            guard let self else { return }
            SoundPlayer.shared.play(.arcadeBreak, at: position, heardFrom: self.ears)
        }
        worldLayer.addChild(turretRenderer.node)
        // Put down: the thud of a wall going up, then the chime of a base
        // closing as the barrel spins round - a defence switching on.
        turretRenderer.onBreak = { [weak self] position in
            guard let self else { return }
            SoundPlayer.shared.play(.turretBreak, at: position, heardFrom: self.ears)
        }
        // The crate falls for a little over half a second; the sound's impact is
        // about a tenth of a second in, so it starts just before the landing.
        supplyRenderer.onLand = { [weak self] position in
            guard let self else { return }
            self.run(.sequence([.wait(forDuration: 0.42), .run { [weak self] in
                guard let self else { return }
                SoundPlayer.shared.play(.supplyDrop, at: position, heardFrom: self.ears)
            }]))
        }
        turretRenderer.onFire = { [weak self] position in
            guard let self else { return }
            SoundPlayer.shared.play(.turretShot, at: position, heardFrom: self.ears)
        }
        turretRenderer.onPlaced = { [weak self] position in
            guard let self else { return }
            SoundPlayer.shared.play(.block, at: position, heardFrom: self.ears)
            self.run(.sequence([.wait(forDuration: 0.12), .run { [weak self] in
                guard let self else { return }
                SoundPlayer.shared.play(.complete, at: position, heardFrom: self.ears)
            }]))
        }
        worldLayer.addChild(lootboxRenderer.node)
        lootboxRenderer.onOpened = { [weak self] position in
            guard let self else { return }
            SoundPlayer.shared.play(.lootbox, at: position, heardFrom: self.ears)
        }
        worldLayer.addChild(supplyRenderer.node)
        worldLayer.addChild(chestRenderer.node)
        worldLayer.addChild(spikeRenderer.node)
        worldLayer.addChild(flagRenderer.node)
        worldLayer.addChild(groundItemRenderer.node)
        worldLayer.addChild(bombRenderer.node)
        bombRenderer.onFuseLit = { [weak self] position in
            guard let self else { return }
            SoundPlayer.shared.play(.fuse, at: position, heardFrom: self.ears)
        }
        worldLayer.addChild(projectileRenderer.node)
        worldLayer.addChild(actorRenderer.node)
        worldLayer.addChild(gasRenderer.node)
        worldLayer.addChild(baseUpgrade)
        worldLayer.addChild(effectsRenderer.node)
        worldLayer.addChild(placementGhost.node)
        addChild(worldLayer)

        // The UI rides on the camera, so it stays put on screen while the map moves.
        camera = cameraController.node
        addChild(cameraController.node)
        cameraController.node.addChild(hud)

        // The 3D world (Dec 2026): SceneKit draws the map behind this view, so
        // the 2D map layer is hidden and the scene is see-through. Everything
        // else - the World, the touches, the HUD - is still this scene's.
        if Stage3D.wanted {
            Stage3D.shared.begin(map: generated.map, biomes: generated.biomes, claims: generated.claims,
                                 trees: generated.trees, pois: generated.pois, river: generated.river, by: self)
            worldLayer.isHidden = true
            effectsRenderer.isOff = true
            bombRenderer.isOff = true
            blockRenderer.soundsOnly = true
            backgroundColor = .clear
            cameraController.node.addChild(Stage3D.shared.overlay)
        }

        let cover = SKSpriteNode(color: .black, size: CGSize(width: 6000, height: 6000))
        cover.zPosition = 10_000
        cameraController.node.addChild(cover)
        introCover = cover
        // Waiting for GO - see goLive.
        for control in matchControls { control.alpha = 0 }
        hud.addChild(moveStick)
        hud.addChild(raidTag)
        hud.addChild(shopTag)
        hud.addChild(chestTag)
        hud.addChild(stinkTag)
        hud.addChild(foamTag)
        hud.addChild(aimStick)
        hud.addChild(openButton)
        openButton.isHidden = true
        hud.addChild(throwButton)
        throwButton.isHidden = true
        hud.addChild(healButton)
        healButton.isHidden = true

        // No leaderboard since Nov 2026 (flags): the top panel's players-left
        // count is all the standings the screen shows. Heath: "remove the
        // leaderboard entirely, i just want the player count remaining". Kept
        // in code, just never put on screen - see showsLeaderboard.
        if GameScene.showsLeaderboard { hud.addChild(leaderboard) }
        hud.addChild(matchPanel)
        hud.addChild(shopButton)
        hud.addChild(shopPanel)
        hud.addChild(quickBuy)
        hud.addChild(hint)
        if let tutorial {
            hud.addChild(tutorial.prompt)
            hud.addChild(tutorial.focusRing)
        }
        hud.addChild(supplyCompass)
        hud.addChild(killBanner)
        hud.addChild(announcement)
        hud.addChild(rebuildTimer)
        hud.addChild(graceTimer)
        hud.addChild(baseCompass)
        hud.addChild(results)
        hud.addChild(victoryConfetti)
        hud.addChild(countdown)
        hud.addChild(replayFrame)
        hud.addChild(eliminated)
        hud.addChild(flagLost)
        hud.addChild(killFeed)
        hud.addChild(enemyCompass)
        for (wash, z) in [(downEdge, CGFloat(505)), (hitFlash, 506), (replayDream, 520),
                          (replayHaze, 521), (replayVeil, 522), (resultsBlur, 1490)] {
            wash.zPosition = z
            wash.alpha = 0
            cameraController.node.addChild(wash)
        }
        hud.addChild(pauseButton)
        hud.addChild(pauseMenu)
        hud.addChild(hotbar)
        hud.addChild(loadout)
        hud.addChild(chestPanel)
        hud.addChild(respawnBanner)

        // Over the map and UNDER every control, so a flash never washes out the
        // stick you are holding or the bar you are reading. It is drawn on the
        // camera, so it covers the screen wherever the camera is.
        perkFlash.zPosition = 500
        perkFlash.alpha = 0
        perkFlash.isHidden = true
        cameraController.node.addChild(perkFlash)
        cameraController.node.addChild(discoLights)
        cameraController.node.addChild(perkAmbience)
        layOutUI()

        syncRenderers()

        #if os(iOS)
        // A call, a notification pulled down, the app switcher: the match stops
        // and waits rather than carrying on without you.
        NotificationCenter.default.addObserver(self, selector: #selector(appWillResignActive),
                                               name: UIApplication.willResignActiveNotification,
                                               object: nil)
        #endif
    }

    override func willMove(from view: SKView) {
        NotificationCenter.default.removeObserver(self)
        Stage3D.shared.end(by: self)
        // Not when the next match is already up: the shapes are its by now.
        if GameScene.current == nil || GameScene.current === self { Bodies.solid = false }
    }

    /// The match on the screen. One going away must not put back what the one
    /// taking over from it has just set.
    private static weak var current: GameScene?

    #if os(iOS)
    @objc private func appWillResignActive() {
        // A party match does not wait - see pauseMatch.
        guard !isParty else { return }
        pauseMatch()
    }
    #endif

    /// Where the controls and panels are on screen right now, for the edge
    /// markers to keep off - see EdgeMarker. Only what is showing.
    private func hudFrames() -> [CGRect] {
        // Measured once a frame, however many markers ask. Measuring walks every
        // node under each control, and both compasses used to do it separately.
        if let held = hudFrameCache, held.time == lastUpdateTime { return held.rects }

        let parts: [SKNode] = [hotbar, moveStick, aimStick, healButton, throwButton,
                               openButton, shopButton, quickBuy, matchPanel, pauseButton]
            + (GameScene.showsLeaderboard ? [leaderboard as SKNode] : [])
        let rects = parts.filter { !$0.isHidden && $0.alpha > 0.01 }
            .map { $0.calculateAccumulatedFrame() }
        hudFrameCache = (lastUpdateTime, rects)
        return rects
    }

    private var hudFrameCache: (time: TimeInterval, rects: [CGRect])?

    // MARK: - Pausing

    /// Stops the match and shows the pause menu. Not once it is over.
    private func pauseMatch() {
        guard world != nil, !matchPaused, !matchDone, results.isHidden else { return }
        matchPaused = true

        // Let go of everything held, so nothing is still firing or walking when
        // the match comes back.
        #if os(iOS) || os(tvOS)
        let held = [moveTouch, aimTouch, throwTouch, healTouch, openTouch].compactMap { $0 }
        releaseControls(matching: Set(held))
        #endif

        // With friends it only covers your screen: the match carries on.
        if !isParty {
            worldLayer.isPaused = true
            countdown.isPaused = true
        }
        let place = world.localPlayer.flatMap { player in
            world.standings.firstIndex { $0.team == player.team }
        }
        _ = place
        pauseMenu.show(flagStanding: world.localPlayer.map { !world.flagLost($0.team) } ?? true, party: isParty)
    }

    private func resumeMatch() {
        guard matchPaused else { return }
        matchPaused = false
        worldLayer.isPaused = false
        countdown.isPaused = false
        pauseMenu.hide()
        guard !isParty else { return }
        // The clock starts again from now, not from when it stopped.
        lastUpdateTime = 0
        accumulator = 0
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        layOutUI()
    }

    /// How much of each short edge is eaten by the notch, the island or the
    /// rounded corner, in points.
    ///
    /// BOTH EDGES, and asking only about one was the bug. This read
    /// safeAreaInsets.right and nothing else, on the reasoning that in landscape
    /// the island lands in the top-right corner - which is true of exactly one of
    /// the two landscape rotations. Turn the phone the other way and the whole
    /// inset moves to the LEFT edge, where nothing was asking about it, so the
    /// panels in that corner sat under the island while the leaderboard opposite
    /// them politely inset itself away from nothing at all.
    ///
    /// Nothing here decides which way up the phone is. It reads both numbers and
    /// applies each to its own side, so whichever edge is eaten is the edge that
    /// moves and the other one stays where it was.
    /// Supply drops: called out when one lands, and pointed at from the edge of
    /// the screen while it is out of sight - see SupplyCompassNode.
    private func updateSupplyDrops() {
        // A fresh match starts the count again.
        if world.supplyDropsSent < supplyDropsAnnounced {
            supplyDropsAnnounced = 0
            supplyDropsCalledOpen = []
        }

        // And again the moment one opens, which is when it matters: whoever gets
        // there first takes it.
        // A sound only now (Nov 2026): the compass already counts it down to
        // open, and "too many alerts" - Heath.
        for drop in world.supplyDrops where !drop.isLocked && !supplyDropsCalledOpen.contains(drop.id) {
            supplyDropsCalledOpen.insert(drop.id)
            SoundPlayer.shared.play(.notification)
        }

        if world.supplyDropsSent > supplyDropsAnnounced {
            supplyDropsAnnounced = world.supplyDropsSent
            SoundPlayer.shared.play(.notification)
            // No words (Dec 2026: "reduce a lot of the notifications ... the
            // player knows how to play from the tutorial"): the sound, and the
            // supply compass, which already points at it and counts it down.
        }

        // Where each drop is relative to the middle of the screen, in the screen
        // points the interface is laid out in: the camera's scale undone, since
        // the interface hangs off the camera and is not zoomed with the map.
        let zoom = max(GridGeometry.zoom(for: self.size) * uiScale, 0.0001)
        let size = uiSize
        let eye = cameraController.node.position

        let targets = world.supplyDrops.map { drop -> SupplyCompassNode.Target in
            let spot = GridGeometry.point(for: drop.position)
            return SupplyCompassNode.Target(
                id: drop.id,
                offset: CGPoint(x: (spot.x - eye.x) / zoom, y: (spot.y - eye.y) / zoom),
                secondsLeft: drop.isLocked ? Int(drop.lockTimer.rounded(.up)) : nil)
        }

        // Kept in from the edges, the notch and the home bar, so a marker is
        // never half off the glass.
        let edge: CGFloat = 38
        let bounds = CGRect(x: -size.width / 2 + safeLeft + edge,
                            y: -size.height / 2 + edge,
                            width: size.width - safeLeft - safeRight - edge * 2,
                            height: size.height - edge * 2)
        supplyCompass.update(targets: targets, bounds: bounds, avoiding: hudFrames())
    }

    /// The final battle (Nov 2026). Heath: "At the end of the game it also
    /// shouldn't be so difficult to find the players, it should feel like a
    /// final battle, where they are hunting you as well." Once only a few are
    /// left in (AI.finalBattleAt) an arrow in each opponent's colour rides the
    /// screen edge towards them - except
    /// while they are hidden, invisible or in foam. The bots are coming for you
    /// meanwhile - see AIBrain.endgamePush.
    private func updateEnemyCompass() {
        // Only for the last few (Dec 2026) - see AI.enemyMarkersAt.
        guard world.finalBattle, world.stillIn <= GameConfig.AI.enemyMarkersAt,
              !matchDone, matchLive, let me = world.localPlayer else {
            enemyCompass.update(targets: [], bounds: .zero)
            return
        }

        // No banner for it (Nov 2026): Heath, "i dont want the banner FINAL
        // BATTLE / THEY ARE COMING FOR YOU". The arrows say it.
        _ = finalBattleCalled

        let zoom = max(GridGeometry.zoom(for: self.size) * uiScale, 0.0001)
        let size = uiSize
        let eye = cameraController.node.position
        let targets = world.actors.keys.sorted(by: { $0.raw < $1.raw }).compactMap { id -> EnemyCompassNode.Target? in
            guard let other = world.actors[id], other.team != me.team, other.isAlive,
                  !other.isOut, !other.isHidden else { return nil }
            let spot = GridGeometry.point(for: other.position)
            return EnemyCompassNode.Target(
                id: id,
                offset: CGPoint(x: (spot.x - eye.x) / zoom, y: (spot.y - eye.y) / zoom),
                colour: RenderPalette.vibrantColour(for: other.team))
        }
        let edge: CGFloat = 38
        let bounds = CGRect(x: -size.width / 2 + safeLeft + edge,
                            y: -size.height / 2 + edge,
                            width: size.width - safeLeft - safeRight - edge * 2,
                            height: size.height - edge * 2)
        enemyCompass.update(targets: targets, bounds: bounds, avoiding: hudFrames())
    }

    private var safeLeft: CGFloat {
        #if os(iOS) || os(tvOS)
        return (view?.safeAreaInsets.left ?? 0) / uiScale
        #else
        return 0
        #endif
    }

    private var safeRight: CGFloat {
        #if os(iOS) || os(tvOS)
        return (view?.safeAreaInsets.right ?? 0) / uiScale
        #else
        return 0
        #endif
    }

    /// The pair this interface was last laid out against - left in x, right in y.
    private var laidOutForInsets = CGPoint(x: -1, y: -1)

    /// The insets are not known when the scene first lays itself out, and they
    /// change on rotation. Rather than hunt for the callback that covers both, this
    /// notices the values moving - two float compares a frame, against a reposition
    /// that is a handful of assignments.
    ///
    /// Scoped to the READOUTS on purpose, and that line has not moved. Laying the
    /// whole interface out from the safe area put the sticks sixty points inboard
    /// and you did not like it, so the controls still measure from the glass -
    /// where your thumbs are is a fact about your hands rather than about the
    /// hardware. What changed is which readouts: it is the panels in both top
    /// corners now, not just the one on the right.
    private func repositionForSafeAreaIfNeeded() {
        guard laidOutForInsets != CGPoint(x: safeLeft, y: safeRight) else { return }
        layOutUI()
    }

    /// The screen takes the colour of what you just drank, and lets it go.
    ///
    /// Short and not very strong - a fifth of a second up, a third back down, and
    /// it never passes a third of an alpha. A power-up is drunk in the middle of a
    /// fight, usually because the fight is going badly, and an effect that blanked
    /// the screen for half a second would be at its most spectacular exactly when
    /// it could get you killed. This is a flourish, not a cutaway.
    ///
    /// Under the controls - see where it is parented - so the stick under your
    /// thumb and the health bar you are reading are never washed out by it.
    private func flashScreen(for perk: Perk) {
        perkFlash.removeAllActions()
        perkFlash.color = RenderPalette.colours(for: perk, at: 0).bright
        perkFlash.isHidden = false
        perkFlash.alpha = 0

        perkFlash.run(.sequence([
            .fadeAlpha(to: 0.30, duration: 0.09),
            .fadeAlpha(to: 0.12, duration: 0.12),
            .fadeOut(withDuration: 0.34),
            .hide()
        ]))
    }

    private func layOutUI() {
        // How far in the camera has to sit to show the same amount of world as a
        // phone - see GridGeometry.zoom. One on a phone, about a half on an iPad.
        //
        // On the CAMERA rather than on the world layer, because the interface is
        // parented to the camera and a camera's own children are drawn at their
        // natural point size whatever it is scaled to. So the map zooms and the
        // buttons do not, which is the whole reason the HUD hangs off the camera.
        let zoom = GridGeometry.zoom(for: self.size)
        cameraController.node.setScale(zoom)
        hud.setScale(uiScale)

        // Tell the simulation how much of the map this screen is actually showing,
        // so bots will not open fire from somewhere the player cannot look. Done
        // here because this is where the size is known, and it is the only thing
        // Render ever pushes INTO the world - a plain number, no SpriteKit.
        //
        // Through the zoom, and it has to be: this is the rectangle the player can
        // SEE, and on a pulled-in camera that is a good deal less of the map than
        // the screen is points wide.
        if world != nil {
            world.visibleHalfExtent = Vec2(
                x: Double(self.size.width / 2 * zoom / GridGeometry.tileSize),
                y: Double(self.size.height / 2 * zoom / GridGeometry.tileSize))
        }

        // From here on, the screen as the interface sees it: the same as size on
        // a phone, and size with the scale taken out on a tablet.
        let size = uiSize

        let margin: CGFloat = 110

        // Left-handed controls (Settings) mirror the two sticks, and the throw
        // button goes with the aim stick. Everything else stays where it is.
        let side: CGFloat = Prefs.leftHanded ? -1 : 1

        moveStick.position = CGPoint(x: -side * (size.width / 2 - margin),
                                     y: -size.height / 2 + margin)
        aimStick.position = CGPoint(x: side * (size.width / 2 - margin),
                                    y: -size.height / 2 + margin)

        // Right edges flush with the stick below it, and tucked down close.
        //
        // The offset is solved, not eyeballed. This button has to be offered a
        // touch BEFORE the aim stick (see touchesBegan), because it sits inside the
        // stick's 120pt grab radius and would otherwise never be pressed at all.
        // That priority then makes its OWN grab radius the hazard: no part of the
        // stick you can see may fall inside it, or a thumb meaning to aim would
        // throw a bomb instead. So the centres must stay further apart than
        // 48 + 62 = 110, and moving right buys some of that distance back - which
        // is what lets it come down as far as it has.
        //
        // The heal button shares the spot. Only one of the two is ever up - see
        // quickAction - so the thumb always goes to the same place.
        throwButton.position = CGPoint(
            x: aimStick.position.x + side * (JoystickNode.baseRadius - 40),
            y: aimStick.position.y + 115)
        healButton.position = throwButton.position
        // Your chest's button takes the same spot too - the aim stick stays the
        // aim stick, always.
        openButton.position = throwButton.position

        // Generously oversized rather than exactly the screen: the camera can be
        // mid-shake when this plays, and a rectangle cut to the glass would show a
        // hard edge sliding in from one side.
        perkFlash.size = CGSize(width: self.size.width * 1.3, height: self.size.height * 1.3)
        discoLights.layOut(for: self.size)
        perkAmbience.layOut(for: self.size)

        // The top-left corner itself, plus whatever the hardware is eating off the
        // left edge. Everything in that corner is measured from this one point, so
        // the block moves together.
        let inset: CGFloat = 16
        let corner = CGPoint(x: -size.width / 2 + inset + safeLeft,
                             y: size.height / 2 - inset)

        // Mirrored in the opposite corner, off its own edge's inset.
        //
        // In landscape the island eats about sixty points off one short edge, and
        // WHICH edge depends on which way round the phone is being held. This used
        // to be the only thing in here that inset itself at all, and it only ever
        // asked about the right - so held the other way it moved away from an edge
        // that was clear while the panels opposite it sat under the island. Both
        // corners ask about their own side now.
        //
        // The sticks still measure from the glass: this is a thing you read rather
        // than a thing you press, and readouts are what have to get out of the way.
        leaderboard.position = CGPoint(x: size.width / 2 - inset - safeRight,
                                       y: size.height / 2 - inset)
        laidOutForInsets = CGPoint(x: safeLeft, y: safeRight)

        // The one strip of the top edge nothing else wants: the shop button holds
        // the left corner, the leaderboard the right, and the middle is clear on
        // every size those two fit on. Its origin is its own top edge, so it wants
        // a top edge and nothing else.
        //
        // 176 across and centred. On an SE - the tightest screen - that finishes
        // 161 points clear of the button and 37 clear of the leaderboard, and both
        // of those grow on every larger phone.
        matchPanel.position = CGPoint(x: 0, y: size.height / 2 - inset)
        // One spot for every notice, under the match panel - the kill banner, the
        // hints and the rebuild countdown all use it, one at a time. See
        // updateNotices for who gets it.
        let noticeY = matchPanel.position.y - MatchPanelNode.size.height
            - 10 - KillBannerNode.height / 2
        killBanner.restingY = noticeY
        // Upper middle, between the notices and your figure.
        announcement.position = CGPoint(x: 0, y: size.height * 0.15)
        announcement.setScale(min(1, size.width / 520))
        rebuildTimer.position = CGPoint(x: 0, y: noticeY)
        graceTimer.position = CGPoint(x: 0, y: noticeY)
        results.layOut(for: size)
        pauseMenu.layOut(for: size)

        // Just left of the timer, its top edge level with the timer's.
        pauseButton.position = CGPoint(
            x: matchPanel.position.x - matchPanel.width / 2 - 10 - PauseButtonNode.side / 2,
            y: matchPanel.position.y - PauseButtonNode.side / 2)

        // IN the corner, where the health panel used to be. Nothing to clamp
        // against: it is square, it starts at the corner, and the nearest thing to
        // it is the centred panel a long way off to the right.
        let radius = GameScene.shopButtonRadius
        shopButton.position = CGPoint(x: corner.x + radius, y: corner.y - radius)

        // The hotbar's origin is its own centre, so it only needs a bottom edge.
        hotbar.position = CGPoint(x: 0,
                                  y: -size.height / 2 + inset + HotbarNode.size.height / 2)

        // Hung in the gap between the HUD and the hotbar, measured rather than
        // guessed at, so it lands correctly on every screen instead of on the one
        // this was written against.
        //
        // Not stacked directly on the hotbar: that put the panel's bottom-left
        // corner inside the move stick's grab radius, which is deliberately far
        // wider than the stick you can see. The stick gets first refusal on every
        // touch, so the leftmost slot would have quietly stopped responding.
        // The bottom of the corner, which is what everything below it hangs off -
        // the quick offer, the hint, the chest panel and the shop panel.
        let cornerBottom = shopButton.position.y - radius
        let hotbarTop = hotbar.position.y + HotbarNode.size.height / 2
        chestPanel.position = CGPoint(x: 0, y: (cornerBottom + hotbarTop) / 2)

        // Hung in the gap the hotbar leaves behind: centred between the bottom of
        // the HUD and the bottom of the screen.
        //
        // Not the middle of the screen, which is where this sat first. The panel is
        // 230 tall and an SE gives it 234 points down there, so centring it moved
        // the whole thing up over the health bar - and health is the one number you
        // are still reading while you decide whether to buy a bandage. Hung here it
        // clears the HUD by a point on the smallest phone and by plenty on every
        // other one, which is also why the panel's own height is capped where it
        // is: it is sized to the gap it lives in.
        shopPanel.position = CGPoint(
            x: 0,
            y: (cornerBottom + (-size.height / 2 + 12)) / 2)
        shopPanel.fitScale = min(1, (size.width - safeLeft * 2 - 24) / ShopPanelNode.panelSize.width)
        if shopPanel.isOpen { shopPanel.setScale(shopPanel.fitScale) }

        // Hung under the health panel, left edges flush with it. It is a reading
        // of your purse as much as an offer, so it belongs with the other numbers
        // about you rather than out among the controls - and the top-left corner is
        // where the eye already goes for those.
        //
        // Still offered to a finger BEFORE the move stick in touchesBegan: on a
        // phone this small the stick's grab circle reaches most of the left-hand
        // side, and the stick gets first refusal on everything it covers.
        quickBuy.position = CGPoint(
            x: corner.x + QuickBuyNode.size.width / 2,
            y: cornerBottom - 10 - QuickBuyNode.size.height / 2)

        // The elimination feed hangs under the shop button, against the left
        // edge (Nov 2026), stepping down under the quick buy offer while that
        // is showing - see placeKillFeed.
        killFeedTop = cornerBottom - 10
        killFeedLeft = corner.x
        // In 3D there is no shop button or quick buy up there (the kiosks are
        // the shop), so it takes the corner itself (Dec 2026: "make the kill
        // feed in the top left").
        if kioskShop { killFeedTop = corner.y }
        // The loadout takes the very corner in 3D, and the feed hangs under it.
        loadout.position = corner
        loadout.isHidden = !kioskShop || matchDone || replayClip != nil
        if kioskShop { killFeedTop = corner.y - LoadoutNode.size.height - 10 }
        killFeed.removeAction(forKey: "spot")
        killFeed.position = CGPoint(x: killFeedLeft, y: killFeedTop)
        killFeedLow = false

        // The strip directly under the health panel, centred: the one band of
        // screen nothing else occupies mid-match. Measured off the HUD rather than
        // off the top edge, so it follows the panel if that ever changes height -
        // which it just did, when the ammo bar came out.
        hint.position = CGPoint(x: 0, y: matchPanel.position.y - MatchPanelNode.size.height
                                     - 10 - KillBannerNode.height / 2)
        // The tutorial's prompt in the same strip, a little lower for its size.
        tutorial?.prompt.position = CGPoint(x: 0, y: matchPanel.position.y - MatchPanelNode.size.height - 50)

    }

    // MARK: - Loop

    /// The time since the last frame, rounded to the screen's beat when it is
    /// within a hair of it (Dec 2026: lag spikes that pausing cleared).
    ///
    /// The clock wobbles by a few hundredths of a millisecond a frame, and the
    /// world moves in whole sixtieths. With nothing left over, the wobble
    /// alone decided whether a frame moved the world not at all or twice: at
    /// sixty frames a second it still juddered, for seconds at a time, until
    /// something nudged the clock - pausing, say. In steps of 1/120 so a
    /// faster screen is even too.
    private static func evened(_ passed: TimeInterval) -> TimeInterval {
        let beat = 1.0 / 120
        let whole = (passed / beat).rounded() * beat
        return whole > 0 && abs(passed - whole) < 0.002 ? whole : passed
    }

    override func update(_ currentTime: TimeInterval) {
        let frameStarted = CACurrentMediaTime()
        defer { reportSlowFrame(since: frameStarted) }
        guard world != nil else { return }
        liftIntroCover()

        // Paused: nothing moves, and the clock is held so that resuming does not
        // try to catch up on the time spent in the menu.
        if matchPaused, !isParty {
            lastUpdateTime = currentTime
            accumulator = 0
            return
        }

        if lastUpdateTime == 0 { lastUpdateTime = currentTime }
        let passed = GameScene.evened(currentTime - lastUpdateTime)
        frameDelta = min(0.25, passed)
        reportLateFrame()
        // Slow motion and hit-stop (Nov 2026): the world's clock runs slower
        // for a moment - see timeScale.
        let scale = timeScale(at: currentTime)
        accumulator += passed * scale
        lastUpdateTime = currentTime

        // After a stall (breakpoint, app backgrounded) do not try to catch up on
        // every missed tick at once, or the game freezes trying to fast-forward.
        accumulator = min(accumulator, 0.25)
        // In 3D, never more than two steps in one frame (Dec 2026). A slow
        // frame used to buy several steps in the next, which made that frame
        // slower still - a spiral that only pausing broke. Running a touch
        // slow for a moment is far less noticeable than stuttering.
        if Stage3D.shared.isActive { accumulator = min(accumulator, GameConfig.fixedTimeStep * 2) }

        // The clock is the one thing that stops the simulation, and it stops it
        // HERE rather than inside Core. Whether the world should advance is a
        // question about the app - a networked host would answer it somewhere else
        // again - so nothing in a system has to know a match can end.
        // You have won (Nov 2026): the match freezes on the moment, you dance,
        // and the results come up over it - see beginVictory. Before, the world
        // ran on for Lives.outLinger seconds with your controls still live, so a
        // win ended in a few aimless seconds of running about.
        if victoryAt == nil, results.isHidden, youHaveWon {
            beginVictory(at: currentTime)
        }

        if victoryAt != nil {
            accumulator = 0
            if replayClip != nil {
                if !advanceReplay(dt: frameDelta) {
                    finishReplay()
                    // Back to the dance, and the results rise over it.
                    if let me = world.localPlayer, me.isAlive {
                        actorRenderer.celebrate(me.id, leap: false)
                        Stage3D.shared.emote(me.id, .victory)
                    }
                    cameraController.node.run(
                        Motion.eased(.scale(to: GridGeometry.zoom(for: size) * 0.8, duration: 0.5),
                                     Motion.inOut),
                        withKey: "cameraZoom")
                    endMatch()
                }
            } else {
                worldLayer.speed = 1
                // The dance and the confetti, then the replay (Nov 2026: Heath,
                // "lets try do a replay after the confetti animation"), then
                // the results - or straight to them if there is no replay.
                if let dance = danceAt, !replayDone, currentTime - dance >= GameScene.danceHold {
                    replayDone = true
                    if !startReplay() { endMatch() }
                }
            }
        } else if !matchLive {
            // The countdown: the match holds still until GO.
            accumulator = 0
        } else {
            // The effects slow with the world, so a slow moment is slow all over.
            worldLayer.speed = CGFloat(scale)
            // Results up early (out of lives, see finalOutAt): nothing moves on.
            if !results.isHidden { accumulator = 0 }
            let simStarted = CACurrentMediaTime()
            defer { probeSim = (CACurrentMediaTime() - simStarted) * 1000 }
            if scale < 1, results.isHidden {
                // Slowed: one small step every frame, sized to the slowed
                // clock, so the world glides rather than holding each tick
                // for several frames and jumping (Nov 2026).
                accumulator = 0
                let dt = min(GameConfig.fixedTimeStep, frameDelta * scale)
                if dt > 0, !world.isOver {
                    stepWorld(dt)
                    replayRecorder.record(world)
                    probeSteps += 1
                }
            }
            while accumulator >= GameConfig.fixedTimeStep - 1e-6, !world.isOver {
                stepWorld(GameConfig.fixedTimeStep)
                probeSteps += 1
                // Kept for the win replay - see ReplayRecorder.
                replayRecorder.record(world)
                accumulator = max(0, accumulator - GameConfig.fixedTimeStep)
            }

            if world.isOver {
                accumulator = 0
                worldLayer.speed = 1
                endMatch()
            } else if let out = finalOutAt, results.isHidden,
                      currentTime - out >= GameScene.finalOutHold {
                // Out of lives, in slow motion: the game over comes up on the
                // real clock, over the crawling world.
                accumulator = 0
                endMatch()
            }
        }

        #if os(iOS) || os(tvOS)
        // Checked against the frame clock rather than a timer, so a hold fires while
        // the finger is still down - which is the whole difference between a hold
        // and a slow tap.
        resolveHold(at: currentTime)
        #endif

        syncRenderers()
        // Before the glass, so the blurred copy of the map behind the panels is
        // the night one.
        // The torch goes with you; while you are down it waits where the camera is.
        if let night {
            if let me = world.localPlayer, me.isAlive {
                night.follow(GridGeometry.point(for: me.position))
            } else {
                night.follow(cameraController.node.position)
            }
        }
        refreshGlass()
    }

    /// Re-blurs the map behind the controls and hands each one its patch. After
    /// the renderers, so the glass shows this frame's map rather than the last.
    /// How far away a bomb can be and still be felt, in tiles.
    static let blastFeltWithin: Double = 7

    /// What the last frame saw, so the next one can tell what changed.
    private var feltHealth: Int?
    private var feltShotsHit = 0

    /// A buzz for your shots landing and for being hit. Neither is an event in
    /// the world - a hit is just a number going down - so this watches the two
    /// numbers that say so: your shots that landed, and your health.
    private func feelHits(in world: World) {
        guard let me = world.localPlayer else { return }

        let landed = world.stats[me.id]?.shotsHit ?? 0
        if landed > feltShotsHit {
            // The same frame the shot lands and its impact puff appears.
            SoundPlayer.shared.play(.hitMarker)
            Haptics.shared.play(.hit)
        }
        feltShotsHit = landed

        // Only while alive: dying and respawning move health too, and dying has
        // a buzz of its own.
        if me.isAlive, let before = feltHealth, me.health < before {
            SoundPlayer.shared.play(.damage)
            Haptics.shared.play(.hurt)
        }
        feltHealth = me.isAlive ? me.health : nil
    }

    private func refreshGlass() {
        // Nothing to frost in 3D: the map is not in this scene - see Stage3D.
        guard !Stage3D.shared.isActive else { return }
        // Everywhere, or just behind the shop while it is open.
        // And round the edges of the win replay, its dream border, and behind
        // the results (Nov 2026).
        let dreaming = replayClip != nil
        let resulting = !results.isHidden
        let wanted = GlassBackdrop.enabled
            || (GlassBackdrop.shopOnly && shopPanel.isOpen)
            || (GlassBackdrop.respawn && !respawnBanner.isHidden)
            || dreaming || resulting
        guard wanted, let view else { return }
        let camera = cameraController.node
        glass.refresh(view: view, world: worldLayer, centre: camera.position,
                      zoom: camera.xScale, screen: size)
        guard let texture = glass.texture else { return }
        if dreaming { replayDream.texture = texture }
        if resulting { resultsBlur.texture = texture }
        GlassNode.fillAll(from: texture, under: camera, screen: size)
    }

    /// How long the last frame took, for the renderers that decay a value rather
    /// than animating one - see ActorRenderer's recoil, which cannot use an action
    /// because the thing it moves is rewritten every frame.
    private var frameDelta: TimeInterval = 1.0 / 60

    private func syncRenderers() {
        // Blocks only get rebuilt when a tile actually changed.
        if world.mapRevision != drawnMapRevision {
            blockRenderer.build(from: world.map)
            drawnMapRevision = world.mapRevision
        }

        blockRenderer.sync(with: world)
        // In 3D the 2D map is hidden; the renderers that only draw (no sounds
        // hang off them) are not kept up to date for nothing (Dec 2026).
        // Asked of the layer itself, so leaving a 3D match does not wake them all.
        let drawing2D = !worldLayer.isHidden
        if drawing2D { wallDamageRenderer.sync(with: world) }
        blueprint.sync(with: world, dt: frameDelta)
        lootboxRenderer.sync(with: world)
        supplyRenderer.sync(with: world)
        updateSupplyDrops()
        updateEnemyCompass()
        updateClock()
        if drawing2D {
            chestRenderer.sync(with: world)
            spikeRenderer.sync(with: world, dt: frameDelta)
            flagRenderer.sync(with: world)
        }
        arcadeRenderer.sync(with: world)
        turretRenderer.sync(with: world)
        bombRenderer.sync(with: world)
        if drawing2D {
            groundItemRenderer.sync(with: world)
            projectileRenderer.sync(with: world, heardFrom: ears)
        }
        actorRenderer.sync(with: world, dt: frameDelta, heardFrom: ears)
        feelHits(in: world)
        matchPanel.update(with: world)

        // Flags and raids are live from the first second now (Nov 2026):
        // Heath, "they should really be active all the time from the start".
        // So there is no "flags are open" moment to announce any more.

        // A bounty landing on you is worth one line: you are a target now.
        let bounty = world.localPlayer?.bounty ?? 0
        // Not said any more (Nov 2026: too many alerts). The BOUNTY kill
        // banner still says it when it pays.
        _ = matchDone
        lastBounty = bounty
        // The panel fits its numbers and grows when one gains a digit, so the
        // pause button follows its left edge rather than a fixed spot.
        pauseButton.position.x = matchPanel.position.x - matchPanel.width / 2
            - 10 - PauseButtonNode.side / 2
        repositionForSafeAreaIfNeeded()
        if GameScene.showsLeaderboard { leaderboard.update(with: world) }
        
        // Walked (or was knocked) away from the kiosk: the shop shuts.
        if kioskShop, shopPanel.isOpen, let player = world.localPlayer,
           !player.isAlive || world.reachableKiosk(for: player) == nil {
            shopPanel.close()
        }
        shopPanel.update(with: world)
        hotbar.update(with: world)
        loadout.update(with: world)
        // Not over the final replay or the game over screen (Dec 2026).
        loadout.isHidden = !kioskShop || matchDone || replayClip != nil
        // Not once the match is over: it eases away under the results.
        if !matchDone, watched(in: world) == nil || lastUpdateTime - (outSince ?? lastUpdateTime) < 2.6 {
            respawnBanner.update(with: world)
        }

        // The panel closes itself if the chest stops existing, or if you are moved
        // out of reach of it. Nothing else has to remember to do that.
        chestPanel.update(with: world)

        // Forget a selection whose slot has emptied - the last chest placed,
        // dropped, or stored in another chest. It stops a stale slot index arming
        // the ghost for whatever lands there next.
        if let slot = selectedSlot,
           world.localPlayer?.inventory.stack(at: slot) == nil {
            selectedSlot = nil
        }

        hotbar.setSelected(shopPanel.isOpen ? nil : selectedSlot)

        updateRightControl(with: world)
        updateQuickButton(with: world)
        updateRaidMark(with: world)
        updateThrowMark(with: world)
        updatePlaceAssist(with: world)
        updateReinforceAssist(with: world)
        // Up a watchtower: the camera draws back (Dec 2026) - see POI.
        Stage3D.shared.lookout = world.localPlayer.map { $0.isAlive && world.atLookout($0) } ?? false
        updateShopTag(with: world)
        updateChestTag(with: world)
        updateNotices(with: world)
        updateBaseCompass()
        updatePlacementGhost(with: world)
        updateQuickBuy(with: world)
        updateBaseUpgrade(with: world)
        discoLights.setActive(!matchDone && world.localPlayer.map {
            $0.isAlive && ($0.perk == .overdrive || $0.perk == .ultimate)
        } ?? false)
        perkAmbience.set(matchDone ? nil : world.localPlayer.flatMap { player -> Perk? in
            guard player.isAlive, let perk = player.perk,
                  perk != .overdrive, perk != .ultimate, perk != .invisibility else { return nil }
            return perk
        })
        updateHint(with: world)
        if drawing2D { gasRenderer.sync(with: world, dt: frameDelta) }
        effectsRenderer.sync(with: world)
        let events = world.takeEvents()
        replayRecorder.attach(events)
        partyHost?.share(events)
        updateParty()
        knockedOutNow.removeAll()
        Stage3D.shared.play(events)
        dispatch(events, in: world)
        tutorial?.update(world: world, events: events, dt: frameDelta, live: matchLive && !matchDone,
                         raidReady: raidWall != nil)
        placeTutorialFocus(world: world)
        aimCamera(in: world)
        if Stage3D.shared.isActive {
            sync3D()
            updatePerkTint()
        }
        updateDownEdge()
        placeKillFeed()
        watchGear()
    }

    /// The 3D world (Dec 2026), brought up to date after the camera has been
    /// aimed - see Stage3D. The placement ghost and the build markers are the
    /// 2D ones' decisions, drawn again in 3D.
    /// Your power-up felt on the screen (3D, Dec 2026: "make the screen feel
    /// more like you are using that power up"): its colour soaked softly into
    /// the edges of the view, breathing while it runs, fading as it ends.
    /// The disco balls cycle through their colours.
    private lazy var perkTint: SKSpriteNode = {
        let side = 128
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let colours = [UIColor(white: 1, alpha: 0).cgColor, UIColor(white: 1, alpha: 0.9).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours, locations: [0.45, 1]) {
                let centre = CGPoint(x: side / 2, y: side / 2)
                context.cgContext.drawRadialGradient(gradient, startCenter: centre, startRadius: 0,
                                                     endCenter: centre, endRadius: CGFloat(side) * 0.72,
                                                     options: [.drawsAfterEndLocation])
            }
        }
        let node = SKSpriteNode(texture: SKTexture(image: image))
        node.colorBlendFactor = 1
        node.alpha = 0
        node.zPosition = -100
        self.hud.addChild(node)
        return node
    }()

    private func updatePerkTint() {
        let player = world.localPlayer
        let perk = (player?.isAlive ?? false) ? player?.perk : nil
        var target: CGFloat = 0
        if let perk, perk != .invisibility {
            perkTint.color = RenderPalette.colours(for: perk, at: Int(world.elapsed * 3)).bright
            target = 0.3 + 0.07 * CGFloat(sin(world.elapsed * 4))
        }
        perkTint.alpha += (target - perkTint.alpha) * min(1, CGFloat(frameDelta) * 4)
        let scale = max(0.01, hud.xScale)
        perkTint.size = CGSize(width: size.width / scale, height: size.height / scale)
    }

    private func sync3D() {
        Stage3D.shared.openChest = chestPanel.openChest
        var ghost: (type: ItemType, origin: GridPoint, valid: Bool)?
        if let type = ghostType, let origin = ghostOrigin, let player = world.localPlayer {
            ghost = (type: type, origin: origin,
                     valid: PlacementSystem.canPlace(type, at: origin, by: player, in: world))
        }
        if var held = carry, let player = world.localPlayer {
            if let frames = held.dropped {
                // Let go: wait for the simulation to carry it, then hand back to
                // the real model in the same frame the ghost goes.
                if frames > 20 || PlacementSystem.defence(at: held.from, of: player.team, in: world) == nil {
                    carry = nil
                } else {
                    held.dropped = frames + 1
                    carry = held
                    ghost = (type: held.type, origin: held.to, valid: true)
                }
            } else if carryFresh {
                ghost = (type: held.type, origin: held.to,
                         valid: PlacementSystem.canPlace(held.type, at: held.to, by: player, in: world))
            } else {
                ghost = (type: held.type, origin: held.to,
                         valid: held.to == held.from
                            || PlacementSystem.canMove(from: held.from, to: held.to, by: player, in: world))
            }
        }
        // The placing assistant's spot shows as the item's own ghost, green,
        // when nothing else is being placed or carried (Dec 2026).
        if ghost == nil, let place = placeSuggestion {
            ghost = (type: place.type, origin: place.origin, valid: true)
        }
        Stage3D.shared.carrying = carry?.from
        Stage3D.shared.sync(world: world, dt: frameDelta, scene: self, camera: cameraController.node,
                            shake: worldLayer.position, ghost: ghost, markers: blueprint.markers)
    }

    /// A point on the map layer as a point in the HUD - through the 3D camera
    /// when the map is 3D, `lift` tiles off the ground.
    private func hudPoint(fromMap point: CGPoint, lift: Double = 0) -> CGPoint {
        if Stage3D.shared.isActive,
           let onView = Stage3D.shared.viewPoint(of: GridGeometry.position(for: point), height: lift) {
            return hud.convert(convertPoint(fromView: onView), from: self)
        }
        return hud.convert(point, from: worldLayer)
    }

    /// A short, hard screen shake for fireworks (Nov 2026), stronger the
    /// closer you are. Moves the world layer, not the camera, so the HUD stays
    /// still, and always settles back to exactly where it was.
    private func shakeWorld(near position: Vec2) {
        let away = (position - ears).length
        let strength = CGFloat(max(0, 1 - away / 14))
        guard strength > 0.05 else { return }
        let amount = GridGeometry.length(ofTiles: 0.22) * strength
        var steps: [SKAction] = []
        for index in 0..<8 {
            let fade = CGFloat(8 - index) / 8
            steps.append(.move(to: CGPoint(x: CGFloat.random(in: -1...1) * amount * fade,
                                           y: CGFloat.random(in: -1...1) * amount * fade),
                               duration: 0.035))
        }
        steps.append(.move(to: .zero, duration: 0.04))
        worldLayer.removeAction(forKey: "shake")
        worldLayer.run(.sequence(steps), withKey: "shake")
    }

    /// The base upgrade tag (Nov 2026) - see BaseUpgradeNode. It belongs to
    /// the BASE, not to you: it stands just outside the top wall and stays
    /// there as you walk about, the way a shop sign stays on its shop. When you
    /// come close it slides out of your way and drifts home again once you
    /// step off. Shown while you are inside your own base, it can still go up
    /// a level, and you can pay for it.
    private func updateBaseUpgrade(with world: World) {
        let now = lastUpdateTime
        let dt = min(0.1, max(0, now - lastUpgradeTagTime))
        lastUpgradeTagTime = now

        guard !matchDone,
              !shopPanel.isOpen,
              chestPanel.openChest == nil,
              let player = world.localPlayer, player.isAlive,
              let claim = world.claim(for: player.team),
              claim.contains(GridPoint(containing: player.feet)),
              let price = ShopSystem.basePrice(for: player.team, in: world),
              player.tokens >= price else {
            baseUpgrade.hide()
            return
        }

        // Home: just outside the base's top wall, over the middle of it.
        let wall = world.enclosure(of: player.team).wall
        let topRow = wall.map(\.row).max() ?? (claim.origin.row + claim.size - 1)
        let home = Vec2(x: claim.centreTile.center.x,
                        y: Double(topRow + 1) + GameScene.upgradeTagLift)
        let body = player.feet + Vec2(x: 0, y: GameScene.upgradeTagBodyHeight)
        var spot = home
        let away = home - body
        if away.length < GameScene.upgradeTagClearance {
            let direction = away.length > 0.05 ? away.normalized() : Vec2(x: 0, y: 1)
            spot = body + direction * GameScene.upgradeTagClearance
        }

        // And never off the screen: a big base's top wall can be further up
        // than you can see from its bottom. Held inside the view, clear of the
        // HUD along the top and the hotbar along the bottom.
        let eye = GridGeometry.position(for: cameraController.node.position)
        let half = world.visibleHalfExtent
        let margin = GameScene.upgradeTagMargins
        spot = Vec2(x: min(max(spot.x, eye.x - half.x + margin.x), eye.x + half.x - margin.x),
                    y: min(max(spot.y, eye.y - half.y + margin.bottom), eye.y + half.y - margin.top))

        let target = GridGeometry.point(for: spot)
        if baseUpgrade.showing {
            // Eased, frame-rate independent, so it glides rather than snaps.
            let ease = CGFloat(1 - exp(-GameScene.upgradeTagEase * dt))
            baseUpgrade.position = CGPoint(
                x: baseUpgrade.position.x + (target.x - baseUpgrade.position.x) * ease,
                y: baseUpgrade.position.y + (target.y - baseUpgrade.position.y) * ease)
        } else {
            baseUpgrade.position = target
        }
        baseUpgrade.update(price: price)
    }

    /// What you just picked up, flying from you into your bar (Nov 2026):
    /// Heath, "a bit more animation for picking up items". It arcs up off
    /// your figure and drops into the slot it went to, which swells to catch
    /// it. Gear you put straight on gets nothing extra.
    /// Tokens you picked up fly from you up into the purse (3D, Dec 2026):
    /// one ticket for a golden token, up to three for ordinary ones, each on
    /// its own arc, shrinking as they go in.
    private func flyTokens(_ amount: Int) {
        guard let player = world.localPlayer, player.isAlive, !matchDone else { return }
        let golden = amount >= GameConfig.Arcade.goldenValue
        let texture = ItemArt.texture(for: .token(amount))
        let start = hudPoint(fromMap: GridGeometry.point(for: player.position), lift: 0.6)
        let end = hud.convert(matchPanel.pursePoint, from: matchPanel)
        let count = golden ? 1 : min(max(amount, 1), 3)
        for index in 0..<count {
            let icon = SKSpriteNode(texture: texture, size: ItemArt.size(of: texture, fittingInto: golden ? 30 : 24))
            icon.zPosition = 1040
            icon.position = CGPoint(x: start.x + CGFloat(index - count / 2) * 10, y: start.y)
            icon.setScale(0.01)
            hud.addChild(icon)
            let path = CGMutablePath()
            path.move(to: icon.position)
            let peak = CGPoint(x: (icon.position.x + end.x) / 2 + CGFloat.random(in: -40...40),
                               y: max(icon.position.y, end.y) + 50)
            path.addQuadCurve(to: end, control: peak)
            let flight = Motion.eased(.follow(path, asOffset: false, orientToPath: false, duration: 0.5),
                                      Motion.cubicOut)
            icon.run(.sequence([
                .wait(forDuration: Double(index) * 0.07),
                .scale(to: 1, duration: 0.08),
                .group([flight, .sequence([.wait(forDuration: 0.3), .scale(to: 0.55, duration: 0.2)])]),
                .removeFromParent()
            ]))
        }
    }

    private func flyPickup(_ type: ItemType, worn: Bool) {
        // Where it was lying - GroundItemRenderer took it off the map at once
        // for this, so there is only ever one of it on screen. Read every time
        // so a stale spot is never left for the next pickup.
        let lying = groundItemRenderer.takeCollectedByYou()

        // Gear you put straight on is not animated (Nov 2026): Heath,
        // "helmet and blaster upgrades dont need to be animating like that".
        guard !worn, let player = world.localPlayer, player.isAlive, !matchDone,
              let index = player.inventory.firstSlot(holding: type), !hotbar.isHidden else { return }

        let texture = ItemArt.texture(for: type)
        let icon = SKSpriteNode(texture: texture, size: ItemArt.size(of: texture, fittingInto: 30))
        icon.zPosition = 1040
        let from = lying ?? GridGeometry.point(for: player.position + Vec2(x: 0, y: 0.3))
        let start = hudPoint(fromMap: from, lift: 0.3)
        let end = hud.convert(hotbar.slotCentre(index), from: hotbar)
        icon.position = start
        hud.addChild(icon)

        // A new item: the slot keeps its picture back until this lands, so it
        // reads as the same thing moving into the bag rather than two of it.
        if player.inventory.slots[index]?.count == 1 {
            hotbar.awaitArrival(index)
        }

        // A quick, shallow arc into the slot (0.34s -> 0.18s, Nov 2026: Heath,
        // "a bit more instantaneous"). Ease-out so it leaves at once and
        // settles into the slot, rather than hanging before it goes.
        let path = CGMutablePath()
        path.move(to: start)
        let peak = CGPoint(x: (start.x + end.x) / 2, y: max(start.y, end.y) + 16)
        path.addQuadCurve(to: end, control: peak)
        let flight = Motion.eased(.follow(path, asOffset: false, orientToPath: false, duration: 0.18),
                                  Motion.cubicOut)

        pickupFlights.append((type: type, icon: icon, slot: index))
        icon.run(.sequence([
            .group([flight, Motion.eased(.scale(to: 0.8, duration: 0.18), Motion.cubicOut)]),
            .run { [weak self] in
                self?.hotbar.receive(index)
                self?.pickupFlights.removeAll { $0.icon === icon }
            },
            .removeFromParent()
        ]))
    }

    /// Pickups on their way into the bar - see flyPickup and absorbPickup.
    private var pickupFlights: [(type: ItemType, icon: SKSpriteNode, slot: Int)] = []

    /// Something you just picked up was used straight away - a power-up in a
    /// fight, a heal when you were low - so it never really went in the bag
    /// (Nov 2026). Heath: that "needs to be improved so it doesnt look like its
    /// going into the hotbar". Whatever icon was flying for it turns round and
    /// is taken into you instead: it swells a little and shrinks into your
    /// figure, and the slot it was heading for does not catch it.
    private func absorbPickup(where matches: (ItemType) -> Bool) {
        guard let player = world.localPlayer,
              let found = pickupFlights.firstIndex(where: { matches($0.type) }) else { return }
        let flight = pickupFlights.remove(at: found)
        hotbar.cancelArrival(flight.slot)

        let icon = flight.icon
        icon.removeAllActions()
        let body = hudPoint(fromMap: GridGeometry.point(for: player.position + Vec2(x: 0, y: 0.25)), lift: 0.6)
        icon.run(.sequence([
            .group([Motion.eased(.move(to: body, duration: 0.14), Motion.cubicOut),
                    Motion.eased(.scale(to: 1.3, duration: 0.14), Motion.cubicOut)]),
            .group([Motion.eased(.scale(to: 0.2, duration: 0.12), Motion.cubicIn),
                    Motion.eased(.fadeOut(withDuration: 0.12), Motion.cubicIn)]),
            .removeFromParent()
        ]))
    }

    /// How far above the top wall the tag stands, in tiles.
    private static let upgradeTagLift: Double = 1.0
    /// How far in from the edges of the view it is held, in tiles: the sides,
    /// the top (the match panel) and the bottom (the hotbar).
    private static let upgradeTagMargins = (x: 1.6, top: 2.0, bottom: 2.6)
    /// Where your middle is, up from your feet, in tiles.
    private static let upgradeTagBodyHeight: Double = 1.0
    /// How close the tag lets you come before it moves aside, in tiles.
    private static let upgradeTagClearance: Double = 2.6
    /// How quickly it glides to where it is going (higher is snappier).
    private static let upgradeTagEase: Double = 10
    private var lastUpgradeTagTime: TimeInterval = 0

    /// Offers the one thing worth offering, and waves at the shop button.
    ///
    /// Both hang off the same question - ShopSystem.quickOffer - so the prompt and
    /// the nudge can never disagree about whether there is anything to buy. The
    /// prompt now STAYS while the answer is yes, changing what it offers as the
    /// match changes; the button waves on a timer, and only while the shop is shut.
    ///
    /// The wave is back on whenever something is affordable, and stopping it was a
    /// mistake worth naming. The argument was that a permanent prompt plus a button
    /// waving at it every fourteen seconds is the same message twice - true, and
    /// beside the point, because the prompt was the half nobody could see. Making
    /// it permanent and silencing the button at the same time left NOTHING on that
    /// side of the screen moving, and watching people play, they found neither.
    private func updateQuickBuy(with world: World) {
        guard !matchDone,
              !kioskShop,
              !shopPanel.isOpen,
              chestPanel.openChest == nil,
              let player = world.localPlayer else {
            quickBuy.dismiss()
            return
        }

        let offer = ShopSystem.quickOffer(for: player, in: world)
        quickBuy.update(with: offer)

        guard offer != nil else { return }

        if lastUpdateTime >= nextNudge {
            nextNudge = lastUpdateTime + GameConfig.Shop.nudgeInterval
            shopButton.nudge()
        }
    }

    /// Floats the drop hint over the player, at the one moment it is worth saying.
    ///
    /// A full bag is that moment and the only one. It is when the gesture stops
    /// being a convenience and starts being the answer to a problem the player can
    /// see for themselves - they are standing on loot and nothing is happening.
    ///
    /// And it clears out the instant anybody is close enough to fight. A sentence
    /// floating over your own head while somebody shoots at you is worse than
    /// never having been told, and this is the one thing on screen with no claim
    /// on that attention.
    private func updateHint(with world: World) {
        guard tipsOn else { return }
        // The tutorial says what to do while it runs.
        if let tutorial, !tutorial.isFree {
            hint.hide()
            return
        }
        guard let player = world.localPlayer, player.isAlive, !matchDone else {
            wasBlocked = false
            wasAtEnemyChest = false
            hint.hide()
            return
        }

        // Walked over something and did not pick it up. LootSystem answers this,
        // not the scene, so the screen can never claim a refusal about an item that
        // is quietly being collected.
        let blocked = LootSystem.blockedPickup(for: player, in: world)
        let stepped = blocked && !wasBlocked
        wasBlocked = blocked

        let fighting = player.secondsSinceHit < GameScene.hintCombatQuiet
            || world.enemyNear(player, within: GameScene.hintCombatRange)

        guard !fighting, !shopPanel.isOpen, chestPanel.openChest == nil else {
            hint.hide()
            return
        }

        // Standing in your own base with nothing built in it.
        //
        // NOT a lesson any more, and that is the whole change. It used to be one:
        // shown once, on a first match, retired for good once three walls were
        // laid. Every one of those gates was about the PLAYER - what they had been
        // told, what they had learned - and none of them about the thing actually
        // in front of them, which is a base with no walls in it.
        //
        // So it is a fact about the match now. You are home, you have built
        // nothing, there is somewhere to build: it says so. It says so on the first
        // frame of the match, because you spawn in your own claim and spawning
        // there is arriving there - which is why there is no separate opening
        // message. It says so again the next time you walk back in having still
        // built nothing. And it stops the moment you lay one, for the rest of the
        // match, because then it is not true any more.
        //
        // On the rising edge of being home rather than while standing there, so it
        // is a reaction to a moment rather than a sign hung over the base.
        let home = world.claim(for: player.team)?
            .contains(GridPoint(containing: player.feet)) == true

        let arrivedHome = home && !wasHome
        wasHome = home

        // Match tips are off (Dec 2026: "we should reduce a lot of the
        // notifications that pop up in the game, the player knows how to play
        // from the tutorial"). The tutorial teaches all of this; set
        // matchTips to bring them back.
        guard GameScene.matchTips else { return }

        if arrivedHome, !hasBuilt, blueprint.hasSlots, world.canBuild(player.team) {
            hint.show("WALK THE MARKED TILES TO BUILD WALLS", seconds: 2.2)
            return
        }

        // Near somebody else's unopened chest, on the rising edge of getting
        // there. A chest is opened like a crate now (Dec 2026: "enemy chests
        // shouldnt be shot") - it opens as you reach it - so the moment to say
        // so is a few tiles out, not at arm's length when it has already opened.
        let atEnemyChest = world.chests.values.contains {
            $0.owner != player.team && !$0.looted && ($0.position - player.position).length < 4
        }

        let arrivedAtChest = atEnemyChest && !wasAtEnemyChest
        wasAtEnemyChest = atEnemyChest

        if arrivedAtChest, raidHintsLeft > 0 {
            raidHintsLeft -= 1
            hint.show("WALK UP TO THEIR CHEST TO LOOT IT", seconds: 2.2)
            return
        }

        // Early only, and only from here down. A lesson has a shelf life: somebody
        // four minutes into a match has either worked the gesture out or settled
        // into playing without it, and a tip arriving then is not teaching, it is
        // interrupting. The build reminder above is not subject to it, because it
        // is not a lesson - a base with no walls in it at four minutes is more
        // worth mentioning than it was at thirty seconds, not less.
        guard world.matchProgress < GameScene.hintWindow else { return }

        // 3D: dropping is not taught on screen (Dec 2026: "dont care about
        // showing it off on the screen at this point").
        guard holdSells else { return }

        guard stepped, !hasUsedHold, holdHintsLeft > 0, !hint.isShowing,
              !(holdSells ? Prefs.taughtSelling : Prefs.taughtDropping) else { return }

        // Shown, not learned. The lesson ends when a slot is actually held and
        // sold - see resolveHold - on the same principle the build lesson follows:
        // being told something is not the same as being able to do it.
        holdHintsLeft -= 1
        hint.show(holdSells ? "HOLD AN ITEM TO SELL IT"
                                      : "DRAG AN ITEM OFF THE BAR TO DROP IT")
    }

    /// Points the camera at whoever it should be watching.
    ///
    /// You while you are alive, and while you are dead, whoever killed you - which
    /// is the only interesting thing on the map at that moment and is usually what
    /// you most want to see. It answers the question every death asks and none of
    /// them used to: where did that come from.
    ///
    /// Falls back to your own body if the killer is gone by the time you look. They
    /// can be killed themselves inside your three second wait, and a camera that
    /// insisted on following a corpse would spend the rest of it watching an empty
    /// patch of grass.
    private func aimCamera(in world: World) {
        // The win replay picks its own shot - see applyReplay.
        if let focus = replayFocus {
            cameraController.follow(focus, subject: GameScene.replaySubject, dt: frameDelta)
            return
        }

        guard let player = world.localPlayer else { return }

        if player.isAlive { killedBy = nil }

        if let actor = watched(in: world) {
            cameraController.follow(actor.position, subject: actor.id, dt: frameDelta)
            return
        }

        if !player.isAlive,
           let id = killedBy,
           let killer = world.actors[id],
           killer.isAlive {
            cameraController.follow(killer.position, subject: id, dt: frameDelta)
            return
        }

        cameraController.follow(player.position,
                                subject: world.localPlayerID,
                                dt: frameDelta)
    }

    /// Takes everything the world announced this frame and hands it to whoever
    /// draws it.
    ///
    /// ONE drain, in one place. Every kind of event has to be taken off the world
    /// every frame whether or not anything is currently listening - a sale made
    /// behind a closed shop, an explosion off the edge of the screen - or they pile
    /// up and arrive together the next time somebody looks. One loop that always
    /// runs cannot forget; three renderers that each drain their own kind can.
    ///
    /// Note what is NOT here: the money. The token counter animates on any change
    /// it sees, so the price leaving your purse is already drawn.
    /// A ring of tiles put into the order light should travel round them.
    ///
    /// By angle from the middle, which is the one ordering that works for a shape
    /// nobody specified: a rectangle, an L, a room with a tree for one side. Sorted
    /// rather than walked, so a wall that is two tiles thick somewhere - or that has
    /// an awkward spur - still sweeps once round instead of stalling where the
    /// walk would have had to choose a direction.
    static func sweptRound(_ ring: Set<GridPoint>) -> [GridPoint] {
        let count = Double(ring.count)
        let mid = ring.reduce(Vec2.zero) { running, tile in
            Vec2(x: running.x + Double(tile.col) / count,
                 y: running.y + Double(tile.row) / count)
        }

        return ring.sorted {
            atan2(Double($0.row) - mid.y, Double($0.col) - mid.x)
                < atan2(Double($1.row) - mid.y, Double($1.col) - mid.x)
        }
    }

    /// Where the player's ears are.
    ///
    /// The CAMERA rather than the player, and they are not always the same thing:
    /// die and the camera goes to watch whoever killed you, so for those ten
    /// seconds the screen is somewhere else entirely. Hearing your own corpse's
    /// surroundings while looking at a fight across the map would be two senses
    /// disagreeing about where you are.
    ///
    /// NOT called `listener`, which is what it was and which does not compile.
    /// SKScene already has one - `var listener: SKNode?`, the node SpriteKit uses
    /// as the ear for its own positional audio - so declaring a Vec2 of that name
    /// on a subclass of it is a redeclaration of an inherited property with a
    /// different type. A good name for the concept, already taken by the framework
    /// for the same concept.
    private var ears: Vec2 {
        GridGeometry.position(for: cameraController.node.position)
    }

    private func dispatch(_ events: [WorldEvent], in world: World) {
        for event in events {
            switch event {
            case .blast(let position):
                bombRenderer.flash(at: position)
                SoundPlayer.shared.play(.bomb, at: position, heardFrom: ears)
                // Felt when it is close enough to matter, harder the closer.
                let away = (position - ears).length
                if away < GameScene.blastFeltWithin {
                    Haptics.shared.play(.blast(near: 1 - away / GameScene.blastFeltWithin))
                }

            case .spiked(let position, _):
                // A trap biting: a crunch and a shower of sparks where it is.
                effectsRenderer.machineStruck(at: position)
                SoundPlayer.shared.play(.objectHit, at: position, heardFrom: ears)

            case .fireworks(let position):
                // The big one: a boom, then the show going up, and a second
                // burst of noise as it crackles. Not the bomb's flash, which
                // throws confetti (Nov 2026).
                effectsRenderer.fireworks(at: position)
                SoundPlayer.shared.play(.bomb, at: position, heardFrom: ears)
                // A second boom on top of the first, and the screen shaking -
                // it should feel like the biggest thing in the game.
                run(.sequence([.wait(forDuration: 0.12), .run { [weak self] in
                    guard let self else { return }
                    SoundPlayer.shared.play(.bomb, at: position, heardFrom: self.ears)
                }]))
                shakeWorld(near: position)
                run(.sequence([.wait(forDuration: 0.35), .run { [weak self] in
                    guard let self else { return }
                    SoundPlayer.shared.play(.jackpot, at: position, heardFrom: self.ears)
                }]))
                let away = (position - ears).length
                if away < GameScene.blastFeltWithin * 1.5 {
                    Haptics.shared.play(.blast(near: min(1, 1.2 * (1 - away / (GameScene.blastFeltWithin * 1.5)))))
                }

            case .confetti(let position):
                // A popper: the confetti bomb's bang (Dec 2026: "have the same
                // sound as a confetti bomb") and a burst of paper, felt lightly
                // when close.
                effectsRenderer.confetti(at: position)
                SoundPlayer.shared.play(.bomb, at: position, heardFrom: ears)
                let away = (position - ears).length
                if away < GameScene.blastFeltWithin {
                    Haptics.shared.play(.blast(near: 0.5 * (1 - away / GameScene.blastFeltWithin)))
                }

            case .jackpot(let position):
                effectsRenderer.jackpot(at: position)
                SoundPlayer.shared.play(.jackpot, at: position, heardFrom: ears)

            case .supplyDropOpened(let position):
                // The biggest crate in the game going off, heard from wherever it
                // happened - somebody across the map just got a Cosmic.
                effectsRenderer.jackpot(at: position)
                bombRenderer.flash(at: position)
                SoundPlayer.shared.play(.complete, at: position, heardFrom: ears)

            case .perkStarted(let perk, let user):
                // A power-up used as it was picked up goes into you, not the bar.
                if user == world.localPlayerID { absorbPickup { $0 == .perk(perk) } }
                // The steady trail comes off the world state a frame later; this is
                // only the switch being thrown, which nothing about the state a
                // second afterwards can show.
                //
                // WHICH perk used to be thrown away here, and the comment said it
                // was still sent because the day there were two again this would be
                // a one-word change rather than a plumbing job. It was.
                guard let actor = world.actors[user] else { break }
                effectsRenderer.charge(at: actor.position, perk: perk)
                actorRenderer.charge(user)
                // Yours gets a short, gentle slow moment and a cheer
                // (Nov 2026) - see watchGear.
                if user == world.localPlayerID {
                    momentPunch(0.05)
                    // Eyes only: the charge is already moving the figure.
                    actorRenderer.smile(user)
                    Stage3D.shared.emote(user, .smile)
                }

                // And the screen itself, for the one person it happened to.
                //
                // Only the local player, which is the whole point: everything else
                // a perk does is drawn on the map and is equally true for the seven
                // bots, because it is a fact about the world. This is not a fact
                // about the world - it is what it feels like from inside, and a
                // screen that flashed when somebody across the map drank something
                // would be lying about whose moment it was.
                //
                // And it was SILENT, which is most of why drinking one did not feel
                // like doing anything. The whole board makes a noise - a gun pops, a
                // base completes, a bomb goes off, buying a helmet plays a fanfare -
                // and the best item in the game went off without one.
                //
                // Upgrade rather than a sound of its own, because there is no sound
                // of its own to play yet and the nearest thing is the right kind of
                // thing: it is what a picked-up upgrade plays, and a power-up is an
                // upgrade you get to keep for seven seconds. A dedicated one would
                // be better and this is one line when there is one.
                if user == world.localPlayer?.id {
                    flashScreen(for: perk)
                    SoundPlayer.shared.play(.upgrade)
                }

            case .gas(let position):
                // The cloud itself is drawn from the world every frame; this is the
                // burst that says it arrived, which state alone cannot show.
                effectsRenderer.burst(at: position)
                SoundPlayer.shared.play(.stinkGas, at: position, heardFrom: ears)

            case .chestCracked(let position, let items):
                // The same burst a crate gets, scaled by what came out of it.
                effectsRenderer.jackpot(at: position)
                bombRenderer.flash(at: position)
                SoundPlayer.shared.play(.chestBreak, at: position, heardFrom: ears)
                _ = items   // the pile that lands says how much better than this

            case .machineHit(let id, let position):
                // Sparks off the casing rather than a hit marker: a machine being
                // shot has to read differently from a person being shot, or the
                // screen says somebody is in there taking it. It used to borrow the
                // BOMB's flash, which said the cabinet had just been destroyed and
                // then left it standing.
                arcadeRenderer.hit(id)
                effectsRenderer.machineStruck(at: position)
                SoundPlayer.shared.play(.objectHit, at: position, heardFrom: ears)

            case .machineDestroyed(_, let position):
                // The cabinet's own break-up and the coins flying out of it are
                // drawn by the renderers off the world; this is the shower of gold
                // over the top, which says "money came out of that" from across
                // the map.
                effectsRenderer.jackpot(at: position)
                SoundPlayer.shared.play(.pop, at: position, heardFrom: ears)

            case .chestHit(let id, let position):
                // The machine's answer, for the same reason it has one: a chest
                // being shot has to read differently from a person being shot, or
                // the screen says somebody is in there taking it.
                chestRenderer.hit(id)
                effectsRenderer.machineStruck(at: position)
                SoundPlayer.shared.play(.objectHit, at: position, heardFrom: ears)

            case .turretHit(let id, let position):
                // Sparks off the casing, the same as the other furniture.
                turretRenderer.hit(id)
                effectsRenderer.machineStruck(at: position)
                SoundPlayer.shared.play(.objectHit, at: position, heardFrom: ears)

            case .packedUp(let position):
                // Your own arcade or turret, shot loose to be moved (Dec 2026):
                // a little burst and a pop, and the item is on the ground.
                effectsRenderer.machineStruck(at: position)
                SoundPlayer.shared.play(.pop, at: position, heardFrom: ears)

            case .wallHit(let tile, let position):
                // Your own wall, being shot down on purpose.
                blockRenderer.hit(at: tile)
                effectsRenderer.machineStruck(at: position)
                SoundPlayer.shared.play(.objectHit, at: position, heardFrom: ears)

            case .sealed(let team, let chests):
                // Everybody's, not only yours. Eight bases close over a match and
                // each one is a place that has just become worth breaking into -
                // seeing somebody else's light go round is the game telling you
                // where to take your next bomb, which is information rather than
                // noise. It is off-camera most of the time anyway.
                // The wall AS BUILT, swept round in ring order rather than in the
                // order a plan would have had it laid - because with any shape
                // allowed there may not have been a plan involved at all.
                let ring = world.enclosure(of: team).wall
                guard !ring.isEmpty else { break }
                effectsRenderer.seal(GameScene.sweptRound(ring), chests: chests)

                // Heard from wherever it happened, which for seven of the eight is
                // somewhere off-screen. That is the useful half of it: a wall
                // closing away to your left is a base that has just become worth
                // taking a bomb to, and the sound is the only thing that says so.
                // Worked out first rather than written into the call. A nested ??
                // chain ending in an inferred .zero, inside an argument list, is
                // the shape that has twice cost this project an afternoon of
                // "unable to type-check in reasonable time".
                let heart: Vec2
                if let claim = world.claim(for: team) {
                    heart = claim.centreTile.center
                } else {
                    heart = world.localPlayer?.position ?? Vec2.zero
                }

                SoundPlayer.shared.play(.complete, at: heart, heardFrom: ears)

            case .vault(_, let team, _):
                // No number any more (Oct 2026): floating points over the base were
                // noise. The score on the leaderboard still goes up.
                // Nothing to say since flags (Nov 2026): points are not shown,
                // so "your base earns" would be about a number nobody sees.
                _ = team

            case .sold(let slot, let tokens, let seller):
                guard seller == world.localPlayerID else { break }
                SoundPlayer.shared.play(.sell)

                // Sold from the shop's SELL tab, the bar is hidden behind the
                // panel, so the panel answers instead.
                if shopPanel.isOpen {
                    shopPanel.confirmSale()
                } else {
                    hotbar.reward(slot: slot, tokens: tokens)
                }

            case .purchase(let bought, let buyer):
                guard buyer == world.localPlayerID else { break }

                // Gear gets the upgrade noise wherever it was bought, and
                // everything else gets the till. Sorted on WHAT rather than on
                // which panel sold it: the quick offer and the shop are two ways
                // into the same purchase, and a helmet that sounded different
                // depending on which one you used would be telling you about the
                // interface instead of about the helmet.
                SoundPlayer.shared.play(bought.isGear ? .upgrade : .purchase)
                Haptics.shared.play(.success)

                // Nothing is armed here any more. A heal you just bought used to be
                // selected for you, so the corner button would already be showing a
                // bandage when you shut the shop - which was worth doing precisely
                // because nothing on screen said that button belonged to the slot
                // you had picked. There is no button, a tap on the bandage is the
                // heal, and a slot left looking chosen for no reason would be the
                // bar claiming something is in your hand when nothing is.

                // Whichever of the two asked for it answers. The panel's confirm
                // does nothing unless a card was pressed, and the prompt's does
                // nothing unless it is waiting, so neither has to know about the
                // other.
                if quickBuy.awaiting { quickBuy.confirm() }

                // Where the thing you just bought should appear to land: your own
                // bar, converted into the panel's coordinates, because the panel is
                // what animates it. The scene is the only thing that knows where
                // both of those are.
                shopPanel.confirm(
                    flyingTo: shopPanel.convert(.zero, from: hotbar)
                )
                Stage3D.shared.kioskSold()

            case .baseUpgraded(let level, let buyer):
                guard buyer == world.localPlayerID else { break }
                SoundPlayer.shared.play(.upgrade)
                Haptics.shared.play(.success)
                baseUpgrade.confirm()
                // The tag's own animation says it (Nov 2026: too many alerts).
                _ = level

            case .healed(let who):
                guard who == world.localPlayerID else { break }
                SoundPlayer.shared.play(.heal)
                // A heal used as it was picked up goes into you, not the bar.
                absorbPickup { $0 == .bandage || $0 == .medkit }

            case .pickedUp(let type, let who, let worn):
                // Yours only. Seven bots sweeping the map is a constant patter of
                // somebody else's good fortune, and none of it is about you.
                guard who == world.localPlayerID else { break }

                // Worn means it beat what you had on, which is the one pickup worth
                // a different noise - see WorldEvent.pickedUp for why the world has
                // to say so rather than this working it out, which it cannot.
                SoundPlayer.shared.play(worn ? .upgrade : .collect)
                flyPickup(type, worn: worn)

            case .tokensPickedUp(let amount, let who):
                // Yours only, like any other pickup.
                guard who == world.localPlayerID else { break }
                SoundPlayer.shared.play(.token)
                if Stage3D.shared.isActive { flyTokens(amount) }

            case .flagPlaced(let team):
                // Yours going up is worth a line; everybody else's is not news.
                if GameScene.matchTips, team == world.localPlayer?.team, world.elapsed > 0.5 {
                    hint.show("YOUR FLAG IS UP: PROTECT IT", seconds: 2.4)
                }

            case .flagCaptured(let team, let taker):
                // Every flag taken goes in the feed (Nov 2026).
                feedLine(actor: taker, victimTeam: team, kind: .flag)
                // The biggest moment in a match after the last elimination.
                if team == world.localPlayer?.team {
                    // Its own moment now, slowed and big (Nov 2026) - see
                    // flagLostMoment. It was the small announcement banner.
                    flagLostMoment()
                } else if taker == world.localPlayerID {
                    hint.hide()
                    killBanner.confirm(title: "FLAG CAPTURED")
                    SoundPlayer.shared.play(.elimination)
                    Haptics.shared.play(.kill)
                    // A big one: deep slow motion and a jump for joy
                    // (Nov 2026).
                    slowMotion(for: 1.2, floor: 0.35, lean: 0.86)
                    actorRenderer.hooray(taker)
                    Stage3D.shared.emote(taker, .raid)
                }
                // Anybody else's is in the feed alone now (Nov 2026) - it was
                // a hint across the middle of the screen.

            case .knockedOut(let victim, let killer, _):
                // Somebody used their last life. Yours is on the respawn banner;
                // one you did keeps the usual ELIMINATION banner; anybody
                // else's is news.
                // Anybody else's is the feed's now, as OUT on the elimination
                // line that follows - see feedLine (Nov 2026). It was a hint
                // across the middle of the screen.
                _ = killer
                if victim == world.localPlayerID {
                    hint.hide()
                }
                knockedOutNow.insert(victim)

            case .kill(let victim, let killer, let position, _, _):
                // Every elimination goes in the feed (Nov 2026).
                if killer == world.localPlayerID { loadout.scored() }
                feedLine(actor: killer, victim: victim,
                         kind: knockedOutNow.contains(victim) ? .knockout : .elimination)
                // Remembered so the camera can go and watch them - see aimCamera.
                // Taken from the EVENT rather than worked out later, because by the
                // time anything is drawn the body has been stripped and moved home,
                // and nothing left in the world says who did it.
                if victim == world.localPlayerID {
                    killedBy = killer
                    Haptics.shared.play(.died)
                    SoundPlayer.shared.play(.playerElimination)
                    downMoment(by: killer)
                }

                effectsRenderer.mark(killAt: position,
                                     mine: killer == world.localPlayerID)

                // Whoever got them is pleased about it - you or anybody else.
                if let killer, killer != victim {
                    actorRenderer.cheer(killer)
                    Stage3D.shared.emote(killer, .elimination)
                }

                // Yours: the banner under the clock, and a sound, so a kill
                // registers even when your eyes were on something else. The hint
                // shares that strip of screen and gives way.
                if killer == world.localPlayerID, victim != world.localPlayerID {
                    // Only the rarer ones get the banner now (Dec 2026): a plain
                    // elimination is the sound, the buzz, your line in the feed
                    // and the kill counter ticking up.
                    if let special = killTitle {
                        hint.hide()
                        killBanner.confirm(title: special)
                    }
                    SoundPlayer.shared.play(.elimination)
                    Haptics.shared.play(.kill)
                } else if victim != world.localPlayerID {
                    // Anybody else's, from where it happened. Not your own death:
                    // that is not a moment worth celebrating.
                    SoundPlayer.shared.play(.elimination, at: position, heardFrom: ears)
                }
                killTitle = nil

            case .phase(let phase):
                // The match changing gear, said once each, so it has a shape: a
                // calm start, the raids, and a last half minute worth fighting for.
                switch phase {
                case .opening:
                    break
                case .raiding:
                    // Live from the start now - nothing to say.
                    break
                case .finale:
                    // Back to the small hint (Nov 2026): the big banner is kept
                    // for losing your flag. Heath: "the big banners in your face
                    // are also very distracting".
                    // Not said any more (Nov 2026: too many alerts).
                    break
                }

            case .bounty(let points, _, let hunter):
                // The kill that follows says so. A bounty beats a defence, being
                // the rarer of the two.
                // No number: points are not shown since flags (Nov 2026).
                _ = points
                if hunter == world.localPlayerID { killTitle = "BOUNTY" }

            case .defended(let defender, _):
                if defender == world.localPlayerID, killTitle == nil {
                    killTitle = "BASE DEFENDED"
                }

            case .pointsLost:
                // Not shown: the respawn panel stays about getting back in.
                // The leaderboard already says where you stand.
                break

            case .hurt(let victim, let amount, let attacker, let position):
                // Only the hits you land. Not the ones you take - your health bar
                // already says that - and not every exchange between bots, which
                // would be a screen full of numbers.
                if attacker == world.localPlayerID, victim != world.localPlayerID {
                    if Stage3D.shared.isActive {
                        // In 3D, over the 3D world (Dec 2026) - see Stage3D.damage.
                        let target = world.actors[victim]
                        let lethal = !(target?.isAlive ?? false)
                        let heavy = target.map { Double(amount) >= Double($0.maxHealth) * GameScene.heavyHit } ?? false
                        Stage3D.shared.damage(at: position, amount: amount, heavy: heavy, lethal: lethal)
                    } else {
                        effectsRenderer.damage(at: position, amount: amount)
                    }
                    lastHitLanded = lastUpdateTime
                }
                // A heavy hit, yours or on you, stops the world for an instant
                // (Nov 2026) - see hitStop.
                // Never on the hit that eliminates - no stutter on eliminations.
                if GameScene.hitStops, attacker == world.localPlayerID || victim == world.localPlayerID,
                   let target = world.actors[victim], target.isAlive,
                   Double(amount) >= Double(target.maxHealth) * GameScene.heavyHit {
                    hitStop(0.035)
                }

            case .rearmed(let who, _, _):
                // Your chest paying you back, the moment it does.
                // Not said any more: you see it go on (Nov 2026: too many
                // alerts).
                _ = who
            }
        }
    }

    /// Keeps the placement outline honest.
    ///
    /// Re-asked every frame rather than only when the finger moves, because the
    /// answer changes while standing still: walk two tiles and the spot that was
    /// out of your claim is inside it, and the spot under your own feet stops being
    /// blocked the moment you step off it. An outline that went green at press time
    /// and stayed green would be the same lie the old blind tap told, just prettier.
    private func updatePlacementGhost(with world: World) {
        guard !matchDone,
              chestPanel.openChest == nil,
              !shopPanel.isOpen,
              let type = placingType,
              let player = world.localPlayer else {
            ghostType = nil
            ghostOrigin = nil
            placementGhost.hide()
            return
        }

        // A fresh selection starts on a spot that works, so picking a machine out
        // shows you where it could go instead of a red rectangle over your feet.
        // Only the FIRST frame - after that it is yours to aim.
        if ghostType != type {
            ghostType = type
            ghostOrigin = PlacementSystem.suggestion(for: type, by: player, in: world)
                ?? PlacementSystem.origin(of: type, tappedAt: player.feet)
        }

        guard let origin = ghostOrigin else {
            placementGhost.hide()
            return
        }

        placementGhost.show(type, at: origin,
                            valid: PlacementSystem.canPlace(type, at: origin,
                                                            by: player, in: world))
    }

    /// The right-hand controls: the aim stick, always, and your chest's button in
    /// the heal button's spot while you are at your own chest.
    private func updateRightControl(with world: World) {
        // The match is finished; nothing gets its controls back.
        guard !matchDone else { return }
        guard let player = world.localPlayer else { return }

        // Dead: no shopping until you are back. The shop shuts if it was open -
        // nothing can be bought while respawning anyway - and its button goes
        // until you are on your feet again.
        if !player.isAlive, shopPanel.isOpen { shopPanel.close() }

        // Both sticks go away while you have your head in a chest.
        //
        // You therefore stand still to rummage, which is a real cost and the
        // intended one: a chest is inside your own walls, and a moment spent not
        // watching the door is the trade for reorganising your bag. The panel is
        // never a trap - the back button is large, and it closes itself the instant
        // anything puts the chest out of reach.
        // Note what is NOT touched here: cornerAction. It records what the corner
        // is SHOWING, and while the panel is up the corner shows nothing. Writing
        // .aim into it here - which this used to do - was a lie that outlived the
        // panel: on closing, the corner wanted .aim, found it already believed
        // .aim, and skipped the work of putting the stick back. The stick stayed
        // gone until walking back to the chest forced a different value through,
        // which is exactly how the bug presented.
        if chestPanel.openChest != nil || shopPanel.isOpen {
            hint.hide()
            moveStick.isHidden = true
            moveStick.end()
            aimStick.isHidden = true
            aimStick.end()
            openButton.isHidden = true
            shopButton.isHidden = shopPanel.isOpen || kioskShop

            // The bar stays up for a CHEST, where it is half the transaction - what
            // you can store is what is in it - and goes away for the SHOP, where it
            // is nothing but clutter behind a panel. That difference is the whole
            // reason the shop stopped being two interfaces at once.
            hotbar.isHidden = shopPanel.isOpen

            // And the standings go with it. The panel is as wide as a small phone
            // allows, so its top-right corner and the leaderboard's bottom-left
            // corner want the same points - and of the two, a table of scores is
            // the one nobody is reading while they shop.
            leaderboard.isHidden = shopPanel.isOpen
            return
        }

        shopButton.isHidden = !player.isAlive || kioskShop
        hotbar.isHidden = false
        leaderboard.isHidden = false


        moveStick.isHidden = false

        // The aim stick is always the aim stick. Your own chest, when you are at
        // it, gets a button in the heal button's spot instead - see
        // updateQuickButton, which stands aside for it. Crates need no button:
        // they open as you reach them (see AssistSystem).
        aimStick.isHidden = false
        // Faint while there is nothing to shoot with.
        if matchLive, victoryAt == nil, player.isAlive {
            let wanted: CGFloat = world.isArmed(player) ? 1 : 0.35
            aimStick.alpha += (wanted - aimStick.alpha) * min(1, CGFloat(frameDelta) * 8)
        }

        #if os(iOS) || os(tvOS)
        // Not swapped under a thumb that is pressing it.
        guard openTouch == nil else { return }
        #endif

        // Only YOURS. Standing next to somebody else's leaves it to the blaster:
        // shooting it is what opens it.
        let wanted: CornerAction
        if let chest = world.reachableChest(for: player), chest.owner == player.team {
            wanted = .chest(chest.id)
        } else {
            wanted = .aim
        }
        cornerAction = wanted
        // In 3D your chest is tapped instead - it is ringed in white with an
        // arrow over it (Stage3D.markChest), so there is no button for it.
        openButton.isHidden = wanted == .aim || Stage3D.shared.isActive
    }

    // MARK: - Winning (Nov 2026)

    /// When the win landed, in frame time, or nil. From then the world is
    /// frozen and nothing can be pressed until the results are up.
    private var victoryAt: TimeInterval?

    /// From the dance starting to the results card: the leap, the landing and a
    /// couple of bounces. The card then rises over the dance, which keeps going
    /// behind it. Measured from the dance rather than the win since the replay
    /// went in between (Nov 2026).
    private static let danceHold: TimeInterval = 2.6

    /// When the dance started, in frame time.
    private var danceAt: TimeInterval?

    /// The win's frozen beat before the dance.
    private static let freezeBeforeDance: TimeInterval = 0.4

    /// Whether the replay has had its turn.
    private var replayDone = false

    /// The match is finished for this screen: the whistle has gone, or you have
    /// won and are dancing.
    /// Or the results are already up - out of lives, they come up on the real
    /// clock before the slowed world's own linger is over (Nov 2026).
    ///
    /// False before there is a world. A scene lays itself out while it is still
    /// being made, and after PLAY AGAIN Bodies.solid is still the last match's,
    /// so layOutUI got as far as asking this and crashed (Dec 2026). From the
    /// menu it never did.
    private var matchDone: Bool {
        guard world != nil else { return false }
        return world.isOver || victoryAt != nil || !results.isHidden
    }

    /// Everybody else is out and you are not. The same test World.lastOneStanding
    /// makes, without its linger - the linger is replaced by the dance.
    private var youHaveWon: Bool {
        guard let me = world.localPlayer, !world.isKnockedOut(me.team),
              !world.knockedOut.isEmpty else { return false }
        return world.stillIn <= 1
    }

    /// The win. Heath: "I want to have the player emote when they win and then
    /// commence to the victory screen more seamlessly. At the moment, if you
    /// win, there is just a brief moment where you can run around."
    ///
    /// The world stops on the spot and your controls fade away. A beat later
    /// the final knockout plays again (startReplay), then the camera eases in
    /// on you, you leap and dance (ActorRenderer.celebrate), confetti rains and
    /// the fanfare plays (startDance). danceHold later the results rise over
    /// all of it.
    private func beginVictory(at time: TimeInterval) {
        victoryAt = time

        // Nothing left hanging in the air over the dance (Nov 2026): Heath,
        // "bullets etc should despawn as well". The shots and thrown bombs in
        // flight when the world froze are cleared, quietly - no impact puffs.
        world.projectiles = []
        world.bombs = []
        projectileRenderer.forgetHistory()

        chestPanel.close()
        shopPanel.close()
        moveStick.end()
        aimStick.end()
        #if os(iOS) || os(tvOS)
        moveTouch = nil
        aimTouch = nil
        openTouch = nil
        throwTouch = nil
        healTouch = nil
        pending = nil
        #endif
        selectedSlot = nil

        // Faded rather than snapped off, so the screen clears for the moment
        // instead of blinking.
        // The match panel too, now the ribbon takes the top of the screen.
        let controls: [SKNode] = [moveStick, aimStick, shopButton, hotbar, openButton,
                                  throwButton, healButton, pauseButton, quickBuy,
                                  baseUpgrade, supplyCompass, baseCompass, matchPanel,
                                  hint, announcement, killFeed]
        for control in controls {
            control.run(Motion.eased(.fadeOut(withDuration: 0.3), Motion.cubicOut), withKey: "victoryFade")
        }

        // A beat frozen on the moment, then the dance; the replay comes after
        // the confetti (Nov 2026) - see update.
        run(.sequence([
            .wait(forDuration: GameScene.freezeBeforeDance),
            .run { [weak self] in self?.startDance() }
        ]), withKey: "victory")
    }

    /// You dance, confetti rains and the fanfare plays; danceHold later the
    /// results come up.
    private func startDance() {
        guard danceAt == nil, let world else { return }
        danceAt = lastUpdateTime
        let base = GridGeometry.zoom(for: size)
        SoundPlayer.shared.play(.victory)
        Haptics.shared.play(.success)
        if let me = world.localPlayer, me.isAlive {
            actorRenderer.celebrate(me.id)
            Stage3D.shared.emote(me.id, .victory)
        }
        let spot = world.localPlayer.map(\.position)
            ?? GridGeometry.position(for: cameraController.node.position)
        effectsRenderer.victory(at: spot)
        victoryConfetti.fire(extent: CGSize(width: size.width / 2 / uiScale,
                                            height: size.height / 2 / uiScale))
        // In on you, a little - the HUD hangs off the camera and is not
        // scaled with it.
        cameraController.node.run(
            Motion.eased(.scale(to: base * 0.8, duration: 0.8), Motion.inOut),
            withKey: "cameraZoom")
    }

    // MARK: - The replay (Nov 2026)
    //
    // Heath: "A replay of the winning moment... a short final kill or best
    // moment replay before the results." The last knockout of the match, shown
    // again between the frozen moment and the dance: film bars slide in, the
    // two seconds before it play back at full speed, the last few tenths slow
    // right down, and it holds in slow motion on the knockout itself while
    // the elimination plays out. A tap skips it.
    //
    // Played by putting the recorded actors and shots back into the frozen
    // world one tick at a time and letting the renderers draw them; the real
    // final state goes back in afterwards - see ReplayRecorder.

    private var replayClip: ReplayRecorder.Clip?
    /// How far into the clip, in ticks.
    private var replayHead: Double = 0
    /// The last frame put into the world.
    private var replayShown = -1
    /// Real seconds left to hold on the knockout once the clip has run out.
    private var replayHoldLeft: TimeInterval = 0
    /// The world's real actors and shots, put back when the replay ends.
    private var replaySaved: (actors: [ActorID: Actor], projectiles: [Projectile], bombs: [Bomb],
                              map: TileMap, reinforced: Set<GridPoint>)?
    /// The recorded map revision on screen, so the walls are only swapped
    /// when the replay reaches a change.
    private var replayMapShown = -1
    /// Where the camera looks while it plays.
    private var replayFocus: Vec2?

    /// Ticks of lead-in before the knockout: two seconds.
    private static let replayLeadIn = 120
    /// It slows this many ticks before the knockout...
    private static let replaySlowFrom = 22
    /// ...to this speed...
    private static let replaySlow = 0.35
    /// ...and holds on the knockout for this long, in real seconds.
    private static let replayHold: TimeInterval = 1.0
    /// The camera's subject while the replay plays, so it travels there and
    /// back rather than cutting.
    private static let replaySubject = ActorID(-7)

    /// Starts the replay. False when there is nothing worth replaying.
    private func startReplay() -> Bool {
        guard replayClip == nil,
              let clip = replayRecorder.finalKnockout(leadIn: GameScene.replayLeadIn) else { return false }
        replayClip = clip
        loadout.isHidden = true
        replayHead = 0
        replayShown = -1
        replayHoldLeft = GameScene.replayHold
        replaySaved = (world.actors, world.projectiles, world.bombs, world.map, world.reinforced)
        replayMapShown = -1

        if let me = world.localPlayer { actorRenderer.stopCelebrating(me.id) }
        actorRenderer.forgetHistory()
        effectsRenderer.forgetHistory()
        projectileRenderer.forgetHistory()
        applyReplay(at: 0)

        replayFrame.show(extent: CGSize(width: uiSize.width / 2, height: uiSize.height / 2),
                         inset: safeLeft,
                         title: clip.killer == nil ? "FINAL MOMENT" : "FINAL KILL")

        // Like the game, not a film (Nov 2026): the usual zoom, and a dream
        // round the edges instead of black bars - the map blurred there under
        // a soft lilac haze. Cut in and out of on a soft flash.
        let aspect = Float(size.width / max(1, size.height))
        MomentArt.edgeOnly.uniforms = [SKUniform(name: "u_aspect", float: aspect)]
        replayDream.shader = MomentArt.edgeOnly
        for wash in [replayDream, replayHaze, replayVeil] { wash.size = size }
        replayDream.run(Motion.eased(.fadeIn(withDuration: 0.3), Motion.cubicOut))
        replayHaze.run(Motion.eased(.fadeIn(withDuration: 0.3), Motion.cubicOut))
        softFlash()

        cameraController.node.run(
            Motion.eased(.scale(to: GridGeometry.zoom(for: size), duration: 0.3), Motion.cubicOut),
            withKey: "cameraZoom")
        return true
    }

    /// The replay's first frame used to hitch (Nov 2026): Heath, "there is
    /// just a subtle lag spike before the replay animation". Its border is a
    /// shader, compiled the first time it draws, over a blur whose first
    /// capture sets up the whole capture-and-filter pipeline - both one-off
    /// costs, both landing on that frame. So both are paid here instead,
    /// under the black the match fades in from: the dream is drawn, all but
    /// invisible, for the intro's first frames with a real blurred capture
    /// behind it.
    private func warmReplayLook() {
        let aspect = Float(size.width / max(1, size.height))
        MomentArt.edgeOnly.uniforms = [SKUniform(name: "u_aspect", float: aspect)]
        replayDream.shader = MomentArt.edgeOnly
        replayDream.size = size
        replayHaze.size = size
        replayDream.alpha = 0.01
        replayHaze.alpha = 0.01
        if let view {
            let camera = cameraController.node
            glass.refresh(view: view, world: worldLayer, centre: camera.position,
                          zoom: camera.xScale, screen: size)
            if let texture = glass.texture { replayDream.texture = texture }
        }
    }

    /// A soft lilac-white flash that hides a cut.
    private func softFlash() {
        replayVeil.size = size
        replayVeil.removeAllActions()
        replayVeil.alpha = 0.85
        replayVeil.run(Motion.eased(.fadeOut(withDuration: 0.4), Motion.cubicOut))
    }

    /// Moves the replay on a frame. False once it has finished.
    private func advanceReplay(dt: TimeInterval) -> Bool {
        guard let clip = replayClip else { return false }
        let last = clip.frames.count - 1

        if replayHead < Double(last) {
            // Eased down into the slow part rather than dropped into it.
            let slowFrom = Double(clip.killIndex - GameScene.replaySlowFrom)
            let into = min(1, max(0, (replayHead - slowFrom) / 8))
            let speed = 1 + (GameScene.replaySlow - 1) * into
            worldLayer.speed = CGFloat(speed)
            replayHead = min(Double(last), replayHead + dt * 60 * speed)
            applyReplay(at: replayHead)
            return true
        }

        // Held on the knockout, in slow motion, while it plays out.
        worldLayer.speed = CGFloat(GameScene.replaySlow)
        replayHoldLeft -= dt
        return replayHoldLeft > 0
    }

    /// Puts the replay at `head` ticks into the world, and plays the events of
    /// every frame passed on the way.
    ///
    /// Between two recorded ticks, everybody and every shot is put part of the
    /// way from one to the next (Nov 2026). Slowed to a third, whole ticks
    /// alone held each position for three frames and stepped - Heath: "the
    /// frame count feels like it really drops and doesnt feel smooth".
    private func applyReplay(at head: Double) {
        guard let clip = replayClip, !clip.frames.isEmpty else { return }
        let index = min(clip.frames.count - 1, max(0, Int(head)))
        let part = head - Double(index)

        if index > replayShown {
            for passed in (replayShown + 1)...index {
                replayDispatch(clip.frames[passed].events)
            }
            replayShown = index
        }

        let frame = clip.frames[index]
        var actors = frame.actors
        var projectiles = frame.projectiles
        if part > 0, index + 1 < clip.frames.count {
            let next = clip.frames[index + 1]
            for (id, now) in frame.actors {
                // Not across a death, a respawn or anything that jumped.
                guard let then = next.actors[id], now.isAlive, then.isAlive,
                      (then.position - now.position).length < 1.5 else { continue }
                actors[id]?.position = now.position + (then.position - now.position) * part
            }
            var ahead: [ProjectileID: Vec2] = [:]
            for shot in next.projectiles { ahead[shot.id] = shot.position }
            for slot in projectiles.indices {
                guard let then = ahead[projectiles[slot].id] else { continue }
                let now = projectiles[slot].position
                projectiles[slot].position = now + (then - now) * part
            }
        }
        world.actors = actors
        world.projectiles = projectiles

        // Bombs in the air, glided like the shots, and the walls as they were.
        var bombs = frame.bombs
        if part > 0, index + 1 < clip.frames.count {
            var ahead: [BombID: Vec2] = [:]
            for bomb in clip.frames[index + 1].bombs { ahead[bomb.id] = bomb.position }
            for slot in bombs.indices {
                guard let then = ahead[bombs[slot].id] else { continue }
                let now = bombs[slot].position
                bombs[slot].position = now + (then - now) * part
            }
        }
        world.bombs = bombs
        if let map = frame.map, frame.mapRevision != replayMapShown {
            replayMapShown = frame.mapRevision
            world.showMap(map, reinforced: frame.reinforced)
        }

        // On the one who did it, and on both while they are close together.
        // Eased towards rather than snapped to, so the shot drifts when one
        // of them goes down instead of jumping.
        let killer = clip.killer.flatMap { actors[$0] }.flatMap { $0.isAlive ? $0 : nil }
        let victim = actors[clip.victim].flatMap { $0.isAlive ? $0 : nil }
        let target: Vec2?
        if let killer, let victim, (killer.position - victim.position).length < 8 {
            target = (killer.position + victim.position) * 0.5
        } else {
            target = killer?.position ?? victim?.position
        }
        if let target {
            if let was = replayFocus {
                replayFocus = was + (target - was) * min(1, frameDelta * 7)
            } else {
                replayFocus = target
            }
        }
    }

    /// The parts of a recorded frame's events worth seeing again: the blasts,
    /// the hits and the knockout. No banners, hints or haptics - it already
    /// happened.
    private func replayDispatch(_ events: [WorldEvent]) {
        for event in events {
            switch event {
            case .blast, .fireworks, .confetti, .spiked, .hurt:
                dispatch([event], in: world)
                // The 3D picture's own blasts too (Dec 2026: bombs in replays).
                if Stage3D.shared.isActive { Stage3D.shared.play([event]) }
            case .kill(let victim, let killer, let position, _, _):
                effectsRenderer.mark(killAt: position, mine: killer == world.localPlayerID)
                if let killer, killer != victim {
                    actorRenderer.cheer(killer)
                    Stage3D.shared.emote(killer, .elimination)
                }
                SoundPlayer.shared.play(.elimination, at: position, heardFrom: ears)
            default:
                break
            }
        }
    }

    /// Jumps to the end of the replay - a tap.
    private func skipReplay() {
        guard let clip = replayClip else { return }
        replayShown = clip.frames.count - 1
        replayHead = Double(clip.frames.count - 1)
        replayHoldLeft = 0
    }

    /// Puts the real world back and takes the bars away.
    private func finishReplay() {
        if let saved = replaySaved {
            world.actors = saved.actors
            world.projectiles = saved.projectiles
            world.bombs = saved.bombs
            world.showMap(saved.map, reinforced: saved.reinforced)
        }
        replaySaved = nil
        replayClip = nil
        replayFocus = nil
        actorRenderer.forgetHistory()
        effectsRenderer.forgetHistory()
        projectileRenderer.forgetHistory()
        worldLayer.speed = 1
        replayFrame.hide()
        softFlash()
        for wash in [replayDream, replayHaze] {
            wash.run(Motion.eased(.fadeOut(withDuration: 0.3), Motion.cubicIn))
        }
    }

    // MARK: - Hit-stop (Nov 2026)
    //
    // Heath: "Even a tiny freeze on heavy hits makes combat feel punchier. It
    // shouldn't be overdone though, gameplay needs to feel seamless."
    //
    // The world all but stops for a few hundredths of a second on a heavy hit
    // landing (yours, or on you) - never on an elimination, yours or anybody's
    // (Nov 2026: "no stutter / slow motion for eliminations"). The HUD never
    // stops.
    //
    // Slow motion mid-match went for a while (Heath, "it does feel a bit
    // weird mid game") and came back for your flag being taken (Nov 2026:
    // "This is a serious moment in the game, it should slomo"), then for your
    // own good moments: a better helmet or blaster going on, taking somebody's
    // flag, and switching a power-up on - each with an emote on your figure.
    // Heath: "This will add nice dramatic effects... Dont let it take away from
    // the game play... dont add slow motion when getting an elimination." So
    // the small ones are short and gentle (a little over half speed for well
    // under a second), the big ones deeper, nothing interrupts a deeper one
    // already running, and an elimination never slows anything.
    //
    // It glides rather than steps - see the step loop in update, which runs one
    // small step a frame while the clock is slowed, so nothing jumps the way
    // whole ticks held for several frames did in the replay.

    private var hitStopUntil: TimeInterval = 0
    /// See sayNoBlaster.
    private var noBlasterSaid = 0
    private var noBlasterNext: TimeInterval = 0
    private var lastHitStop: TimeInterval = -10
    private var slowMo: (start: TimeInterval, length: TimeInterval, floor: Double)?

    private static let hitStopScale = 0.04
    /// Off (Dec 2026, lag spikes): two frozen frames on every heavy hit, up to
    /// four times a second in a fight, looked exactly like the game stuttering.
    private static let hitStops = false
    /// A hit taking at least this share of its target's health is heavy.
    private static let heavyHit = 0.3
    /// How slow the flag moment runs, and how it eases in and out.
    private static let slowMoFloor = 0.3
    private static let slowMoIn: TimeInterval = 0.18
    private static let slowMoOut: TimeInterval = 0.55

    /// How fast the world's clock runs this frame, nought to one.
    private func timeScale(at now: TimeInterval) -> Double {
        // Everybody's clock - see isParty.
        if isParty { return 1 }
        if now < hitStopUntil { return GameScene.hitStopScale }
        guard let slow = slowMo else { return 1 }
        let into = now - slow.start
        guard into < slow.length else {
            slowMo = nil
            return 1
        }
        let low = slow.floor
        // Eased in and out over at most these, and over less for a short one,
        // so a quick dip is still a dip and not a lurch.
        let easeIn = min(GameScene.slowMoIn, slow.length * 0.25)
        let easeOut = min(GameScene.slowMoOut, slow.length * 0.55)
        if into < easeIn {
            let t = into / easeIn
            return 1 + (low - 1) * t * (2 - t)
        }
        let outFrom = slow.length - easeOut
        if into > outFrom {
            let t = (into - outFrom) / easeOut
            return low + (1 - low) * t * t
        }
        return low
    }

    /// Slows the world, and leans the camera in, for `length` real seconds.
    /// - Parameters:
    ///   - floor: how slow it gets at its slowest.
    ///   - lean: how far the camera leans in, as a share of its usual zoom.
    /// Rings the stick the tutorial's lesson is about (Dec 2026) - see
    /// TutorialLessons.focus.
    private func placeTutorialFocus(world: World) {
        guard let tutorial else { return }
        let ring = tutorial.focusRing
        var spot: CGPoint?
        var size: CGFloat = 40
        func at(_ node: SKNode, _ radius: CGFloat) {
            guard !node.isHidden, let parent = node.parent else { return }
            spot = hud.convert(node.position, from: parent)
            size = radius
        }
        let stick = JoystickNode.baseRadius * moveStick.xScale + 10
        switch tutorial.focus {
        case .moveStick?: at(moveStick, stick)
        case .aimStick?: at(aimStick, stick)
        case nil:
            break
        }
        guard let spot, !matchDone, !shopPanel.isOpen, chestPanel.openChest == nil else {
            ring.isHidden = true
            return
        }
        ring.isHidden = false
        ring.position = spot
        ring.fit(size)
    }

    private func slowMotion(for length: TimeInterval,
                            floor: Double = GameScene.slowMoFloor,
                            lean: CGFloat = 0.86) {
        guard momentsAllowed else { return }
        // A deeper one already running is not cut short by a lighter one.
        if let running = slowMo, lastUpdateTime - running.start < running.length,
           floor >= running.floor {
            return
        }
        slowMo = (lastUpdateTime, length, floor)
        let base = GridGeometry.zoom(for: size)
        let settle = min(0.5, length * 0.45)
        cameraController.node.run(.sequence([
            Motion.eased(.scale(to: base * lean, duration: min(0.3, length * 0.3)), Motion.cubicOut),
            .wait(forDuration: max(0, length - settle - min(0.3, length * 0.3))),
            Motion.eased(.scale(to: base, duration: settle), Motion.inOut)
        ]), withKey: "cameraZoom")
    }

    // MARK: - Your good moments (Nov 2026)

    /// A quick punch rather than a slow moment, for a gear upgrade or a
    /// power-up (Nov 2026). Heath, on half a second and more of slow motion
    /// for each: "there might be too much slow motion with the upgrades and
    /// power ups... make the slow motion animation faster, or change the type
    /// of animation i still want it to feel impactful". So the clock only dips
    /// - to about three quarters, for a third of a second - and the camera
    /// punches in and springs back, which is where the impact comes from.
    /// Taking a flag and losing yours keep their real slow motion.
    ///
    /// - Parameter strength: how far the camera punches in, as a share of
    ///   its zoom.
    private func momentPunch(_ strength: CGFloat) {
        guard momentsAllowed else { return }
        // Not over a deeper slow moment already running.
        if let running = slowMo, lastUpdateTime - running.start < running.length,
           running.floor < GameScene.punchFloor {
            return
        }
        // No dip of the clock mid-fight (Nov 2026): Heath, "its weird to be in
        // pvp, get an upgrade and it goes slow motion too". The camera punch
        // alone, then.
        if !inAFight {
            slowMotion(for: GameScene.punchLength, floor: GameScene.punchFloor, lean: 1)
        }
        let base = GridGeometry.zoom(for: size)
        cameraController.node.run(.sequence([
            Motion.eased(.scale(to: base * (1 - strength), duration: 0.08), Motion.cubicOut),
            Motion.eased(.scale(to: base, duration: 0.38)) { Motion.backOut($0, overshoot: 2) }
        ]), withKey: "cameraZoom")
    }

    private static let punchLength: TimeInterval = 0.32
    private static let punchFloor = 0.72

    /// When you went out of the match for good, in frame time - see
    /// downMoment and the step loop.
    private var finalOutAt: TimeInterval?
    /// Real seconds from going out to the results, and how slow it gets.
    private static let finalOutHold: TimeInterval = GameConfig.Lives.outLinger
    private static let finalOutFloor = 0.12

    /// When you last landed a hit, for inAFight.
    private var lastHitLanded: TimeInterval = -100

    /// Hit lately, or hitting somebody lately.
    private var inAFight: Bool {
        guard let me = world.localPlayer else { return false }
        return me.secondsSinceHit < GameConfig.AI.combatRecency
            || lastUpdateTime - lastHitLanded < GameConfig.AI.combatRecency
    }

    /// The gear watched for a rung going up, and whether you were alive to see
    /// it - so a respawn re-dressing you is not taken for an upgrade.
    private var watchedHelmet: HelmetTier?
    private var watchedBlaster: BlasterTier?
    private var watchedAlive = false

    /// A better helmet or blaster going on, however it got there - off the
    /// ground, out of a chest, from the shop or from the bar. Short and gentle
    /// for the everyday rungs, a little deeper for the rare ones, with a
    /// cheer on your figure on top of ActorRenderer's own gear moment.
    private func watchGear() {
        guard let me = world.localPlayer else { return }
        defer {
            watchedHelmet = me.helmet
            watchedBlaster = me.blaster
            watchedAlive = me.isAlive
        }
        guard me.isAlive, watchedAlive,
              let helmet = watchedHelmet, let blaster = watchedBlaster else { return }
        let newHelmet = me.helmet > helmet
        let newBlaster = me.blaster > blaster
        guard newHelmet || newBlaster else { return }

        // Nothing extra any more (Nov 2026): Heath, "im not sure about the
        // zoom in animations when getting an upgrade. maybe there shouldnt be
        // any slowmotion / special animation when getting a helmet / blaster
        // upgrade". The camera punch and the cheer went; the gear's own moment
        // on the figure (ActorRenderer.geared) is all there is. Kept as the
        // one place to hang anything that comes back.
    }

    // MARK: - Flag lost (Nov 2026)

    //
    // Heath: "The banner when your flag gets stolen needs to be more
    // impactful... it should slomo" and "There is also a glitch where the flag
    // gets taken while the respawn screen is displayed, it overlaps and looks
    // wrong. Both are important to display though."
    //
    // The world slows to a third for a second and a half and the camera leans
    // in, a red edge flashes, and FLAG LOST lands big in the upper middle with
    // NO MORE RESPAWNS under it. If you are down when it happens, ELIMINATED
    // makes way for it (it takes the same spot) and the respawn card eases
    // down a little so the two stack cleanly - FLAG LOST above, the card,
    // now saying LAST LIFE or YOU'RE OUT, below. Going down while it is still
    // up shows the card under it the same way, without ELIMINATED on top.

    /// Where the respawn card sits while FLAG LOST is above it.
    private static let cardUnderFlagLost: CGFloat = -40

    private func flagLostMoment() {
        guard matchLive, victoryAt == nil, replayClip == nil else { return }
        slowMotion(for: 1.5)

        hitFlash.size = size
        hitFlash.removeAllActions()
        hitFlash.alpha = 1
        hitFlash.run(Motion.eased(.fadeOut(withDuration: 0.9), Motion.cubicOut))

        SoundPlayer.shared.play(.notification)
        Haptics.shared.play(.died)

        flagLost.show(at: uiSize.height * 0.24)
        if downShown {
            eliminated.dismiss(animated: true)
            makeRoomUnderFlagLost()
        }
    }

    /// Eases the respawn card down out of FLAG LOST's way.
    private func makeRoomUnderFlagLost() {
        respawnBanner.run(Motion.eased(.moveTo(y: GameScene.cardUnderFlagLost, duration: 0.35),
                                       Motion.cubicOut), withKey: "room")
    }

    /// Only mid-match: never in the countdown, the win or a replay.
    private var momentsAllowed: Bool {
        matchLive && victoryAt == nil && replayClip == nil && !world.isOver
    }

    private func hitStop(_ seconds: TimeInterval, force: Bool = false) {
        guard momentsAllowed else { return }
        let now = lastUpdateTime
        guard force || now - lastHitStop > 0.25 else { return }
        lastHitStop = now
        hitStopUntil = max(hitStopUntil, now + seconds)
    }

    // MARK: - Going down (Nov 2026)
    //
    // Heath: "respawns should feel a bit more dramatic like youve been
    // eliminated to feel more impactful" - and then "remember no stutter /
    // slow motion for eliminations. the respawn / game over screen when
    // getting killed needs to be more seamless too". So nothing stops or
    // shakes: a red edge flashes in, ELIMINATED settles onto the screen with
    // who did it under it, a dark edge closes in and the controls dim for as
    // long as you are down, and the respawn card fades in under the words.
    // Coming back, all of it eases away together. Out of lives, the controls
    // go altogether and everything stays up until the results rise over it.

    private func downMoment(by killer: ActorID?) {
        guard momentsAllowed, let me = world.localPlayer else { return }
        // No freeze and no shake (Nov 2026): Heath, "remember no stutter /
        // slow motion for eliminations". The flash, the words and the edge
        // carry it, and the game never hitches.
        //
        // A slow moment as you went down was tried and taken out again
        // (Nov 2026): Heath, "maybe no slow motion when eliminated". The one
        // as you respawn stays - see updateDownEdge.
        //
        // Except the last one (Nov 2026): Heath, "a final elimination should
        // go into complete slow motion after a flag before it fades to the
        // game over screen". Out of lives, the world sinks to a crawl and
        // stays there, and the results rise over it finalOutHold later - a
        // real-time wait, since the world's own clock is barely moving.
        if world.isKnockedOut(me.team), !isParty {
            finalOutAt = lastUpdateTime
            slowMotion(for: GameScene.finalOutHold + 2, floor: GameScene.finalOutFloor, lean: 0.84)
        }

        hitFlash.size = size
        hitFlash.removeAllActions()
        hitFlash.alpha = 1
        hitFlash.run(Motion.eased(.fadeOut(withDuration: 0.55), Motion.cubicOut))

        // The card starts in the middle, or under FLAG LOST if that is up -
        // and then ELIMINATED does not go on top of it (Nov 2026).
        respawnBanner.removeAction(forKey: "room")
        if flagLost.isShowing {
            respawnBanner.position = CGPoint(x: 0, y: GameScene.cardUnderFlagLost)
            return
        }
        respawnBanner.position = .zero

        let name = killer.flatMap { $0 == me.id ? nil : world.actors[$0]?.name }
        eliminated.show(by: name, at: uiSize.height * 0.24, final: world.isKnockedOut(me.team))
    }

    /// Steps the feed down under the quick buy offer while it is up, and
    /// back up when it goes.
    private func placeKillFeed() {
        let low = !quickBuy.isHidden && quickBuy.alpha > 0.05
        guard low != killFeedLow else { return }
        killFeedLow = low
        let y = killFeedTop - (low ? QuickBuyNode.size.height + 8 : 0)
        killFeed.run(Motion.eased(.moveTo(y: y, duration: 0.25), Motion.cubicOut), withKey: "spot")
    }

    /// A line in the elimination feed. Names in their team's colour; yours
    /// on a stronger plate.
    private func feedLine(actor: ActorID?, victim: ActorID? = nil, victimTeam: TeamID? = nil,
                          kind: KillFeedNode.Kind) {
        guard matchLive, victoryAt == nil else { return }
        func entry(_ id: ActorID) -> (name: String, colour: SKColor)? {
            guard let who = world.actors[id] else { return nil }
            return (who.name, RenderPalette.vibrantColour(for: who.team))
        }
        let loser: (name: String, colour: SKColor)?
        if let victim {
            loser = entry(victim)
        } else if let victimTeam {
            let owner = world.actors.values.sorted { $0.id.raw < $1.id.raw }
                .first { $0.team == victimTeam }
            loser = (owner?.name ?? RenderPalette.colourName(for: victimTeam),
                     RenderPalette.vibrantColour(for: victimTeam))
        } else {
            loser = nil
        }
        guard let loser else { return }
        let doer = actor.flatMap { $0 == victim ? nil : entry($0) }
        let me = world.localPlayer
        let mine = actor == world.localPlayerID || victim == world.localPlayerID
            || (victimTeam != nil && victimTeam == me?.team)
        killFeed.add(actor: doer, victim: loser, kind: kind, mine: mine)
    }

    /// The dark edge, in while you are down and out again when you are back,
    /// with the controls dimmed under it - or gone, out of lives.
    private func updateDownEdge() {
        guard matchLive, victoryAt == nil, replayClip == nil else { return }
        let player = world.localPlayer
        let down = player.map { !$0.isAlive } ?? false
        let out = player?.isOut ?? false
        let state = down ? (out ? 2 : 1) : 0
        guard state != downState else { return }
        downState = state
        downShown = down

        downEdge.size = size
        downEdge.removeAllActions()
        downEdge.run(down
            ? Motion.eased(.fadeAlpha(to: 1, duration: 0.45), Motion.cubicOut)
            : Motion.eased(.fadeAlpha(to: 0, duration: 0.35), Motion.cubicIn))

        let controlsAlpha: CGFloat = state == 0 ? 1 : (state == 1 ? 0.3 : 0)
        for control in matchControls where control !== matchPanel {
            control.run(Motion.eased(.fadeAlpha(to: controlsAlpha, duration: 0.3), Motion.cubicOut),
                        withKey: "downFade")
        }
        if state == 0 {
            eliminated.dismiss(animated: true)
            // Back in: a short, gentle slow moment as you drop in (Nov 2026).
            slowMotion(for: 0.6, floor: 0.55, lean: 0.92)
        }
    }

    /// Puts the controls away and brings the table up.
    ///
    /// Called every frame once the clock runs out, and guarded by the results node
    /// already being visible, so the work happens exactly once.
    private func endMatch() {
        guard results.isHidden else { return }
        if replayClip != nil { finishReplay() }

        // XP for the match, worked out and saved BEFORE the results come up so
        // the screen can play the bar filling and any unlock.
        var award: Progress.Award?
        if let team = world.localPlayer?.team,
           let place = world.standings.firstIndex(where: { $0.team == team }) {
            award = Progress.award(score: world.score(for: team), place: place,
                                   difficulty: world.difficulty)
        }

        // And your rank (Dec 2026): where you placed, out of everybody. Out of
        // lives, this is as the results come up early - your place is settled
        // the moment you are knocked out. Not shown here: the shield on the
        // menu's level badge is the rank's only display (Heath's pick).
        if let team = world.localPlayer?.team,
           !isParty, let place = world.standings.firstIndex(where: { $0.team == team }) {
            Progress.settleRank(place: place, of: world.standings.count)
        }

        results.show(with: world, award: award, fanfare: victoryAt == nil)

        // In 3D the results are a stage of their own (Dec 2026) - see
        // ResultsNode.showOnStage - so nothing of the match is left over it.
        let onStage = Stage3D.shared.isActive && world.localPlayer != nil
        if onStage {
            let hud: [SKNode] = [leaderboard, matchPanel, shopButton, pauseButton, quickBuy, baseUpgrade,
                                 supplyCompass, baseCompass, hint, announcement, killFeed]
            for node in hud {
                node.run(Motion.eased(.fadeOut(withDuration: 0.2), Motion.cubicOut), withKey: "stageFade")
            }
        }

        // The match blurs behind it as it comes up - see resultsBlur.
        if let view {
            let camera = cameraController.node
            glass.refresh(view: view, world: worldLayer, centre: camera.position,
                          zoom: camera.xScale, screen: size)
            resultsBlur.texture = glass.texture
        }
        resultsBlur.size = size
        resultsBlur.removeAllActions()
        resultsBlur.alpha = 0
        if !onStage {
            resultsBlur.run(Motion.eased(.fadeIn(withDuration: 0.55), Motion.cubicOut))
        }

        // The first thing this game has ever remembered about how a match WENT.
        // A high-water mark and a count, so a bad match can never take anything
        // away - see Prefs, and the menu, which reads both.
        if let team = world.localPlayer?.team {
            Prefs.finishedMatch(won: world.standings.first?.team == team)
        }

        // A podium finish is the moment to ask for a rating - see RatePrompt.
        // After a pause, so the results land first, and only if they are still
        // up: never over the start of the next match.
        if let team = world.localPlayer?.team,
           let place = world.standings.firstIndex(where: { $0.team == team }),
           RatePrompt.shouldAsk(afterPlace: place) {
            run(.sequence([
                .wait(forDuration: 2.5),
                .run { [weak self] in
                    guard let self, self.world != nil, self.matchDone, !self.results.isHidden else { return }
                    RatePrompt.ask(in: self.view?.window?.windowScene)
                }
            ]), withKey: "ratePrompt")
        }

        // Everything you could press goes, including the chest panel if you happened
        // to have your head in one when the whistle went.
        chestPanel.close()
        shopPanel.close()

        // Put the standings back if the shop had them hidden when the whistle
        // went. The results panel covers them either way, but leaving a control's
        // visibility owned by a screen that no longer exists is how the aim stick
        // once went missing for a whole match.
        leaderboard.isHidden = false
        shopButton.isHidden = true
        moveStick.isHidden = true
        moveStick.end()
        aimStick.isHidden = true
        aimStick.end()
        openButton.isHidden = true
        throwButton.isHidden = true
        healButton.isHidden = true
        hotbar.isHidden = true
        // Eased away as the results rise, rather than snapped off (Nov 2026).
        respawnBanner.dismiss()
        killBanner.dismiss()
        eliminated.dismiss(animated: true)
        flagLost.dismiss()
        killFeed.dismiss()
        enemyCompass.clear()
        announcement.dismiss()
        rebuildTimer.dismiss()
        graceTimer.dismiss()
        baseCompass.update(offset: nil, bounds: .zero)

        #if os(iOS) || os(tvOS)
        moveTouch = nil
        aimTouch = nil
        openTouch = nil
        throwTouch = nil
        healTouch = nil
        pending = nil
        #endif
    }

    // MARK: - No base, no respawns (Nov 2026)

    /// Nothing said about having no respawns before your base is sealed
    /// (Nov 2026). Heath: "reduce the initial alert that says that there are
    /// no respawns until flag or something" - with too many alerts on screen,
    /// it was one more. The respawn card says LAST LIFE / YOU'RE OUT when it
    /// matters, and YOUR FLAG IS UP says the base is done.
    private func warnAboutNoBase(_ player: Actor) {
        // Out of wall blocks with walls still to lay (Dec 2026): said once in
        // a while, only at home. Off behind matchTips (Dec 2026: "remove the
        // alerts ... at start").
        guard GameScene.matchTips, world.wallsCostItems, player.isAlive, !BuildSystem.hasBlock(player),
              world.claim(for: player.team)?.contains(GridPoint(containing: player.feet)) == true,
              world.nextBuildTile(for: player.team) != nil,
              CACurrentMediaTime() - warnedNoWallsAt > 25, !hint.isShowing else { return }
        warnedNoWallsAt = CACurrentMediaTime()
        hint.show("OUT OF WALLS: FIND SOME IN CRATES OR THE SHOP", seconds: 2.4)
    }

    /// One notice at a time, in the one spot under the match panel.
    ///
    /// A kill is the most urgent news and takes the spot outright; a hint waits
    /// for it. The rebuild countdown is a status rather than news, so it steps
    /// aside for either and comes back once they have gone.
    private func updateNotices(with world: World) {
        if let player = world.localPlayer, !matchDone {
            rebuildTimer.update(remaining: world.buildLockRemaining(for: player.team))
            if world.graceLength > 0 { graceTimer.update(remaining: world.graceRemaining) }
            warnAboutNoBase(player)
        }

        let killShowing = !killBanner.isHidden
        hint.isSuppressed = killShowing
        rebuildTimer.setSuppressed(killShowing || hint.isShowing)
        graceTimer.setSuppressed(killShowing || hint.isShowing)
    }

    /// The arrow home, on the edge of the screen while your base is out of view.
    ///
    /// Red and shaking while you are being raided: somebody standing in your
    /// claim, or your wall freshly blown open.
    private func updateBaseCompass() {
        guard !matchDone,
              let team = world.localPlayer?.team,
              let claim = world.claim(for: team) else {
            baseCompass.update(offset: nil, bounds: .zero)
            baseCompass.setAlarm(false)
            return
        }

        let raided = world.intruder(in: team) != nil
            || world.buildLockRemaining(for: team) > 0
        if raided, !wasRaided {
            SoundPlayer.shared.play(.notification)
            Haptics.shared.play(.warning)
        }
        wasRaided = raided
        baseCompass.setAlarm(raided)

        let zoom = max(GridGeometry.zoom(for: self.size) * uiScale, 0.0001)
        let size = uiSize
        let eye = cameraController.node.position
        let home = GridGeometry.point(for: claim.centreTile.center)
        let offset = CGPoint(x: (home.x - eye.x) / zoom, y: (home.y - eye.y) / zoom)

        // The same frame the supply markers ride round.
        let edge: CGFloat = 38
        let bounds = CGRect(x: -size.width / 2 + safeLeft + edge,
                            y: -size.height / 2 + edge,
                            width: size.width - safeLeft - safeRight - edge * 2,
                            height: size.height - edge * 2)
        baseCompass.update(offset: offset, bounds: bounds, avoiding: hudFrames())
    }

    /// What the button above the corner is offering.
    private enum QuickAction: Equatable {
        case none
        /// The best heal for the damage taken; green when you are hurt enough
        /// that healing is the right call.
        case heal(slot: Int, recommended: Bool)
        /// A throw along your aim; green when that aim is on an enemy wall in
        /// range.
        case throwBomb(slot: Int, onTarget: Bool)
    }

    /// One button, one spot, and whichever job matters most right now - so there
    /// is never a second thing to find mid-fight. In order:
    ///
    ///   1. A bomb or a heal you picked out of the hotbar. You chose it; it
    ///      stays. A heal goes green when you are hurt enough to need it.
    ///   2. A heal, once you are below Player.tapHealBelow - green.
    ///   3. A bomb in your bag, while your aim is on an enemy wall in range -
    ///      green. Nothing to pick out: line up on a wall and the button is there.
    ///      Or while an enemy is within a throw of you (Nov 2026) - green when
    ///      you are aiming at them.
    ///   4. A heal, if you are hurt at all.
    ///   5. Nothing: the button goes away.
    private func quickAction(for player: Actor, in world: World) -> QuickAction {
        guard player.isAlive else { return .none }

        let onWall = GameScene.aimingAtEnemyWall(player, in: world)

        if let slot = throwingSlot {
            return .throwBomb(slot: slot, onTarget: onWall)
        }

        let heal = ConsumableSystem.bestHeal(for: player)
        let urgent = Double(player.health)
            < Double(player.maxHealth) * GameConfig.Player.tapHealBelow

        if let slot = healingSlot {
            return .heal(slot: slot, recommended: urgent && player.canUse(slot: slot))
        }

        if urgent, let slot = heal {
            return .heal(slot: slot, recommended: true)
        }

        // A bomb for a wall. Not a popper (Nov 2026): they barely scratch one,
        // and offering it would make it look like the way in. Fireworks for an
        // upgraded wall, or when there is no bomb (Nov 2026).
        if onWall {
            let upgraded = GameScene.enemyWallOwner(aimedAtBy: player, in: world)
                .map { world.baseLevel(of: $0) > 0 } ?? false
            let bomb = BombSystem.loadedSlot(of: player)
            let firework = player.inventory.firstSlot(holding: .fireworks)
            let pick = (upgraded ? firework ?? bomb : bomb ?? firework)
            if let slot = pick, BombSystem.canThrow(player, from: slot) {
                return .throwBomb(slot: slot, onTarget: true)
            }
        }

        // In a fight and not in danger - danger was step 2 - the bomb comes up
        // on its own (Nov 2026): Heath, "bombs should auto equip in pvp if
        // health is good". Green while your aim is on them.
        // A popper first in a fight - it is what they are for - and a bomb
        // only when there are none (Nov 2026).
        if let slot = player.inventory.firstSlot(holding: .popper)
                ?? BombSystem.loadedSlot(of: player),
           BombSystem.canThrow(player, from: slot),
           let foe = GameScene.foeInBombReach(of: player, in: world) {
            return .throwBomb(slot: slot, onTarget: GameScene.aiming(player, at: foe))
        }

        if let slot = heal {
            return .heal(slot: slot, recommended: false)
        }

        return .none
    }

    /// Whether a bomb thrown now, along the way you are pointing, would land on
    /// somebody else's wall.
    ///
    /// Walks the throw's path the way BombSystem flies it: the first solid thing
    /// it meets is what it hits, so a tree or your own wall in the way is a no.
    /// Out to the throw's full range, from where the bomb leaves the hand.
    /// The nearest enemy you could land a bomb on: alive, not hidden, not
    /// fresh off a respawn, and within a throw. See quickAction.
    private static func foeInBombReach(of player: Actor, in world: World) -> Actor? {
        var best: Actor?
        var shortest = GameConfig.Bomb.throwRange
        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let other = world.actors[id], other.isAlive,
                  other.team != player.team,
                  !other.isHidden,
                  other.invulnerability <= 0 else { continue }
            let distance = (other.position - player.position).length
            guard distance <= shortest else { continue }
            shortest = distance
            best = other
        }
        return best
    }

    // MARK: - The raid marker (Dec 2026)
    //
    // Heath: "when a player has a bomb in their inventory, when going near a
    // base, an indicator to tap to raid the base without having to press the
    // bomb button should appear to help players who dont know how to play
    // raid. it should look beautiful on the map and make sense." In 3D: a
    // purple target on the wall square and a dotted throw arc to it
    // (Stage3D.raidMark), with "TAP TO RAID" hanging over it (RaidTagNode).
    // A tap on either throws the bomb there (Command.throwToward).

    private func updateRaidMark(with world: World) {
        var wall: GridPoint?
        if Stage3D.shared.isActive, !matchDone, chestPanel.openChest == nil, !shopPanel.isOpen,
           CACurrentMediaTime() - raidTappedAt > 0.9,
           let player = world.localPlayer {
            wall = GameScene.raidWall(for: player, in: world)
        }
        raidWall = wall
        guard let wall, let player = world.localPlayer,
              let view = Stage3D.shared.viewPoint(of: wall.center, height: 2.1) else {
            if Stage3D.shared.isActive { Stage3D.shared.raidMark = nil }
            raidTag.hide()
            return
        }
        Stage3D.shared.raidMark = (wall, player.position)
        raidTag.position = hud.convert(convertPoint(fromView: view), from: self)
        raidTag.show()
    }

    /// "Add a token for the (shop) banner on kiosks when moving close to them
    /// (similar to what appears for raids)": over the kiosk in reach, while
    /// the shop is shut. Replaces the arrow that used to bob over it.
    private func updateShopTag(with world: World) {
        guard Stage3D.shared.isActive, kioskShop, !matchDone, !shopPanel.isOpen,
              chestPanel.openChest == nil,
              let player = world.localPlayer, player.isAlive,
              let kiosk = world.reachableKiosk(for: player),
              let view = Stage3D.shared.viewPoint(of: kiosk.centre, height: 2.95) else {
            shopTag.hide()
            return
        }
        shopTag.position = hud.convert(convertPoint(fromView: view), from: self)
        shopTag.show()
    }

    // MARK: - Placing assistant (Dec 2026)
    //
    // Heath: "I want to add trap / defense / kiosk placement assistant when
    // going into the base if they have it ... and havent placed enough items
    // in the base. player can tap if they want to place the item." Inside
    // your own built base, carrying a turret, kiosk or trap with room for
    // another: its green ghost on the best spot (PlacementSystem.suggestion)
    // and a PLACE tag over it. A tap on either puts it down. Not while you
    // are already placing something from the bar, or carrying a defence.

    private func updatePlaceAssist(with world: World) {
        var pick: (type: ItemType, origin: GridPoint)?
        let now = CACurrentMediaTime()
        if Stage3D.shared.isActive, !matchDone, chestPanel.openChest == nil, !shopPanel.isOpen,
           carry == nil, placingType == nil, raidWall == nil, now - placeTappedAt > 1.2,
           let player = world.localPlayer, player.isAlive,
           world.baseBuilt(player.team),
           world.claim(for: player.team)?.contains(GridPoint(containing: player.feet)) == true {
            if let held = placeSuggestion,
               player.inventory.firstSlot(holding: held.type) != nil,
               PlacementSystem.canPlace(held.type, at: held.origin, by: player, in: world) {
                pick = held
            } else {
                for type in GameScene.placeAssistOrder(in: player)
                where !PlacementSystem.baseIsFull(for: type, team: player.team, in: world) {
                    if let origin = PlacementSystem.suggestion(for: type, by: player, in: world),
                       PlacementSystem.canPlace(type, at: origin, by: player, in: world) {
                        pick = (type, origin)
                        break
                    }
                }
            }
        }
        placeSuggestion = pick
        // Just the green ghost on the spot, no tag (Dec 2026: "dont have a
        // banner that says place. just highlight it green") - see sync3D.
        guard GameScene.placeTagShown, let pick, let size = PlacementSystem.footprint(of: pick.type) else {
            placeTag?.hide()
            return
        }
        if placeTag == nil || placeTagType != pick.type {
            placeTag?.removeFromParent()
            let tag = MapTagNode.place(pick.type)
            hud.addChild(tag)
            placeTag = tag
            placeTagType = pick.type
        }
        let centre = Vec2(x: Double(pick.origin.col) + Double(size.width) / 2,
                          y: Double(pick.origin.row) + Double(size.height) / 2)
        let lift: Double
        switch pick.type {
        case .arcade: lift = 2.7
        case .turret: lift = 1.7
        default: lift = 0.8
        }
        guard let view = Stage3D.shared.viewPoint(of: centre, height: lift), let tag = placeTag else { return }
        tag.position = hud.convert(convertPoint(fromView: view), from: self)
        tag.show()
    }
    private var placeTagType: ItemType?

    // MARK: - Reinforce assistant (Dec 2026)
    //
    // Heath: "There should be assistant on reenforcing walls if the player has
    // the item in the inventory." Carrying reinforcements and stood by your
    // own wall: the blocks a use would reinforce glow green (Stage3D's
    // reinforceHints) and the slot rings. A tap on a green block spends one.

    private var reinforceSuggestion: [GridPoint] = []
    private var reinforceTappedAt: CFTimeInterval = 0
    /// The same for Walls items (Dec 2026): the gaps a tap would fill, shown
    /// as see-through blocks.
    private var buildSuggestion: [GridPoint] = []

    /// What the wall assistants' last search depended on (Dec 2026
    /// performance pass): the searches ran every frame; now only when the
    /// map, the reinforced blocks, the tile you stand on or what you carry
    /// has changed.
    private var assistKey: [Int] = []

    private func updateReinforceAssist(with world: World) {
        var tiles: [GridPoint] = []
        var gaps: [GridPoint] = []
        if Stage3D.shared.isActive, !matchDone, chestPanel.openChest == nil, !shopPanel.isOpen,
           carry == nil, placingType == nil, CACurrentMediaTime() - reinforceTappedAt > 0.35,
           let player = world.localPlayer, player.isAlive {
            let feet = GridPoint(containing: player.position)
            let key = [world.mapRevision, world.structureRevision, world.reinforced.count, feet.col, feet.row,
                       player.inventory.count(of: .reinforce), player.inventory.count(of: .wall)]
            if key == assistKey {
                tiles = reinforceSuggestion
                gaps = buildSuggestion
            } else {
                assistKey = key
                if player.inventory.firstSlot(holding: .reinforce) != nil {
                    tiles = ReinforceSystem.targets(for: player, in: world)
                }
                if world.wallsCostItems, player.inventory.firstSlot(holding: .wall) != nil {
                    gaps = BuildSystem.targets(for: player, in: world)
                }
            }
        } else {
            assistKey = []
        }
        reinforceSuggestion = tiles
        // A hole a reinforcement would fill shows as a block to come, the rest
        // as blocks to reinforce.
        let holes = tiles.filter { world.map[$0].blockOwner == nil }
        Stage3D.shared.reinforceHints = tiles.filter { world.map[$0].blockOwner != nil }
        buildSuggestion = gaps
        Stage3D.shared.buildHints = gaps + holes.filter { !gaps.contains($0) }
    }

    /// Whether a tap on the map landed on a green block, and if so spends one.
    private func fireReinforce(at touched: Vec2) -> Bool {
        // A green gap first: three walls (Dec 2026).
        if !buildSuggestion.isEmpty, let slot = world.localPlayer?.inventory.firstSlot(holding: .wall),
           buildSuggestion.contains(where: { tile in
               let box = Box(lower: Vec2(x: Double(tile.col), y: Double(tile.row)),
                             upper: Vec2(x: Double(tile.col + 1), y: Double(tile.row + 1)))
               return Stage3D.shared.covers(box, height: Double(ToonModels.wallHeight), touched: touched, slop: 16)
           }) {
            SoundPlayer.shared.play(.block)
            Haptics.shared.play(.build)
            queuedCommands.append(.useItem(slot: slot))
            reinforceTappedAt = CACurrentMediaTime()
            buildSuggestion = []
            Stage3D.shared.buildHints = []
            return true
        }
        guard !reinforceSuggestion.isEmpty,
              let slot = world.localPlayer?.inventory.firstSlot(holding: .reinforce) else { return false }
        let hit = reinforceSuggestion.contains { tile in
            let box = Box(lower: Vec2(x: Double(tile.col), y: Double(tile.row)),
                          upper: Vec2(x: Double(tile.col + 1), y: Double(tile.row + 1)))
            return Stage3D.shared.covers(box, height: Double(ToonModels.wallHeight), touched: touched, slop: 16)
        }
        guard hit else { return false }
        SoundPlayer.shared.play(.upgrade)
        Haptics.shared.play(.build)
        queuedCommands.append(.useItem(slot: slot))
        reinforceTappedAt = CACurrentMediaTime()
        reinforceSuggestion = []
        Stage3D.shared.reinforceHints = []
        return true
    }

    /// Whether the PLACE tag stands over the spot. Off.
    private static let placeTagShown = false

    /// Which carried item is offered first: defences, then the kiosk, then traps.
    private static func placeAssistOrder(in player: Actor) -> [ItemType] {
        let carried = Set(player.inventory.slots.compactMap { $0?.type })
        var order: [ItemType] = []
        if carried.contains(.turret) { order.append(.turret) }
        for type in carried.sorted(by: { "\($0)" < "\($1)" }) {
            if case .arcade = type { order.append(type) }
        }
        if carried.contains(.spikes) { order.append(.spikes) }
        if carried.contains(.sticky) { order.append(.sticky) }
        return order
    }

    private func firePlace() {
        guard let place = placeSuggestion,
              let command = PlacementSystem.command(for: place.type, at: place.origin) else { return }
        // A kiosk going down plays the arcade sound (Dec 2026).
        if case .arcade = place.type { SoundPlayer.shared.play(.arcadeBreak) }
        queuedCommands.append(command)
        placeTappedAt = CACurrentMediaTime()
        placeSuggestion = nil
        placeTag?.hide()
    }

    // MARK: - Stink and foam suggestions (Dec 2026)
    //
    // Heath: "add assistance for foam and stink bombs, similar to raids. it
    // shouldnt be a constant thing thats on, but it should occur when feels
    // necessary (best spots to raise a foam bomb and best spots to throw a
    // stink bomb). This would be better than automatically throwing them for
    // the player." So no more auto-thrown stink (AssistSystem), and instead,
    // only when it is worth it, a target on the ground with a throw arc
    // (Stage3D.throwMark) and a STINK or FOAM tag over it. A tap throws it
    // there (Command.throwToward, landing on the spot). Never while the raid
    // marker is up; foam first, since it is about staying alive.

    private func updateThrowMark(with world: World) {
        var pick: (spot: Vec2, slot: Int, foam: Bool)?
        let now = CACurrentMediaTime()
        // Switched off (Dec 2026: "remove the stink bomb and foam bomb
        // assistance") - GameScene.throwAssist.
        if GameScene.throwAssist, Stage3D.shared.isActive, !matchDone, raidWall == nil,
           chestPanel.openChest == nil, !shopPanel.isOpen,
           now - throwTappedAt > 2.5,
           let player = world.localPlayer, player.isAlive {
            // The spot already shown stays where it is on the ground while it
            // is still a good one; only a new one is worked out afresh, and
            // it is pinned to the middle of its tile.
            if let held = throwSpot, now - throwSpotSince < 6,
               GameScene.stillWorth(held, for: player, in: world) {
                pick = held
            } else if let fresh = GameScene.foamSpot(for: player, in: world)
                        ?? GameScene.stinkSpot(for: player, in: world) {
                pick = (GridPoint(containing: fresh.spot).center, fresh.slot, fresh.foam)
                throwSpotSince = now
            }
        }
        throwSpot = pick
        guard let pick, let player = world.localPlayer,
              let view = Stage3D.shared.viewPoint(of: pick.spot, height: 1.5) else {
            if Stage3D.shared.isActive { Stage3D.shared.throwMark = nil }
            stinkTag.hide()
            foamTag.hide()
            return
        }
        Stage3D.shared.throwMark = (pick.spot, player.position, pick.foam)
        let tag = pick.foam ? foamTag : stinkTag
        (pick.foam ? stinkTag : foamTag).hide()
        tag.position = hud.convert(convertPoint(fromView: view), from: self)
        tag.show()
    }

    /// Whether stink and foam bombs get suggested spots. Off.
    private static let throwAssist = false

    private func fireThrow() {
        guard let mark = throwSpot, let player = world.localPlayer, player.isAlive,
              BombSystem.canThrow(player, from: mark.slot) else { return }
        queuedCommands.append(.throwToward(slot: mark.slot, mark.spot - player.position))
        throwTappedAt = CACurrentMediaTime()
        throwSpot = nil
        Stage3D.shared.throwMark = nil
        stinkTag.hide()
        foamTag.hide()
    }

    /// Whether a spot already on the ground is still worth throwing at: the
    /// can still in the bag, the spot in reach and in sight (and, for stink,
    /// not on top of you), and still a reason for it - somebody within the
    /// cloud's reach of a stink spot, or the same need for foam.
    private static func stillWorth(_ held: (spot: Vec2, slot: Int, foam: Bool), for player: Actor,
                                   in world: World) -> Bool {
        guard let stack = player.inventory.stack(at: held.slot),
              stack.type == (held.foam ? ItemType.foam : .stink),
              BombSystem.canThrow(player, from: held.slot) else { return false }
        let distance = (held.spot - player.position).length
        guard distance <= GameConfig.Assist.throwReach - 0.3,
              AIBrain.hasLineOfSight(from: player.position, to: held.spot, in: world) else { return false }
        if held.foam {
            return !world.foamAt(player.feet) && foamSpot(for: player, in: world) != nil
        }
        guard distance >= GameConfig.Assist.stinkFrom, !world.gasAt(held.spot) else { return false }
        return foesInReach(of: player, within: GameConfig.Assist.throwReach + 2, in: world).contains {
            ($0.position - held.spot).length <= GameConfig.Stink.radius
        }
    }

    /// Enemies you can see, and could throw at: alive, not hidden or fresh
    /// off a respawn, in reach and in plain sight.
    private static func foesInReach(of player: Actor, within reach: Double, in world: World) -> [Actor] {
        world.actors.keys.sorted(by: { $0.raw < $1.raw }).compactMap { id in
            guard let other = world.actors[id], other.isAlive, other.team != player.team,
                  !other.isHidden, other.invulnerability <= 0,
                  (other.position - player.position).length <= reach,
                  AIBrain.hasLineOfSight(from: player.position, to: other.position, in: world) else { return nil }
            return other
        }
    }

    /// Where foam is worth raising: you are hurt and under fire, or standing
    /// at an enemy flag with somebody watching - a cloud just ahead of you,
    /// toward the nearest threat, so you are inside it. Nil otherwise.
    private static func foamSpot(for player: Actor, in world: World) -> (spot: Vec2, slot: Int, foam: Bool)? {
        guard let slot = player.inventory.firstSlot(holding: .foam),
              BombSystem.canThrow(player, from: slot),
              !world.foamAt(player.feet) else { return nil }
        let foes = foesInReach(of: player, within: 10, in: world)
        guard let nearest = foes.min(by: { ($0.position - player.position).length < ($1.position - player.position).length })
        else { return nil }
        let hurt = Double(player.health) < Double(player.maxHealth) * 0.5
        let underFire = player.secondsSincePvP < 3
        let atTheirFlag = world.claims.contains { entry in
            entry.key != player.team && entry.value.contains(GridPoint(containing: player.feet))
                && world.hasFlag(entry.key)
                && (world.flagPosition(of: entry.key).map { ($0 - player.position).length < 3 } ?? false)
        }
        guard (hurt && underFire) || atTheirFlag else { return nil }
        let towards = (nearest.position - player.position).normalized()
        let spot = player.position + towards * 1.6
        guard AIBrain.hasLineOfSight(from: player.position, to: spot, in: world) else { return nil }
        return (spot, slot, true)
    }

    /// Where a stink bomb is worth throwing: on two or more enemies close
    /// together, or on one when you are already fighting or they are holding
    /// their own base - the middle of whoever it would catch, out of reach of
    /// yourself and not on gas already there. Nil otherwise.
    private static func stinkSpot(for player: Actor, in world: World) -> (spot: Vec2, slot: Int, foam: Bool)? {
        guard let slot = player.inventory.firstSlot(holding: .stink),
              BombSystem.canThrow(player, from: slot) else { return nil }
        let foes = foesInReach(of: player, within: GameConfig.Assist.throwReach - 0.5, in: world)
        guard !foes.isEmpty else { return nil }
        let catchRadius = GameConfig.Stink.radius * 0.7
        var best: (spot: Vec2, count: Int)?
        for foe in foes {
            let caught = foes.filter { ($0.position - foe.position).length <= catchRadius }
            let middle = caught.reduce(Vec2(x: 0, y: 0)) { $0 + $1.position } * (1 / Double(caught.count))
            guard (middle - player.position).length >= GameConfig.Assist.stinkFrom,
                  !world.gasAt(middle),
                  AIBrain.hasLineOfSight(from: player.position, to: middle, in: world) else { continue }
            if caught.count > (best?.count ?? 0) { best = (middle, caught.count) }
        }
        guard let best else { return nil }
        if best.count >= 2 { return (best.spot, slot, false) }
        let fighting = player.secondsSincePvP < 4
        let holdingBase = foes.contains { foe in
            world.claim(for: foe.team)?.contains(GridPoint(containing: foe.feet)) == true
                && (foe.position - best.spot).length <= catchRadius
        }
        return fighting || holdingBase ? (best.spot, slot, false) : nil
    }

    /// "chests should have a similar open banner as well": OPEN over your own
    /// chest in reach, while no panel is open. Replaces the arrow over it.
    private func updateChestTag(with world: World) {
        guard Stage3D.shared.isActive, !matchDone, !shopPanel.isOpen,
              chestPanel.openChest == nil,
              let player = world.localPlayer, player.isAlive,
              let chest = world.reachableChest(for: player), chest.owner == player.team,
              let view = Stage3D.shared.viewPoint(of: chest.position, height: 1.55) else {
            chestTag.hide()
            return
        }
        chestTag.position = hud.convert(convertPoint(fromView: view), from: self)
        chestTag.show()
    }

    private func fireRaid() {
        guard let wall = raidWall, let player = world.localPlayer, player.isAlive,
              let slot = BombSystem.loadedSlot(of: player),
              BombSystem.canThrow(player, from: slot) else { return }
        queuedCommands.append(.throwToward(slot: slot, wall.center - player.position))
        raidTappedAt = CACurrentMediaTime()
        raidWall = nil
        Stage3D.shared.raidMark = nil
        raidTag.hide()
    }

    /// The enemy wall square a bomb in your bag would open from here - in
    /// throwing range, the first solid thing on the way, and the wall of a
    /// base that can be raided and is not already open. The nearest of them;
    /// nil if none, or no bomb, or bombs are not allowed yet.
    private static func raidWall(for player: Actor, in world: World) -> GridPoint? {
        guard player.isAlive, world.bombsAllowed,
              let slot = BombSystem.loadedSlot(of: player),
              BombSystem.canThrow(player, from: slot) else { return nil }
        let reach = GameConfig.Bomb.throwRange - 0.4
        let here = GridPoint(containing: player.position)
        let r = Int(reach.rounded(.up))
        var best: GridPoint?
        var shortest = Double.greatestFiniteMagnitude
        for dr in -r...r {
            for dc in -r...r {
                let tile = GridPoint(col: here.col + dc, row: here.row + dr)
                guard world.map.contains(tile),
                      let owner = world.map[tile].blockOwner, owner != player.team,
                      world.sparesLocal || world.raidable(owner), !world.baseIsBreached(owner) else { continue }
                let distance = (tile.center - player.position).length
                guard distance <= reach, distance < shortest,
                      firstSolid(from: player.position, to: tile, isWallOf: owner, in: world) else { continue }
                shortest = distance
                best = tile
            }
        }
        return best
    }

    /// Whether a bomb thrown from here at that square would meet that team's
    /// wall first - not a tree, a crate or somebody else's wall on the way.
    private static func firstSolid(from start: Vec2, to tile: GridPoint, isWallOf owner: TeamID,
                                   in world: World) -> Bool {
        let towards = tile.center - start
        let heading = towards.normalized()
        guard heading.length > 0 else { return false }
        var travelled = GameConfig.Bomb.launchOffset
        while travelled <= towards.length + 0.5 {
            let at = GridPoint(containing: start + heading * travelled)
            guard world.map.contains(at) else { return false }
            if let wallOwner = world.map[at].blockOwner { return wallOwner == owner }
            if world.map.isOccupied(at) || world.treeTiles.contains(at) { return false }
            travelled += 0.2
        }
        return false
    }

    /// Whether your aim is within about twenty degrees of them.
    private static func aiming(_ player: Actor, at foe: Actor) -> Bool {
        let heading = player.aim.normalized()
        let towards = (foe.position - player.position).normalized()
        guard heading.length > 0, towards.length > 0 else { return false }
        return heading.x * towards.x + heading.y * towards.y >= 0.94
    }

    private static func aimingAtEnemyWall(_ player: Actor, in world: World) -> Bool {
        enemyWallOwner(aimedAtBy: player, in: world) != nil
    }

    /// Whose wall your aim is on, if an enemy's and in throwing range.
    private static func enemyWallOwner(aimedAtBy player: Actor, in world: World) -> TeamID? {
        let heading = player.aim.normalized()
        guard heading.length > 0 else { return nil }

        let start = player.position + heading * GameConfig.Bomb.launchOffset
        let step = 0.2
        var travelled = 0.0

        while travelled <= GameConfig.Bomb.throwRange {
            let point = start + heading * travelled
            let tile = GridPoint(containing: point)

            if let owner = world.map[tile].blockOwner {
                return owner != player.team ? owner : nil
            }
            if world.map.isOccupied(tile) || world.treeTiles.contains(tile) {
                return nil
            }
            travelled += step
        }
        return nil
    }

    /// What the button is showing, held so a press does what it showed.
    private var shownQuickAction: QuickAction = .none

    /// Puts the right one of the two buttons up, or neither.
    ///
    /// Not swapped while a finger is on either - the thumb gets what it pressed.
    private func updateQuickButton(with world: World) {
        let wanted: QuickAction
        if matchDone || chestPanel.openChest != nil || shopPanel.isOpen {
            wanted = .none
        } else if !openButton.isHidden, healTouch == nil, throwTouch == nil {
            // At your chest: its button has this spot.
            wanted = .none
        } else if healTouch != nil || throwTouch != nil {
            wanted = shownQuickAction
        } else if let player = world.localPlayer {
            wanted = quickAction(for: player, in: world)
        } else {
            wanted = .none
        }
        shownQuickAction = wanted

        switch wanted {
        case .throwBomb(let slot, let onTarget):
            if let stack = world.localPlayer?.inventory.stack(at: slot),
               throwGlyph != stack.type {
                throwGlyph = stack.type
                throwButton.setGlyph(ItemArt.texture(for: stack.type))
            }
            throwButton.setHighlighted(onTarget)
            throwButton.isHidden = false

        case .heal(let slot, let recommended):
            if let stack = world.localPlayer?.inventory.stack(at: slot) {
                healButton.show(stack.type, recommended: recommended)
            }
            healButton.isHidden = false

        case .none:
            break
        }

        if case .throwBomb = wanted {} else if !throwButton.isHidden {
            throwButton.isHidden = true
            throwButton.end()
            throwGlyph = nil
        }

        if case .heal = wanted {} else if !healButton.isHidden {
            healButton.isHidden = true
            healButton.end()
        }
    }

    // GONE WITH THE OLD VERSION OF THAT BUTTON: the two helpers that used to put a
    // heal in your hand for you - one on being hit, one on picking one up.
    //
    // Both were scaffolding for a control that served everything. "Arming" meant
    // selecting a slot so the corner button would show a bandage, and it was worth
    // doing precisely because the connection between the bar and that button was
    // invisible: the game had to make the choice for you because the interface
    // could not explain it. A tap that heals needs no arming, and there is nothing
    // left for the game to guess - the button above shows the one thing it throws.

    /// Trying to shoot with empty hands: what to do about it, a few times and
    /// then never again this match (Dec 2026).
    private func sayNoBlaster() {
        guard let me = world.localPlayer, me.isAlive, !world.isArmed(me), tutorial == nil,
              noBlasterSaid < 3, lastUpdateTime >= noBlasterNext else { return }
        noBlasterSaid += 1
        noBlasterNext = lastUpdateTime + 6
        hint.show("OPEN A CRATE TO FIND A BLASTER", seconds: 2)
    }

    /// Input becomes a Command. Later, AI brains and network packets produce their
    /// Commands exactly the same way, and the world cannot tell them apart.
    private func gatherCommands() -> [ActorID: [Command]] {
        // In 3D the sticks mean the direction on screen - see Stage3D.groundDirection.
        let stage = Stage3D.shared
        var commands: [Command] = [.move(stage.groundDirection(moveStick.direction))]

        // Any deflection of the aim stick is both an aim and a trigger pull.
        // WeaponSystem owns the fire rate, so holding it over cannot shoot faster
        // than the blaster allows.
        if aimStick.direction.length > 0.01 {
            commands.append(.shoot(stage.groundDirection(aimStick.direction)))
            sayNoBlaster()
        }
        commands.append(contentsOf: queuedCommands)
        queuedCommands.removeAll()
        return [world.localPlayerID: commands]
    }
}

#if os(iOS) || os(tvOS)
extension GameScene {

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        // The victory dance: nothing to press until the results are up.
        if world != nil, victoryAt != nil, results.isHidden {
            // A tap skips the replay.
            if replayClip != nil { skipReplay() }
            return
        }

        // The countdown: nothing to press until GO.
        if world != nil, !matchLive, victoryAt == nil { return }

        // Once the whistle has gone there are two things left to press.
        if world != nil, matchDone {
            for touch in touches {
                let point = touch.location(in: results)

                // Play again first: it is the bigger target and the common answer,
                // and asking about it first means an overlap can only ever resolve
                // towards another match rather than out of the game.
                // The same sounds as the menu's Play button and the pause menu's
                // Quit, so going again and leaving sound the way they do there.
                if results.isPlayAgain(atLocalPoint: point) {
                    SoundPlayer.shared.play(.play)
                    results.pressPlayAgain { [weak self] in self?.restart() }
                    return
                }

                if results.isMenu(atLocalPoint: point) {
                    SoundPlayer.shared.play(.exit)
                    results.pressMenu { [weak self] in self?.openMenu() }
                    return
                }
            }
            return
        }

        // Paused, only the pause menu answers.
        if matchPaused {
            for touch in touches {
                let point = touch.location(in: pauseMenu)
                if pauseMenu.isResume(atLocalPoint: point) {
                    SoundPlayer.shared.play(.select)
                    pauseMenu.pressResume { [weak self] in self?.resumeMatch() }
                    return
                }
                if pauseMenu.isQuit(atLocalPoint: point) {
                    SoundPlayer.shared.play(.exit)
                    pauseMenu.pressQuit { [weak self] in self?.openMenu() }
                    return
                }
                // Anywhere off the card carries on, like Resume.
                if pauseMenu.isOffCard(atLocalPoint: point) {
                    SoundPlayer.shared.play(.select)
                    pauseMenu.dismiss { resumeMatch() }
                    return
                }
            }
            return
        }

        for touch in touches {
            // The pause button first: it is small, it sits up by the timer away
            // from everything else, and a tap on it should never also do something.
            if pauseButton.contains(localPoint: touch.location(in: pauseButton)) {
                pauseButton.press()
                SoundPlayer.shared.play(.select)
                pauseMatch()
                return
            }

            // BEFORE the move stick, which otherwise swallows it: the prompt sits
            // under the health panel, and on a small phone the stick's grab circle
            // reaches that far up the left-hand side. Same trade the item button
            // makes against the aim stick - a small target that is only there for a
            // few seconds beats a large forgiving one that is always there, and the
            // stick loses nothing it needs.
            // The base upgrade tag, ahead of the sticks: it sits on the map
            // beside you, which can be inside a stick's grab circle.
            if baseUpgrade.isPressed(atLocalPoint: touch.location(in: baseUpgrade)) {
                guard let player = world.localPlayer,
                      ShopSystem.canUpgradeBase(actor: player, in: world) else {
                    baseUpgrade.refuse()
                    SoundPlayer.shared.play(.error)
                    Haptics.shared.play(.error)
                    continue
                }
                queuedCommands.append(.upgradeBase)
                baseUpgrade.arm()
                continue
            }

            if quickBuy.isPressed(atLocalPoint: touch.location(in: quickBuy)),
               let type = quickBuy.offer {
                guard let player = world.localPlayer,
                      ShopSystem.canBuy(type, actor: player, in: world) else {
                    // Cannot afford it, or nowhere to put it. Say so and leave the
                    // offer up: both of those can change in a few seconds.
                    quickBuy.refuse()
                    SoundPlayer.shared.play(.error)
                    Haptics.shared.play(.error)
                    continue
                }

                // Sent, not spent. The prompt waits for the purchase to come back
                // as an event before it celebrates - it used to vanish on the tap,
                // which meant the one moment worth showing happened to a node that
                // was already fading out.
                queuedCommands.append(.buyItem(type))
                quickBuy.arm()
                continue
            }

            // Order matters. The two sticks get first refusal, then the hotbar and
            // the contextual button, and only what is left over counts as a tap on
            // the map - otherwise healing or opening would also try to lay a block.
            if moveTouch == nil, !moveStick.isHidden,
               moveStick.begin(atLocalPoint: touch.location(in: moveStick)) {
                moveTouch = touch
                continue
            }

            // With a chest open, every touch belongs to the panel.
            if chestPanel.openChest != nil {
                handleChestTouch(touch)
                continue
            }

            // Same for the shop. A finger on the cards waits to see whether it is
            // a tap or a swipe to the other page; the way out, the tabs and the
            // background answer straight away, as before.
            if shopPanel.isOpen {
                let point = touch.location(in: shopPanel)
                if shopTouch == nil,
                   shopPanel.contains(localPoint: point),
                   !shopPanel.isBackButton(atLocalPoint: point),
                   shopPanel.tab(atLocalPoint: point) == nil {
                    shopTouch = touch
                    shopTouchStart = point
                    shopSwiping = false
                } else {
                    handleShopTouch(touch)
                }
                continue
            }

            if !shopButton.isHidden,
               shopButton.begin(atLocalPoint: touch.location(in: shopButton)) {
                shopButton.end()
                shopPanel.open()
                SoundPlayer.shared.play(.select)
                continue
            }

            // BEFORE the aim stick, and that ordering is load-bearing. The small
            // button sits inside the stick's 120pt grab circle, so offering the
            // stick first would swallow every press aimed at it. Small precise
            // targets beat large forgiving ones; the stick loses nothing it needs.
            // The heal button, ahead of the stick for the same reason.
            if healTouch == nil, !healButton.isHidden,
               healButton.begin(atLocalPoint: touch.location(in: healButton)) {
                healTouch = touch

                // On PRESS, like the throw: a heal that waits for the finger to
                // lift is a heal a fraction late.
                if case .heal(let slot, _) = shownQuickAction,
                   let player = world.localPlayer, player.canUse(slot: slot) {
                    queuedCommands.append(.useItem(slot: slot))
                    hotbar.acknowledge(slot)
                } else {
                    healButton.refuse()
                    SoundPlayer.shared.play(.error)
                    Haptics.shared.play(.error)
                }
                continue
            }

            if throwTouch == nil, !throwButton.isHidden,
               throwButton.begin(atLocalPoint: touch.location(in: throwButton)) {
                throwTouch = touch

                // A one-shot action, so it fires on PRESS, along the aim you are
                // holding. Next to a chest or crate the corner offers that instead
                // of the stick, and the throw goes along your last aim.
                if case .throwBomb(let slot, _) = shownQuickAction {
                    queuedCommands.append(.useItem(slot: slot))
                    hotbar.acknowledge(slot)
                }
                continue
            }

            // The raid tag: a tap on it throws the bomb at the wall it hangs
            // over (Dec 2026) - before the sticks, which it may sit above.
            if raidTag.showing,
               raidTag.calculateAccumulatedFrame().insetBy(dx: -12, dy: -12).contains(touch.location(in: hud)) {
                fireRaid()
                continue
            }
            if let tag = placeTag, tag.showing,
               tag.calculateAccumulatedFrame().insetBy(dx: -12, dy: -12).contains(touch.location(in: hud)) {
                firePlace()
                continue
            }
            if (stinkTag.showing && stinkTag.calculateAccumulatedFrame().insetBy(dx: -12, dy: -12).contains(touch.location(in: hud)))
                || (foamTag.showing && foamTag.calculateAccumulatedFrame().insetBy(dx: -12, dy: -12).contains(touch.location(in: hud))) {
                fireThrow()
                continue
            }
            if shopTag.showing,
               shopTag.calculateAccumulatedFrame().insetBy(dx: -12, dy: -12).contains(touch.location(in: hud)) {
                openKioskShop()
                continue
            }
            if chestTag.showing,
               chestTag.calculateAccumulatedFrame().insetBy(dx: -12, dy: -12).contains(touch.location(in: hud)),
               let player = world.localPlayer, let chest = world.reachableChest(for: player),
               chest.owner == player.team {
                openOwnChest(chest.id)
                continue
            }

            // Your chest's button sits where the heal button does, inside the aim
            // stick's grab circle, so it is offered the touch first, like the heal.
            if openTouch == nil, !openButton.isHidden,
               openButton.begin(atLocalPoint: touch.location(in: openButton)) {
                openTouch = touch

                // A one-shot action, so it fires on press. Opening a chest is the
                // odd one out: it raises no Command at all, because looking into a
                // chest changes nothing about the world - only what this screen is
                // showing. Only moving something in or out is an intent.
                switch cornerAction {
                case .lootbox:
                    queuedCommands.append(.openLootbox)
                case .chest(let id):
                    openOwnChest(id)
                case .aim:
                    break
                }
                continue
            }

            if aimTouch == nil, !aimStick.isHidden,
               aimStick.begin(atLocalPoint: touch.location(in: aimStick)) {
                aimTouch = touch
                continue
            }


            // Note the hotbar no longer acts on PRESS. It cannot: a hold means drop
            // it, and acting on press would use the item first and then drop it.
            // Both targets now decide what they meant on release.
            if let slot = hotbar.slotIndex(atLocalPoint: touch.location(in: hotbar)) {
                beginPress(touch, target: .hotbar(slot: slot))
                continue
            }

            // Something out of the bag wants a tile, so a finger on the map is
            // aiming it rather than tapping. It places on release, and only if the
            // outline is green - which is why it can be dragged around first.
            //
            // One finger owns the aim, like every other control on this screen, and
            // any others are swallowed rather than passed on. Taking a second one
            // would orphan the first, whose release would then go nowhere; letting
            // it through to the map would arm a HOLD, and a second thumb quietly
            // demolishing a wall while you line up a machine is not a gesture
            // anybody would go looking for.
            if placingType != nil {
                if placingTouch == nil {
                    placingTouch = touch
                    aimPlacement(at: mapLocation(of: touch))
                }
                continue
            }

            beginPress(touch, target: .map)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        // Sideways across the shop's cards: the page follows the finger.
        if let active = shopTouch, touches.contains(active), shopPanel.isOpen {
            let now = active.location(in: shopPanel)
            let dx = now.x - shopTouchStart.x
            let dy = now.y - shopTouchStart.y
            if !shopSwiping, abs(dx) > 14, abs(dx) > abs(dy) { shopSwiping = true }
            if shopSwiping { shopPanel.drag(by: dx) }
        }

        // A hidden stick is not being driven, whatever the finger is doing.
        if let active = moveTouch, touches.contains(active), !moveStick.isHidden {
            moveStick.update(toLocalPoint: active.location(in: moveStick))
        }

        if let active = aimTouch, touches.contains(active) {
            aimStick.update(toLocalPoint: active.location(in: aimStick))
        }

        if let active = placingTouch, touches.contains(active) {
            aimPlacement(at: mapLocation(of: active))
        }

        if let active = carryTouch, touches.contains(active) {
            aimCarry(at: mapLocation(of: active))
        }

        // A finger that wanders was neither a tap nor a hold. On the map it is now
        // a third thing - a run of wall - and everywhere else it is still nothing.
        if let press = pending, touches.contains(press.touch) {
            let moved = press.touch.location(in: cameraController.node) - press.screenOrigin
            if hypot(moved.x, moved.y) > tapSlop {
                // Dragging in your base while the placing assistant shows its
                // ghost moves the ghost, straight away - no hold, and from
                // anywhere in the base, not only on it (Dec 2026: "it wont let
                // you move it from the position it tells you to put it ... it
                // should always let you choose where to put it").
                if case .map = press.target, !press.fired, Bodies.solid,
                   pickUpDefence(press, anywhere: true) {
                    cancelPress()
                    aimCarry(at: mapLocation(of: press.touch))
                    return
                }
                if case .map = press.target, !press.fired { beginPainting(from: press) }
                // Moving off a hotbar slot: watched for a quick swipe up, which
                // throws the item away (3D, Dec 2026).
                if case .hotbar(let slot) = press.target, !press.fired, !holdSells {
                    swipe = (press.touch, slot, press.screenOrigin, press.beganAt)
                }
                cancelPress()
            }
        }

        if let watched = swipe, touches.contains(watched.touch) { trackSwipe(lifted: false) }

        // Deliberately after the block above, so the tile the finger STARTED on and
        // the tile it has reached are both laid on the frame the drag is recognised.
        // Beginning a run and then waiting for the next touch event to lay anything
        // reads as the wall lagging a tile behind the finger.
        if let active = paintTouch, touches.contains(active) {
            paint(at: mapLocation(of: active))
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        releaseControls(matching: touches)

        // The shop finger lifting: a swipe turns the page or springs back, and
        // anything else was a tap, acted on now.
        if let active = shopTouch, touches.contains(active) {
            shopTouch = nil
            if shopSwiping {
                shopSwiping = false
                let dx = active.location(in: shopPanel).x - shopTouchStart.x
                if shopPanel.endDrag(by: dx) != nil { SoundPlayer.shared.play(.tap) }
            } else if shopPanel.isOpen {
                handleShopTouch(active)
            }
        }

        if let active = placingTouch, touches.contains(active) {
            placingTouch = nil
            commitPlacement()
        }

        if let active = carryTouch, touches.contains(active) { dropCarry(commit: true) }

        if let watched = swipe, touches.contains(watched.touch) {
            trackSwipe(lifted: true)
            swipe = nil
        }

        guard let press = pending, touches.contains(press.touch) else { return }

        // A hold that already fired has had its turn. Letting the release act too
        // would delete a wall and then try to build one back on the same spot.
        if !press.fired {
            switch press.target {
            case .map:
                tapMap(at: mapLocation(of: press.touch))
            case .hotbar(let slot):
                tapHotbar(slot)
            }
        }

        cancelPress()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        releaseControls(matching: touches)

        if let active = carryTouch, touches.contains(active) { dropCarry(commit: false) }

        if let watched = swipe, touches.contains(watched.touch) { swipe = nil }

        // A cancelled shop finger buys nothing; a half swipe springs back.
        if let active = shopTouch, touches.contains(active) {
            shopTouch = nil
            if shopSwiping { shopPanel.endDrag(by: 0) }
            shopSwiping = false
        }

        // A cancelled placing finger leaves the outline where it was and places
        // nothing. The item is still picked out, so it can be aimed again - a call
        // arriving mid-gesture should not cost you a machine, and it should not
        // spend one either. Note this is NOT done in releaseControls: that runs
        // first on release too, and clearing the finger there would unset it before
        // the release could act on it.
        if let active = placingTouch, touches.contains(active) {
            placingTouch = nil
        }

        if let press = pending, touches.contains(press.touch) {
            cancelPress()
        }
    }

    // MARK: - Tap or hold

    private func beginPress(_ touch: UITouch, target: PendingPress.Target) {
        guard pending == nil else { return }

        pending = PendingPress(touch: touch,
                               screenOrigin: touch.location(in: cameraController.node),
                               worldOrigin: mapLocation(of: touch),
                               // UITouch timestamps share the frame clock's base,
                               // so this is directly comparable in resolveHold.
                               beganAt: touch.timestamp,
                               target: target)

        if case .hotbar(let slot) = target {
            let price = world.localPlayer?.inventory.stack(at: slot).map {
                ShopSystem.sellPrice(of: $0.type)
            }
            hotbar.beginHold(slot, duration: GameScene.sellHoldDuration,
                             price: holdSells ? price : nil)
        }

        if case .map = target { beginPrising(at: mapLocation(of: touch)) }
    }

    /// Starts a wall working loose under a finger, when that is what the finger is
    /// actually on.
    ///
    /// Asked of BuildSystem.canRemove rather than answered here, which is the same
    /// rule the placement preview follows: the moment this file starts deciding for
    /// itself which walls can come up, it can promise one that the simulation then
    /// refuses. A hold on grass, on somebody else's wall, or from outside your own
    /// claim shows nothing and does nothing, and those are the same sentence.
    private func beginPrising(at pointInWorld: CGPoint) {
        guard GameScene.manualBuilding, let player = world.localPlayer, player.isAlive else { return }

        let tile = GridGeometry.gridPoint(for: pointInWorld)
        guard BuildSystem.canRemove(at: tile, by: player, in: world) else { return }

        blockRenderer.prise(at: tile, duration: GameScene.holdDuration)
    }

    private func cancelPress() {
        if let press = pending, case .hotbar = press.target { hotbar.endHold() }

        // Covers every way a hold can end without firing - lifted early, dragged
        // off into a run of wall, or interrupted by a call arriving. All three
        // reach here, which is why the wall is put back here rather than in three
        // places that each have to remember.
        blockRenderer.release()
        pending = nil
    }

    /// What a long press on a hotbar slot does.
    ///
    /// Both answers are built and only one is wired up, which is deliberate. This
    /// gesture used to throw the item on the floor, and dropping is still the
    /// honest reading of it - you can pick the thing back up, you can hand it to
    /// somebody, and nothing about it is irreversible. Selling is the more USEFUL
    /// reading: what a full bag is actually full of is junk, and a bandage on the
    /// grass helps nobody while three tokens do.
    ///
    /// Which of those feels better is not a question anybody can answer by
    /// thinking about it, so the drop path stays exactly where it is - Command,
    /// LootSystem and all - and this one line decides which of them a hold means.
    /// In 3D a hold drops the item (Dec 2026: Heath, "Instead of selling
    /// items, i want the player to just drop the items"). Selling at a kiosk
    /// with the same hold was tried and removed ("remove selling").
    private var holdSells: Bool { !Bodies.solid }

    /// The shop is the token kiosks on the map in 3D (Dec 2026): no shop
    /// button, no quick-buy offer, and no selling - see Stage3D.syncKiosks.
    private var kioskShop: Bool { Bodies.solid }

    /// Opens the shop from a kiosk in reach.
    private func openKioskShop() {
        guard !shopPanel.isOpen else { return }
        shopPanel.open()
        SoundPlayer.shared.play(.select)
    }

    /// Turns a finger that has stayed put into the second meaning of that gesture:
    /// take your own wall back down, or turn the item into tokens.
    private func resolveHold(at now: TimeInterval) {
        guard var press = pending,
              !press.fired,
              now - press.beganAt >= GameScene.holdDuration(for: press.target) else { return }

        press.fired = true
        pending = press

        switch press.target {
        case .map:
            if Bodies.solid, pickUpDefence(press) { break }
            // Walls are not taken down by hand since Nov 2026 - see manualBuilding.
            guard GameScene.manualBuilding else { break }
            let tile = GridGeometry.gridPoint(for: press.worldOrigin)
            queuedCommands.append(.removeBlock(tile))

            // Let go WITHOUT putting it back, but only when it is actually about to
            // go. The wall is gone next frame and BlockRenderer will crumble it, so
            // springing it back to full size first would put a bounce in the middle
            // of it coming apart.
            //
            // The check matters, and leaving it out was a bug for about a minute: a
            // hold that BuildSystem then refuses - you wandered out of your own
            // claim while the finger was down - would have left the wall squeezed
            // to four fifths and tilted, for the rest of the match, with nothing
            // left tracking it to put it right. Asked with the same predicate the
            // simulation is about to use on the same state, so the two cannot
            // disagree.
            let coming = world.localPlayer.map {
                BuildSystem.canRemove(at: tile, by: $0, in: world)
            } ?? false

            blockRenderer.release(settling: !coming)
        case .hotbar(let slot):
            if !holdSells { flyFromSlot(slot) }
            queuedCommands.append(holdSells ? .sellItem(slot: slot)
                                                      : .dropItem(slot: slot))
            hotbar.endHold()

            // Somebody who has done it once knows how to do it - this match, and
            // every match after it.
            hasUsedHold = true
            if holdSells { Prefs.taughtSelling = true } else { Prefs.taughtDropping = true }
            hint.hide()
        }
    }

    // MARK: - Slow frames (Dec 2026)
    //
    // Heath: "there are sometimes lag spikes still". In a debug build, a frame
    // that takes more than 22 ms of the game's own time is written to Xcode's
    // console with where it went - the simulation (and how many steps), and
    // the three slowest parts of the 3D sync - at most twice a second. Time
    // SceneKit spends drawing is not in it - see reportLateFrame.

    private func reportSlowFrame(since started: CFTimeInterval) {
        #if DEBUG
        let now = CACurrentMediaTime()
        let total = (now - started) * 1000
        probeOwn = total
        defer {
            probeSim = 0
            probeSteps = 0
        }
        guard total > 22, matchLive, !matchDone, now - probeLastReport > 0.5 else { return }
        probeLastReport = now
        let parts = Stage3D.shared.isActive
            ? Stage3D.shared.lastSyncTimes.sorted { $0.1 > $1.1 }.prefix(3)
                .map { "\($0.0) \(String(format: "%.1f", $0.1))" }.joined(separator: ", ")
            : "-"
        print("[perf] slow frame \(String(format: "%.1f", total)) ms: sim \(String(format: "%.1f", probeSim)) ms "
                 + "(\(probeSteps) steps), 3D \(parts)")
        #endif
    }

    /// A frame that came late although the game's own code was quick: the time
    /// went on drawing, or the phone was busy (Dec 2026).
    private func reportLateFrame() {
        #if DEBUG
        let now = CACurrentMediaTime()
        guard frameDelta > 0.028, probeOwn < 14, matchLive, !matchDone, now - probeLastReport > 0.5 else { return }
        probeLastReport = now
        print("[perf] late frame \(String(format: "%.0f", frameDelta * 1000)) ms: "
                 + "game code only \(String(format: "%.1f", probeOwn)) ms, the rest was drawing")
        #endif
    }

    // MARK: - Dropping (3D, Dec 2026)
    //
    // Heath: "it should be more quick like a swipe", then "the drop button
    // can just go entirely, but keep the swiping. Make it so you can hold down
    // as well". So a quick swipe up off any slot throws the whole stack out
    // the way you swiped, a step or so - nothing follows your finger - and
    // holding a slot drops it where you stand. No hint on screen for either.

    /// Whether the finger that left a slot is a swipe up - quick, mostly
    /// upward, and far enough - and if it is, throws the item. A slow drag is
    /// nothing at all.
    private func trackSwipe(lifted: Bool) {
        guard let watched = swipe else { return }
        let now = watched.touch.location(in: cameraController.node)
        let moved = CGVector(dx: now.x - watched.origin.x, dy: now.y - watched.origin.y)
        let length = hypot(moved.dx, moved.dy)
        guard watched.touch.timestamp - watched.began < 0.45 else {
            swipe = nil
            return
        }
        let upward = moved.dy > 0 && moved.dy >= abs(moved.dx) * 0.5
        guard upward, length >= (lifted ? 26 : 44) else { return }
        swipe = nil
        throwFromBar(watched.slot, along: moved)
    }

    private func throwFromBar(_ slot: Int, along moved: CGVector) {
        guard let player = world.localPlayer, player.isAlive,
              let stack = player.inventory.stack(at: slot) else { return }
        let toward = Stage3D.shared.groundDirection(Vec2(x: Double(moved.dx), y: Double(moved.dy)))
        _ = stack
        flyFromSlot(slot)
        queuedCommands.append(.dropItem(slot: slot, toward: toward))
        hotbar.acknowledge(slot)
        if selectedSlot == slot { selectedSlot = nil }
        SoundPlayer.shared.play(.tap)
        hasUsedHold = true
        Prefs.taughtDropping = true
        hint.hide()
    }

    /// A drop, seen leaving the bar (Dec 2026: "better animations for
    /// dropping to make it more obvious its coming from the inventory"): the
    /// picture lifts out of its slot, arcs up and over to you, shrinking, and
    /// the item leaves your hands as it arrives - see Stage3D.expectDrop.
    private func flyFromSlot(_ slot: Int) {
        guard let player = world.localPlayer, player.isAlive,
              let stack = player.inventory.stack(at: slot) else { return }
        Stage3D.shared.expectDrop()
        let texture = ItemArt.texture(for: stack.type)
        let ghost = SKSpriteNode(texture: texture)
        ghost.size = ItemArt.size(of: texture, fittingInto: 50)
        ghost.zPosition = 1200
        let start = hud.convert(hotbar.slotCentre(slot), from: hotbar)
        ghost.position = start
        hud.addChild(ghost)
        let you = hudPoint(fromMap: GridGeometry.point(for: player.position), lift: 0.8)
        let lift = CGPoint(x: start.x, y: start.y + 18)
        let path = CGMutablePath()
        path.move(to: lift)
        path.addQuadCurve(to: you, control: CGPoint(x: (lift.x + you.x) / 2,
                                                    y: max(lift.y, you.y) + 70))
        // Quicker (Dec 2026: "a bit faster"): 0.07 + 0.22 -> 0.05 + 0.15.
        let arc = SKAction.follow(path, asOffset: false, orientToPath: false, duration: 0.15)
        arc.timingMode = .easeIn
        ghost.run(.sequence([
            .group([.move(to: lift, duration: 0.05), .scale(to: 1.15, duration: 0.05)]),
            .group([arc, .scale(to: 0.4, duration: 0.15),
                    .sequence([.wait(forDuration: 0.1), .fadeOut(withDuration: 0.05)])]),
            .removeFromParent()
        ]))
        hotbar.acknowledge(slot)
    }

    // MARK: - Carrying a defence (3D only, Dec 2026)
    //
    // Heath: "the player can move base defenses around by holding down
    // defenses and moving them". Hold one of your own turrets or traps, drag,
    // let go. Green under it where it can go, red where it can't.

    /// The placing assistant's item, put with its middle on `point`.
    private static func centred(_ type: ItemType, on point: Vec2) -> GridPoint? {
        guard let size = PlacementSystem.footprint(of: type) else { return nil }
        return GridPoint(col: Int(floor(point.x - Double(size.width) / 2 + 0.5)),
                         row: Int(floor(point.y - Double(size.height) / 2 + 0.5)))
    }

    /// `anywhere`: a drag that started anywhere in your own base takes the
    /// assistant's ghost with it, its middle under the finger.
    private func pickUpDefence(_ press: PendingPress, anywhere: Bool = false) -> Bool {
        guard carry == nil, placingType == nil, !matchDone,
              chestPanel.openChest == nil, !shopPanel.isOpen,
              let player = world.localPlayer, player.isAlive else { return false }
        let grab = GridGeometry.position(for: press.worldOrigin)
        // The placing assistant's green ghost can be held and moved too, before
        // it is put down (Dec 2026: "the base defence / trap assistant should
        // let you move the trap around before placing too"). Let go and it
        // stays where you left it; a tap puts it down.
        if let place = placeSuggestion, let size = PlacementSystem.footprint(of: place.type) {
            let box = Box(lower: Vec2(x: Double(place.origin.col), y: Double(place.origin.row)),
                          upper: Vec2(x: Double(place.origin.col + size.width), y: Double(place.origin.row + size.height)))
            if box.expanded(by: 0.4).contains(grab) || Stage3D.shared.covers(box, height: 1.6, touched: grab, slop: 20) {
                carry = (type: place.type, from: place.origin, grab: grab, to: place.origin, dropped: nil)
                carryFresh = true
                carryTouch = press.touch
                SoundPlayer.shared.play(.tap)
                return true
            }
            if anywhere,
               world.claim(for: player.team)?.contains(GridPoint(containing: grab)) == true,
               defence(near: press.worldOrigin, of: player.team) == nil,
               let origin = GameScene.centred(place.type, on: grab) {
                carry = (type: place.type, from: origin, grab: grab, to: origin, dropped: nil)
                carryFresh = true
                carryTouch = press.touch
                return true
            }
        }
        if anywhere { return false }
        guard let held = defence(near: press.worldOrigin, of: player.team) else { return false }
        carry = (type: held.type, from: held.from, grab: grab, to: held.from, dropped: nil)
        carryFresh = false
        carryTouch = press.touch
        SoundPlayer.shared.play(.tap)
        return true
    }

    /// Your own turret or trap under (or just beside) a finger. Turrets stand
    /// tall, so their height on screen counts as well - see Stage3D.covers.
    private func defence(near pointInWorld: CGPoint, of team: TeamID) -> (type: ItemType, from: GridPoint)? {
        let touched = GridGeometry.position(for: pointInWorld)
        var best: (type: ItemType, from: GridPoint, d: Double)?
        for turret in world.turrets.values where turret.owner == team {
            let d = (turret.centre - touched).length
            guard d < 1.4 || Stage3D.shared.covers(turret.hitbox, height: 1.1, touched: touched) else { continue }
            if d < (best?.d ?? .infinity) { best = (.turret, turret.origin, d) }
        }
        for trap in world.spikes.values where trap.owner == team {
            let d = (trap.centre - touched).length
            if d < 1.3, d < (best?.d ?? .infinity) { best = (trap.sticky ? .sticky : .spikes, trap.tile, d) }
        }
        // Your kiosk too (Dec 2026: "Base kiosks should be moveable").
        for machine in world.arcades.values where machine.owner == team {
            let d = (machine.centre - touched).length
            guard d < 1.6 || Stage3D.shared.covers(machine.hitbox, height: 2.2, touched: touched) else { continue }
            if d < (best?.d ?? .infinity) { best = (.arcade(machine.kind), machine.origin, d) }
        }
        return best.map { (type: $0.type, from: $0.from) }
    }

    private func aimCarry(at pointInWorld: CGPoint) {
        guard var held = carry, held.dropped == nil else { return }
        let p = GridGeometry.position(for: pointInWorld)
        let to = GridPoint(col: held.from.col + Int((p.x - held.grab.x).rounded()),
                           row: held.from.row + Int((p.y - held.grab.y).rounded()))
        guard to != held.to else { return }
        held.to = to
        carry = held
    }

    private func dropCarry(commit: Bool) {
        carryTouch = nil
        guard var held = carry else { return }
        if carryFresh {
            // The assistant's ghost: left where it was let go, if it fits
            // there - put down later with a tap.
            carryFresh = false
            carry = nil
            if commit, let player = world.localPlayer,
               PlacementSystem.canPlace(held.type, at: held.to, by: player, in: world) {
                placeSuggestion = (held.type, held.to)
            }
            return
        }
        guard commit, held.to != held.from, !matchDone,
              let player = world.localPlayer,
              PlacementSystem.canMove(from: held.from, to: held.to, by: player, in: world) else {
            carry = nil
            return
        }
        queuedCommands.append(.moveDefense(held.from, held.to))
        held.dropped = 0
        carry = held
        SoundPlayer.shared.play(.tap)
    }

    private func releaseControls(matching touches: Set<UITouch>) {
        if let active = moveTouch, touches.contains(active) {
            moveStick.end()
            moveTouch = nil
        }

        if let active = aimTouch, touches.contains(active) {
            // Letting go stops the firing, but Actor.aim keeps its last value, so
            // the character stays pointed where it was rather than snapping round.
            aimStick.end()
            aimTouch = nil
        }

        if let active = throwTouch, touches.contains(active) {
            throwButton.end()
            throwTouch = nil
        }

        if let active = healTouch, touches.contains(active) {
            healButton.end()
            healTouch = nil
        }

        if let active = openTouch, touches.contains(active) {
            openButton.end()
            openTouch = nil
        }

        // Nothing is committed when a run ends - every wall in it was laid as the
        // finger crossed the tile - so unlike placingTouch this is safe to clear
        // here, where the rest of the finger bookkeeping lives.
        if let active = paintTouch, touches.contains(active) {
            paintTouch = nil
            paintedFrom = nil
            painted.removeAll()
        }
    }

    /// Starts a whole new match by presenting a fresh scene.
    ///
    /// A new scene rather than resetting this one. Half a dozen renderers cache
    /// nodes against ids - chests, lootboxes, ground items, bombs - and clearing
    /// every one of those correctly is a list somebody eventually forgets to add to.
    /// Building a scene from nothing is the same code path as launching the game,
    /// which is the path that gets exercised every single time.
    private func restart() {
        guard view != nil else { return }
        // With friends, back to the lobby together - see MenuScene.listenToParty.
        guard !isParty else { return openMenu(leaving: false) }
        // Dips to black first and builds the next match under it, the same as
        // Play on the title screen (Nov 2026) - the build is a stall, and it
        // used to freeze the results card on screen. The new scene fades in
        // from the same black - see introCover.
        let cover = SKSpriteNode(color: .black, size: CGSize(width: 6000, height: 6000))
        cover.zPosition = 10_000
        cover.alpha = 0
        cameraController.node.addChild(cover)
        cover.run(.sequence([
            Motion.eased(.fadeIn(withDuration: 0.22), Motion.cubicIn),
            .wait(forDuration: 0.03),
            .run { [weak self] in
                self?.view?.presentScene(GameScene.newGameScene())
            }
        ]))
    }

    /// Back to the title screen.
    ///
    /// The other half of having a menu at all: a way in is only a way in if there
    /// is also a way back, and PLAY AGAIN on its own made the results screen a
    /// door that only opened one way.
    private func openMenu(leaving: Bool = true) {
        guard let view else { return }
        if isParty {
            if leaving { Party.shared.leave() }
            Party.shared.onPacket = nil
            Party.shared.onEnd = nil
        }
        view.presentScene(MenuScene.newMenuScene(),
                          transition: .fade(withDuration: 0.35))
    }

    /// Picks a slot out, or puts it back.
    ///
    /// A TAP USES IT. That is the whole of this screen's item handling now.
    ///
    /// There was a button above the bottom-right corner that spent whatever the
    /// hotbar had picked out, and it went because players could not work out what
    /// it was for. The diagnosis is already written into the commit that added the
    /// heal shortcut below, which made exactly this change for exactly one item:
    /// "two presses and an invisible rule stood between deciding to patch up and
    /// patching up - pick the slot, then find the button above the corner, which
    /// nothing on screen connects to the slot you picked." That was true of
    /// bandages and it was true of everything else; only bandages got fixed.
    ///
    /// The reason it is safe to go further is that the button never ADDED anything.
    /// Five of the seven things it could spend - a bandage, a medkit, a helmet, a
    /// blaster, a power-up - need no aim at all. The other two, a bomb and a stink
    /// bomb, are thrown along the aim you are already holding, which the button
    /// read at the moment it was pressed and did nothing to set. So the second
    /// press was never a second decision. It was a confirmation nobody had asked
    /// for, sitting in a corner of the screen that had nothing to do with the bar
    /// the item was in.
    ///
    /// The things that DO need a second decision keep one, and only those. A chest
    /// and a machine need a tile; a bomb and a stink bomb need a direction. Neither
    /// of those can be decided for you, which is exactly what separates them from
    /// the five that can.
    ///
    /// The bomb is the one that came back. It was instant for a revision and it was
    /// wrong, for a reason the analysis above got backwards: a bomb thrown along
    /// "the aim you are already holding" is fine when you are already aiming and
    /// useless when you are not, and you are usually not - the stick is idle most
    /// of a match, and an idle stick leaves the aim pointing wherever you last
    /// walked. So the old button was hiding a real gap, and removing it exposed it.
    ///
    /// Picking one out puts it on throwButton, which is a much smaller thing than
    /// the control that used to live there - see its own note for what changed.
    private func tapHotbar(_ slot: Int) {
        guard let player = world.localPlayer,
              let stack = player.inventory.stack(at: slot) else {
            selectedSlot = nil
            return
        }

        // Something you own and cannot use right now: the tap is answered rather
        // than obeyed. FIRST, because everything below it spends something.
        //
        // This is canUse directly, where it used to be a separate refusesTap that
        // excused healing. That exemption existed because a tap merely SELECTED -
        // picking a bandage out at full health was a reasonable thing to want, and
        // the faint button was where the warning belonged. There is no button and
        // no selecting any more, so a tap on a bandage at full health would throw
        // it away, and the one answer both the hotbar and the simulation give is
        // the right one again.
        // A bandage or a medkit. Badly hurt, it goes at once - the tap you make
        // when there is no time. Otherwise it is PICKED OUT: ready on the button
        // above the corner, a thumb's move from the aim stick, for whenever you
        // want it. Picking one out is allowed at full health too, which is the
        // point of "ready".
        if stack.type.isHealing {
            let low = Double(player.health)
                < Double(player.maxHealth) * GameConfig.Player.instantHealBelow

            // Tapping a heal that is ALREADY picked out uses it, exactly as the
            // heal button would. It used to put it back, so the hotbar habit -
            // tap the bandage when you are hurt - stopped working the moment one
            // had been picked out, and the only way to heal was the other button.
            // Both work now. At full health a second tap still puts it back, since
            // there is nothing to heal.
            let alreadyPicked = selectedSlot == slot

            if low || alreadyPicked, player.canUse(slot: slot) {
                queuedCommands.append(.useItem(slot: slot))
                hotbar.acknowledge(slot)
                selectedSlot = nil
                return
            }

            SoundPlayer.shared.play(.tap)
            selectedSlot = (selectedSlot == slot) ? nil : slot
            return
        }

        guard player.canUse(slot: slot) else {
            SoundPlayer.shared.play(.error)
            Haptics.shared.play(.error)
            hotbar.refuse(slot: slot, saying: GameScene.refusal(for: stack.type))
            return
        }

        // Nothing thrown in the build phase (Dec 2026).
        if world.inGrace, stack.type.use == .thrown {
            SoundPlayer.shared.play(.error)
            Haptics.shared.play(.error)
            hotbar.refuse(slot: slot, saying: "Build phase - no fighting yet")
            return
        }

        // Walls (Dec 2026): only with gaps in your wall in reach.
        if stack.type == .wall, BuildSystem.targets(for: player, in: world).isEmpty {
            SoundPlayer.shared.play(.error)
            Haptics.shared.play(.error)
            hotbar.refuse(slot: slot, saying: GameScene.refusal(for: stack.type))
            return
        }

        // Reinforced walls (Dec 2026): only by a wall of yours that has room for it.
        if stack.type == .reinforce, ReinforceSystem.targets(for: player, in: world).isEmpty {
            SoundPlayer.shared.play(.error)
            Haptics.shared.play(.error)
            hotbar.refuse(slot: slot, saying: GameScene.refusal(for: stack.type))
            return
        }

        // Base furniture before your base is built (Nov 2026): nothing goes
        // down until the wall has shut once. Said on the tap, the same as a
        // full base below.
        if PlacementSystem.limit(of: stack.type) != nil, !world.baseBuilt(player.team) {
            SoundPlayer.shared.play(.error)
            Haptics.shared.play(.error)
            hotbar.refuse(slot: slot, saying: "Build your base first")
            return
        }

        // Base furniture your base already has its fill of. Said now, on the
        // tap, rather than by opening a placement that could only ever show red.
        if PlacementSystem.baseIsFull(for: stack.type, team: player.team, in: world),
           let cap = PlacementSystem.limit(of: stack.type) {
            SoundPlayer.shared.play(.error)
            Haptics.shared.play(.error)
            hotbar.refuse(slot: slot, saying: "Base full - \(cap) max")
            return
        }

        // Anything that still needs a decision out of you is PICKED OUT rather than
        // spent, and what happens next depends on which decision it is: a bomb
        // wants a direction and gets the aim stick, a chest wants a tile and gets
        // the map. See ItemType.Use, throwingSlot and placingType.
        guard stack.type.use == .instant else {
            SoundPlayer.shared.play(.tap)
            selectedSlot = (selectedSlot == slot) ? nil : slot
            return
        }

        // Everything else goes now.
        if stack.type == .reinforce { SoundPlayer.shared.play(.upgrade) }
        if stack.type == .wall { SoundPlayer.shared.play(.block) }
        queuedCommands.append(.useItem(slot: slot))
        hotbar.acknowledge(slot)

        // Nothing stays picked out: there is nothing left for a selection to mean
        // once the thing is spent, and a slot still looking chosen after its
        // contents went would be the bar lying about what is in your hand.
        selectedSlot = nil
    }

    /// Why a tap on this was refused, in as few words as will fit over the bar.
    ///
    /// Exhaustive and listed one by one rather than defaulted, which is the rule
    /// everywhere a switch reads an ItemType here: a new kind of item should make
    /// this fail to compile and be given its own sentence, not inherit somebody
    /// else's. The cases that CANNOT get here still answer, because a wrong-looking
    /// sentence on screen is easier to find than a silent tap.
    ///
    /// The gear pair names the thing rather than the rule. "Your helmet is better"
    /// is the reason; "you cannot downgrade" is the rulebook, and nobody reads a
    /// rulebook with a finger on the bar.
    private static func refusal(for type: ItemType) -> String {
        switch type {
        case .helmet:  return "Your helmet is better"
        case .blaster: return "Your blaster is better"
        case .perk:    return "One power-up at a time"
        case .bandage, .medkit: return "Already at full health"
        case .reinforce: return "Stand by your wall"
        case .wall: return "Stand by your base"
        case .bomb, .stink, .foam, .popper, .fireworks, .spikes, .sticky, .chest, .arcade, .turret: return "Not right now"
        }
    }

    /// Taps while the shop is open: a tab, a card, or done.
    ///
    /// A card raises a buyItem and nothing more. Whether you can afford it, and
    /// whether it has anywhere to go, are ShopSystem's answers - the panel greys a
    /// card out from that same answer, so it never asks for something that will be
    /// refused, and could not charge you if it did.
    private func handleShopTouch(_ touch: UITouch) {
        // Nothing about the bar here any more. It used to be the sell counter while
        // the shop was up, which made this screen two interfaces with two rules
        // stacked on each other; selling is a hold on the bar during play now, and
        // the bar itself is hidden behind the panel. Every tap on this screen is
        // either a card, the way out, or outside.
        let point = touch.location(in: shopPanel)

        // Anywhere off the panel shuts it, the same way tapping off a menu does
        // everywhere else. The BACK button stays - it is the obvious way out, and
        // the one somebody looks for before they think to try the background.
        // Both ways out of the shop, and only these two. The bulk close at the
        // whistle is deliberately silent - that is the match ending, not you
        // leaving, and a panel shutting itself is not a thing you did.
        guard shopPanel.contains(localPoint: point) else {
            shopPanel.close()
            SoundPlayer.shared.play(.exit)
            return
        }

        if shopPanel.isBackButton(atLocalPoint: point) {
            shopPanel.close()
            SoundPlayer.shared.play(.exit)
            return
        }

        // BUY or SELL.
        if let mode = shopPanel.tab(atLocalPoint: point) {
            if mode != shopPanel.mode {
                shopPanel.setMode(mode)
                SoundPlayer.shared.play(.tap)
            }
            return
        }

        // A card in the SELL tab: sell that slot. Checked here as well as by the
        // simulation so a refusal can be said out loud, as a purchase's is.
        if let slot = shopPanel.sellSlot(atLocalPoint: point) {
            guard let player = world.localPlayer,
                  let stack = player.inventory.stack(at: slot),
                  ShopSystem.sellPrice(of: stack.type) > 0 else {
                shopPanel.refuse()
                SoundPlayer.shared.play(.error)
                Haptics.shared.play(.error)
                return
            }

            queuedCommands.append(.sellItem(slot: slot))

            // Somebody who has sold something knows selling exists.
            Prefs.taughtSelling = true
            return
        }

        if let item = shopPanel.item(atLocalPoint: point) {
            // Asked HERE as well as by the simulation, because the card no longer
            // greys out for a bag with no room in it - so a tap can now be refused
            // by something the shop never showed you. Same answer either way; this
            // one just gets to say no out loud instead of the command quietly
            // going nowhere.
            guard let player = world.localPlayer,
                  ShopSystem.canBuy(item, actor: player, in: world) else {
                shopPanel.refuse()
                SoundPlayer.shared.play(.error)
                Haptics.shared.play(.error)
                return
            }

            queuedCommands.append(.buyItem(item))
            return
        }
    }

    /// Taps while a chest is open: out of the chest, into the chest, or done.
    private func handleChestTouch(_ touch: UITouch) {
        guard let id = chestPanel.openChest,
              let chest = world.chests[id],
              let player = world.localPlayer else { return }

        if chestPanel.isBackButton(atLocalPoint: touch.location(in: chestPanel)) {
            chestPanel.close()
            SoundPlayer.shared.play(.exit)
            return
        }

        // Out of the chest.
        //
        // The answer is worked out HERE and the panel is told, which is the shape
        // the shop already uses: a panel that decided for itself whether a tap had
        // worked would be a second opinion about the same rules, and the two would
        // eventually disagree. Asked against the same inventory the simulation will
        // ask, one frame earlier.
        if let slot = chestPanel.slotIndex(atLocalPoint: touch.location(in: chestPanel)) {
            guard let stack = chest.contents.stack(at: slot) else { return }

            guard player.inventory.canAccept(stack.type) else {
                chestPanel.refuse(slot: slot)
                chestPanel.note("YOUR BAG IS FULL")
                SoundPlayer.shared.play(.error)
                Haptics.shared.play(.error)
                return
            }

            queuedCommands.append(.takeItem(chest: id, slot: slot))

            // Flown to the hotbar, in the panel's own space.
            //
            // Converted FROM the hotbar rather than from the scene, which is the
            // difference between right and nearly right: both nodes are children of
            // the camera, so hotbar.position is in the camera's space and handing it
            // to the panel as a scene point would put the parcel somewhere else
            // entirely on any screen where the camera is not at the origin - which
            // is every frame of a match.
            chestPanel.confirm(slot: slot,
                               flyingTo: chestPanel.convert(.zero, from: hotbar))
            SoundPlayer.shared.play(.collect)
            return
        }

        // And into it.
        if let slot = hotbar.slotIndex(atLocalPoint: touch.location(in: hotbar)) {
            guard let stack = player.inventory.stack(at: slot) else { return }

            guard let landing = chest.contents.firstFreeSlot(for: stack.type) else {
                // The shake here, the words on the panel: the bar's own note would
                // be drawn underneath the chest panel and never seen.
                hotbar.deny(slot: slot)
                chestPanel.note("THE CHEST IS FULL")
                SoundPlayer.shared.play(.error)
                Haptics.shared.play(.error)
                return
            }

            queuedCommands.append(.storeItem(chest: id, slot: slot))
            hotbar.acknowledge(slot)

            if let art = hotbar.artwork(inSlot: slot) {
                chestPanel.receive(into: landing,
                                   from: chestPanel.convert(.zero, from: hotbar),
                                   artwork: art)
            }
            SoundPlayer.shared.play(.tap)
            return
        }

        // And anywhere else shuts it, the way the shop does.
        //
        // This used to be ignored on the grounds that a stray thumb should not
        // throw you out of a chest you are halfway through - which was the right
        // instinct and the wrong conclusion. The two panels behaving differently
        // is worse than either behaviour: having learned that tapping the map
        // closes the shop, you try it on a chest and nothing happens, so you go
        // looking for the button you had stopped needing. And the cost of being
        // wrong here is one tap to reopen, since the chest is standing right there.
        if !chestPanel.contains(localPoint: touch.location(in: chestPanel)) {
            chestPanel.close()
            SoundPlayer.shared.play(.exit)
        }
    }

    /// Asks for a block. Whether one appears is BuildSystem's call, not the
    /// scene's, and bombs are thrown from the hotbar like everything else you carry.
    ///
    /// Placing a chest or a machine no longer arrives here. It used to: a tap was
    /// read straight into a placement, which is why putting a machine down felt
    /// like a coin flip - the footprint went up and to the right of the finger,
    /// nothing showed you where it would land, and a refusal looked exactly like
    /// the game ignoring you. That is a drag with an outline on it now, below.
    /// How far outside a crate a tap still counts as being on it, in tiles.
    ///
    /// A crate is under a tile across and a fingertip is wider than that, so the
    /// hitbox alone would refuse taps that visibly landed on the thing. Generous
    /// enough to forgive a finger, small enough that it cannot swallow a tap meant
    /// for a wall a tile away.
    private static let tapSlop: Double = 0.35

    /// Look into a chest of your own - from the corner button or from the chest.
    ///
    /// Shared because the two ways in have to do the same things, and one of them
    /// is not obvious: letting go of the walking thumb. The move stick is about to
    /// be hidden, and a finger still tracked against a hidden stick kept driving
    /// it, walking the player straight out of range of the chest they had just
    /// opened - which looked like a fault in the panel rather than in a touch that
    /// outlived its control.
    ///
    /// It raises no Command. Looking into a chest changes nothing about the world,
    /// only what this screen is showing, so there is nothing for the simulation to
    /// hear about and nothing for a renderer to notice - which is why the chest is
    /// told to move rather than left to work it out.
    private func openOwnChest(_ id: ChestID) {
        selectedSlot = nil
        chestPanel.open(id)
        chestRenderer.nudge(id)
        Stage3D.shared.nudgeChest(id)
        SoundPlayer.shared.play(.select)

        moveStick.end()
        moveTouch = nil
    }

    /// What a touch at this point would OPEN, if anything.
    ///
    /// Nil means the touch is about the GROUND, which is the whole reason this is
    /// its own question: a run of wall may only begin on ground. Start a drag on a
    /// crate you are standing at and it stays what it has always been - a slightly
    /// sloppy tap on the crate - because somebody reaching for a crate and moving
    /// their thumb a few points should not get a wall for it.
    ///
    /// Asked once and used twice, so what the tap opens and what the drag refuses
    /// to start on cannot come apart.
    private enum Touchable {
        case lootbox
        case chest(ChestID)
        /// A token kiosk in reach - the shop, in 3D.
        case kiosk
    }

    /// Where a tap counts as a tap on a thing. In 3D a tap on the thing's top
    /// or front lands on the ground behind it, so the area reaches further
    /// back (north) to cover all of it as it stands.
    private func tapArea(of box: Box) -> Box {
        guard Stage3D.shared.isActive else { return box.expanded(by: GameScene.tapSlop) }
        return Box(lower: Vec2(x: box.lower.x - 0.2, y: box.lower.y - 0.2),
                   upper: Vec2(x: box.upper.x + 0.2, y: box.upper.y + 0.8))
    }

    private func touchable(at pointInWorld: CGPoint) -> Touchable? {
        guard let player = world.localPlayer, player.isAlive else { return nil }
        let touched = GridGeometry.position(for: pointInWorld)

        // Your own chest before a crate, which is the order the corner button uses
        // - it is inside your base and it is yours.
        if let chest = world.reachableChest(for: player),
           chest.owner == player.team,
           tapArea(of: chest.hitbox).contains(touched)
            || Stage3D.shared.covers(chest.hitbox, height: 1.3, touched: touched) {
            return .chest(chest.id)
        }

        if let box = world.reachableLootbox(for: player),
           tapArea(of: box.hitbox).contains(touched)
            || Stage3D.shared.covers(box.hitbox, height: 0.9, touched: touched) {
            return .lootbox
        }

        if kioskShop, let kiosk = world.reachableKiosk(for: player) {
            let r = GameConfig.Kiosk.radius + 0.15
            let foot = Box(lower: Vec2(x: kiosk.centre.x - r, y: kiosk.centre.y - r),
                           upper: Vec2(x: kiosk.centre.x + r, y: kiosk.centre.y + r))
            if tapArea(of: foot).contains(touched)
                || Stage3D.shared.covers(foot, height: 2.2, touched: touched) {
                return .kiosk
            }
        }

        return nil
    }

    /// Starts a run of wall from the tile the press landed on.
    private func beginPainting(from press: PendingPress) {
        guard GameScene.manualBuilding, touchable(at: press.worldOrigin) == nil else { return }

        paintTouch = press.touch
        paintedFrom = nil
        painted.removeAll()
        paint(at: press.worldOrigin)
    }

    /// Lays wall along everything the finger has crossed since it was last seen.
    ///
    /// Along, rather than at the point itself, and that is the difference between
    /// this working and this being infuriating. A quick swipe reports a handful of
    /// positions a tile or more apart, and building only the tiles those positions
    /// happen to land in leaves a wall with holes in it - which does not read as
    /// "you moved too fast", it reads as the game dropping half your inputs.
    private func paint(at pointInWorld: CGPoint) {
        let previous = paintedFrom ?? pointInWorld
        paintedFrom = pointInWorld

        let delta = pointInWorld - previous

        // Half a tile, so no step can straddle a whole one.
        let steps = max(1, Int((hypot(delta.x, delta.y)
                                / (GridGeometry.tileSize / 2)).rounded(.up)))

        for step in 0...steps {
            let along = CGFloat(step) / CGFloat(steps)
            let tile = GridGeometry.gridPoint(for: CGPoint(x: previous.x + delta.x * along,
                                                           y: previous.y + delta.y * along))

            guard painted.insert(tile).inserted else { continue }

            // Silently, because a run crosses whatever is in its path. A finger
            // swept over a tree, a crate and somebody else's wall would set off
            // three red flashes for tiles it was only passing over - see build.
            build(at: tile, explainRefusals: false)
        }
    }

    /// Where a touch is on the map, in the map layer's points: straight off the
    /// layer in 2D, or where the finger's line of sight meets the ground in 3D.
    private func mapLocation(of touch: UITouch) -> CGPoint {
        if Stage3D.shared.isActive, let view,
           let ground = Stage3D.shared.groundPoint(viewPoint: touch.location(in: view)) {
            return GridGeometry.point(for: ground)
        }
        return touch.location(in: worldLayer)
    }

    private func tapMap(at pointInWorld: CGPoint) {
        // In 3D the chest or crate you are at comes first (Dec 2026: "cant even
        // tap the chest over the player"): you stand in front of it, so your
        // figure covers part of it on screen, and that part has to open it too.
        if Stage3D.shared.isActive {
            // The wall the raid marker is on, or the tag over it - see
            // updateRaidMark.
            if let wall = raidWall,
               Stage3D.shared.covers(Box(tile: wall).expanded(by: 0.3), height: 2.6,
                                     touched: GridGeometry.position(for: pointInWorld), slop: 30) {
                fireRaid()
                return
            }
            if let mark = throwSpot,
               (GridGeometry.position(for: pointInWorld) - mark.spot).length < 0.9 {
                fireThrow()
                return
            }
            if let place = placeSuggestion, let size = PlacementSystem.footprint(of: place.type) {
                let box = Box(lower: Vec2(x: Double(place.origin.col), y: Double(place.origin.row)),
                              upper: Vec2(x: Double(place.origin.col + size.width),
                                          y: Double(place.origin.row + size.height)))
                if Stage3D.shared.covers(box, height: 1.6, touched: GridGeometry.position(for: pointInWorld), slop: 20) {
                    firePlace()
                    return
                }
            }
            if fireReinforce(at: GridGeometry.position(for: pointInWorld)) { return }
            switch touchable(at: pointInWorld) {
            case .chest(let id):
                openOwnChest(id)
                return
            case .lootbox:
                queuedCommands.append(.openLootbox)
                return
            case .kiosk:
                openKioskShop()
                return
            case nil:
                break
            }
            // A tap somewhere else in your base, while the assistant shows its
            // ghost, moves the ghost there if it fits; a tap on the ghost
            // puts it down (Dec 2026: "it should always let you choose where
            // to put it").
            let spot = GridGeometry.position(for: pointInWorld)
            if let place = placeSuggestion, let player = world.localPlayer,
               world.claim(for: player.team)?.contains(GridPoint(containing: spot)) == true,
               (spot - player.position).length > 0.8,
               let origin = GameScene.centred(place.type, on: spot) {
                if PlacementSystem.canPlace(place.type, at: origin, by: player, in: world) {
                    placeSuggestion = (place.type, origin)
                    SoundPlayer.shared.play(.tap)
                } else {
                    SoundPlayer.shared.play(.error)
                }
                return
            }
        }

        // Your own figure: a tap on it is a little happy emote, not a wall. Asked
        // first, because the tile you stand on would only refuse the wall anyway.
        let me = world.localPlayerID
        let onFigure: Bool
        if Stage3D.shared.isActive, let player = world.localPlayer {
            onFigure = Stage3D.shared.isFigure(player, at: GridGeometry.position(for: pointInWorld))
        } else {
            onFigure = actorRenderer.isFigure(of: me, at: pointInWorld, in: worldLayer)
        }
        if onFigure {
            // In 3D, with your chest in reach, tapping yourself opens it: the
            // easiest thing on the screen to hit.
            if Stage3D.shared.isActive, let player = world.localPlayer, player.isAlive,
               let chest = world.reachableChest(for: player), chest.owner == player.team {
                openOwnChest(chest.id)
                return
            }
            actorRenderer.cheer(me)
            Stage3D.shared.emote(me, .cheer)
            return
        }

        // A crate or a chest you are standing at opens when you tap IT, not only
        // when you find the button in the corner.
        //
        // The button is not going anywhere - it is faster once you know it is
        // there, it works while your thumb is on the stick, and it is the only way
        // to open something you cannot see. But "walk up to the thing and touch the
        // thing" is what a person tries first, and until now that did nothing at
        // all, which reads as the game ignoring the tap rather than as a control
        // waiting to be discovered elsewhere.
        //
        // Checked before the build below rather than after, because a crate
        // standing on your own claim would otherwise eat the tap as a wall.
        switch touchable(at: pointInWorld) {
        case .chest(let id):
            openOwnChest(id)
            return

        case .lootbox:
            queuedCommands.append(.openLootbox)
            return

        case .kiosk:
            openKioskShop()
            return

        case nil:
            break
        }

        build(at: GridGeometry.gridPoint(for: pointInWorld), explainRefusals: true)
    }

    /// Puts a wall on one tile, and says what happened.
    ///
    /// Shared by the tap and the drag, so a run of walls painted with one finger is
    /// the same act as nine separate taps - same command, same rules, same pop.
    ///
    /// - Parameter explainRefusals: whether a tile that will not take a wall should
    ///   flash red and, when the reason is temporary, say so. True for a tap, which
    ///   is one deliberate act at one place and deserves an answer. False for a
    ///   drag, which crosses whatever is in its path - a finger swept over a tree,
    ///   a crate and a chest would set off three red flashes and a line of text for
    ///   tiles the player was only passing over.
    @discardableResult
    private func build(at tile: GridPoint, explainRefusals: Bool) -> Bool {
        guard GameScene.manualBuilding else { return false }
        queuedCommands.append(.placeBlock(tile))

        // And then say what will happen to it, which the map never used to. The
        // answer comes from BuildSystem rather than from a copy of its rules kept
        // here, so the outline that lights up, the brick that pops and the wall
        // that appears are all one decision seen three times.
        guard let player = world.localPlayer else { return false }

        if BuildSystem.canPlace(at: tile, by: player, in: world) {
            blueprint.fill(at: tile)

            // One wall is all it takes to stop the reminder for this match. Not
            // three: three was the number for having LEARNED the gesture, and this
            // no longer asks that question - somebody who has laid a wall does not
            // need to be told they can lay walls.
            hasBuilt = true
            return true
        }

        // Walls are off after a raid: point at the countdown, which says why and
        // for how long. Even while dragging a run of wall, where no other refusal
        // is explained - this one is the reason every tile is failing.
        if !world.canBuild(player.team),
           world.claim(for: player.team)?.contains(tile) == true {
            rebuildTimer.nudge()
        }

        guard explainRefusals else { return false }

        // Only inside your own ground. A red flash out on the open map would be the
        // game telling you off for tapping the scenery.
        guard world.claim(for: player.team)?.contains(tile) == true else { return false }

        blueprint.refuse(at: tile)
        SoundPlayer.shared.play(.error)
        Haptics.shared.play(.error)


        return false
    }

    // MARK: - Aiming something onto the map

    /// Points the outline at a spot on the map.
    ///
    /// Where the footprint goes is PlacementSystem's answer, not this file's, so
    /// what is drawn under the finger is the same rectangle the placement will use.
    private func aimPlacement(at pointInWorld: CGPoint) {
        guard let type = placingType else { return }
        let point = GridGeometry.position(for: pointInWorld)
        if let player = world.localPlayer {
            ghostOrigin = PlacementSystem.aimed(type, tappedAt: point, by: player, in: world)
        } else {
            ghostOrigin = PlacementSystem.origin(of: type, tappedAt: point)
        }
    }

    /// Lets go of it.
    ///
    /// A refusal keeps both the item and the aim. The outline was already red, so
    /// nothing is being explained after the fact - and having to pick the machine
    /// back out of the bag to try one tile further left would be a punishment for
    /// the screen's own vagueness.
    private func commitPlacement() {
        // A panel that opened under the finger takes the gesture with it. Placing
        // something you can no longer see the map for would be the same class of
        // fault as the corner button that stayed hidden: an input outliving the
        // state it was made in.
        guard chestPanel.openChest == nil, !shopPanel.isOpen, !matchDone else { return }

        guard let type = placingType,
              let origin = ghostOrigin,
              let player = world.localPlayer,
              PlacementSystem.canPlace(type, at: origin, by: player, in: world),
              let command = PlacementSystem.command(for: type, at: origin) else { return }

        // A kiosk going down plays the arcade sound (Dec 2026).
        if case .arcade = type { SoundPlayer.shared.play(.arcadeBreak) }
        queuedCommands.append(command)
        selectedSlot = nil
        ghostOrigin = nil
    }
}

private func - (a: CGPoint, b: CGPoint) -> CGPoint {
    CGPoint(x: a.x - b.x, y: a.y - b.y)
}
#endif
