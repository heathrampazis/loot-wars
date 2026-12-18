//
//  ReplayRecorder.swift
//  Loot Wars
//
//  The last few seconds of a match, kept so the win can be shown again
//  (Nov 2026). Heath: "A replay of the winning moment... a short final kill
//  replay before the results."
//
//  Not a re-simulation. Re-running the world from its seed would replay the
//  match exactly, but it would have to run every tick from the first, which
//  is far too slow to do while somebody waits. What the screen needs is much
//  smaller: where everybody was and what they were doing, tick by tick, and
//  what happened - the shots in the air and the world's events. So after
//  every step this keeps a copy of the actors and the projectiles (both value
//  types, so a copy is a copy), and every frame it hangs that frame's events
//  on the newest one. GameScene plays a clip back by putting those values
//  back into the frozen world, one tick at a time, and letting the renderers
//  draw what they find - then puts the real final state back.
//
//  The rest of the world - walls, chests, drops, items on the ground - is
//  not kept, and shows as it stands at the end. Over the two seconds a clip
//  lasts that is almost never noticeable, and it is what keeps this cheap.
//

import Foundation

final class ReplayRecorder {

    struct Frame {
        let actors: [ActorID: Actor]
        let projectiles: [Projectile]
        /// Bombs in the air, and the walls as they stood (Dec 2026: "Replays
        /// need to show walls how they were and throwing bombs"). The map is
        /// a value: kept frames share it until a tile changes, so this costs
        /// little.
        var bombs: [Bomb] = []
        var map: TileMap? = nil
        var reinforced: Set<GridPoint> = []
        var mapRevision = 0
        var events: [WorldEvent] = []
    }

    /// A stretch of frames around the last knockout of the match.
    struct Clip {
        let frames: [Frame]
        /// Which frame the knockout happened on.
        let killIndex: Int
        let killer: ActorID?
        let victim: ActorID
    }

    /// About five seconds at sixty ticks a second. Older frames are dropped.
    static let keep = 300

    private var frames: [Frame] = []

    /// After every world step.
    func record(_ world: World) {
        frames.append(Frame(actors: world.actors, projectiles: world.projectiles,
                            bombs: world.bombs, map: world.map, reinforced: world.reinforced,
                            mapRevision: world.mapRevision))
        // Trimmed in one go once it reaches twice the keep, not by one every
        // tick (Dec 2026, performance): dropping the first frame shifted all
        // three hundred others, sixty times a second.
        if frames.count >= ReplayRecorder.keep * 2 {
            frames.removeFirst(frames.count - ReplayRecorder.keep)
        }
    }

    /// The events the scene drained this frame, hung on the newest tick. The
    /// world hands them over once a frame, not once a tick, so a frame that
    /// ran two steps files both steps' events under the second - a sixtieth
    /// of a second out, which nobody can see.
    func attach(_ events: [WorldEvent]) {
        guard !events.isEmpty, !frames.isEmpty else { return }
        frames[frames.count - 1].events += events
    }

    /// The match's final knockout with up to `leadIn` ticks before it, or nil
    /// if there is not enough kept to be worth showing.
    func finalKnockout(leadIn: Int) -> Clip? {
        for index in frames.indices.reversed() {
            for event in frames[index].events {
                guard case .knockedOut(let victim, let killer, _) = event else { continue }
                let start = max(0, index - leadIn)
                guard index - start >= 30 else { return nil }
                return Clip(frames: Array(frames[start...index]),
                            killIndex: index - start,
                            killer: killer,
                            victim: victim)
            }
        }
        return nil
    }
}
