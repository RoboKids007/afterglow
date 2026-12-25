import SceneKit
import SwiftUI

/// The places on the walk, in story order.
enum Stage: Int, CaseIterable {
    case plains, desert, snow, nether, fortress, stronghold, dragon, endCity, river, wild, sail           // the last two are pieces of the player's own saved world
    var boat: Bool { self == .river || self == .sail }
    var real: Bool { self == .wild || self == .sail }
    /// Places in the same world run into each other; anything else needs a portal or a fall.
    var world: Int { [0, 0, 0, 1, 1, 2, 3, 4, 0, 0, 0][rawValue] }
    var pace: Double { [4.317, 4.317, 3.9, 4.6, 4.317, 3.9, 6.4, 4.317, 5.4, 4.317, 5.4][rawValue] }          // blocks per second at a walk (or flying, or rowing)
    var seconds: Double { [26, 20, 20, 20, 20, 20, 32, 28, 24, 18, 18][rawValue] }
    var sky: SIMD3<Double> { [[0.47, 0.655, 1], [0.43, 0.69, 1], [0.5, 0.63, 1], [0.2, 0.031, 0.031], [0.2, 0.031, 0.031], [0.02, 0.02, 0.025], [0.075, 0.055, 0.1], [0.075, 0.055, 0.1], [0.47, 0.655, 1], [0.48, 0.65, 1], [0.48, 0.65, 1]][rawValue] }
    var fog: SIMD3<Double> { world == 0 ? [0.753, 0.847, 1] : sky }
    var fogRange: (Double, Double) { self == .stronghold ? (16, 52) : world == 1 ? (30, 84) : (45, 90) }
    var toast: (String, String) { [("Monster Hunter", "item/iron_sword"), ("Sticky Situation", "item/green_dye"), ("Light as a Rabbit", "item/leather_boots"), ("We Need to Go Deeper", "item/flint_and_steel"), ("A Terrible Fortress", "item/nether_brick"), ("Eye Spy", "item/ender_eye"), ("Free the End", "item/dragon_breath"), ("The City at the End", "item/elytra"), ("Whatever Floats Your Goat!", "item/oak_boat"), ("Adventuring Time", "item/diamond_boots"), ("Whatever Floats Your Goat!", "item/oak_boat")][rawValue] }
}

/// A stretch done in one way: walking or running, seen through his eyes or from behind.
struct Leg {
    var stage: Stage, t0: Double, t1: Double, x0: Double, run = false, third = false, gait = 1.0, site = -1          // site: which piece of the saved world this is; gait: slower than usual when sad
    var pace: Double { (run ? 5.612 : stage.pace) * gait }
    var cadence: Double { stage.boat || stage == .dragon ? 0 : run ? 0.46 : 0.47 * pow(gait, -0.45) }          // steps per block: about two a second walking, two and a half running
    var x1: Double { x0 + (t1 - t0) * pace }
}

enum Plan {
    /// Makes up a journey. A new seed every time a song starts, so the order, the lengths, the running and the views are never the same.
    static func gait(_ v: Feel, _ s: Stage) -> Double { s == .dragon ? 1 : 1 - 0.27 * v.sad - 0.16 * v.calm }
    static func make(_ lines: [Line], seed: Int, mood: Mood = Mood(), real: Bool = false, sea: Bool = false, sand: Bool = false, deep: Set<Stage> = [], below: Bool = true) -> (places: [Leg], legs: [Leg]) {
        let sd = seed % 9973; var n = 0
        func dice() -> Double { n += 1; return hash(n, sd, 501) }
        func pick(_ a: [Stage]) -> [Stage] { var a = a, o: [Stage] = []; while !a.isEmpty { o.append(a.remove(at: Int(dice() * 0.999 * Double(a.count)))) }; return o }
        /// The quietest moment near a wanted time.
        func quiet(_ want: Double, _ reach: Double) -> Double {
            var cut = want, best = -1.0
            for (a, b) in zip(lines, lines.dropFirst()) where abs(b.start - want) < reach { let q = b.start - (a.words.last?.end ?? a.end); if q > best { best = q; cut = b.start - min(0.45, max(0.1, q * 0.5)) } }
            return cut
        }
        var queue: [Stage] = []; let tone = mood.feel(20), open = max(tone.sad, tone.happy, tone.calm)
        var before: Stage?                                              // a new round never starts where the last one ended
        func loop() -> [Stage] {
            if real {                                                         // mostly the saved world: a few different spots, then sometimes the other dimensions
                var land: [Stage] = [.wild, .wild]; if sea, dice() < 0.7 + 0.3 * tone.calm { land.insert(.sail, at: dice() < 0.5 ? 1 : 2) }; if !sand, dice() < 0.3 { land.append(.desert) }; if land.last == .sail { land.append(.wild) }
                if !below { return tone.angry > 0.3 ? [.wild, .nether] + land : land }          // this song stays above; an angry one still looks into the Nether and comes back
                let down: [Stage] = [.nether, .fortress, .stronghold, .dragon, .endCity]
                return tone.angry > 0.3 && dice() < 0.85 ? [.wild] + down : dice() < 0.35 + 0.5 * open ? land : land + down
            }
            var land = pick([.plains, .desert, .snow]); if land[0] == before { land.swapAt(0, 1) }; if dice() < 0.8 + 0.2 * tone.calm { land.insert(.river, at: dice() < 0.5 ? 1 : 2) }        // a boat needs land on both sides
            if tone.angry > 0.3, dice() < 0.85 { return [land.first { $0 != .river && $0 != before }!, .nether, .fortress, .stronghold, .dragon, .endCity] }        // anger heads for the Nether
            if dice() < open * 0.6 { return land }                                          // a clear mood stays under the open sky more often
            return land + [.nether, .fortress, .stronghold, .dragon, .endCity]
        }
        queue = loop(); queue.removeFirst(tone.angry > 0.3 ? (dice() < 0.7 ? 1 : 0) : Int(dice() * 0.999 * Double(dice() < open * 0.85 ? 3 : queue.count)))
        if real, below {
            // Such a song gets its stronghold and its dragon before it ends; how he gets there is different each time.
            let down: [Stage] = [.nether, .fortress, .stronghold, .dragon, .endCity], long = lines.last.map(\.end) ?? 210
            func takes(_ a: [Stage]) -> Double { a.reduce(0) { $0 + (deep.contains($1) ? 18 : $1.seconds) * ($1.world == 1 ? 1 + 0.5 * tone.angry : 1) * 1.25 } + 6 }
            let land = loop().filter { $0.world == 0 }; var ways: [[Stage]] = []
            for skip in 0...2 { let rest = Array(down[skip...]); ways.append(rest); if skip == 0 { for n in 1...3 where n <= land.count && land[n - 1] != .sail { ways.append(Array(land[..<n]) + rest) } } }
            let fits = ways.filter { takes(Array($0.prefix { $0 != .endCity })) < long }, above = fits.filter { $0[0].world == 0 }
            queue = above.isEmpty || dice() < (tone.angry > 0.3 ? 0.6 : 0.25) ? (fits.isEmpty ? ways.last! : fits[Int(dice() * 0.999 * Double(fits.count))]) : above[Int(dice() * 0.999 * Double(above.count))]
        }
        var places: [Leg] = [], legs: [Leg] = [], t = 0.0, x = 0.0, last = (false, false)
        let end = max(900, (lines.last?.end ?? 0) + 120)
        while t < end {
            if queue.isEmpty { queue = loop() }
            let s = queue.removeFirst(); before = s; let t1 = quiet(t + (deep.contains(s) ? 18 : s.seconds) * (s.world == 1 ? 1 + 0.5 * tone.angry : 1) * (0.8 + 0.45 * dice()), s == .stronghold ? 3 : 6), x0 = x; var a = t
            while a < t1 - 0.01 {
                var b = quiet(a + 6.5 + 7 * dice(), 3); if t1 - b < 5.5 { b = t1 }
                var how = (false, false); let v = mood.feel((a + b) / 2), keen = (s == .fortress ? 0.7 : s == .snow ? 0.3 : 0.45) * (1 - 0.92 * max(v.sad, v.calm)), eager = keen + (0.78 - keen) * max(v.happy, v.angry)
                for _ in 0..<6 { how = (!s.boat && s != .dragon && dice() < eager, dice() < 0.5); if how != last { break } }
                last = how
                let l = Leg(stage: s, t0: a, t1: b, x0: x, run: how.0, third: how.1, gait: gait(v, s)); legs.append(l); x = l.x1; a = b
            }
            places.append(Leg(stage: s, t0: t, t1: t1, x0: x0)); t = t1
        }
        return (places, legs)
    }
}

/// Mobs and the dragon, built box by box from the game's own texture sheets and proportions.
enum Models {
    struct B { var u, v, w, h, d: Int; var ox, oy, oz, px, py, pz: Double; var flat = false; var name = "" }      // flat = body laid on its side; name "leg" swings
    static func box(_ sheet: Pixels, _ u: Int, _ v: Int, _ w: Int, _ h: Int, _ d: Int, k: Int = 1, grow: CGFloat = 0) -> SCNNode {
        func face(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ light: CGFloat) -> SCNMaterial {
            let r = CGRect(x: x * k, y: y * k, width: w * k, height: h * k), m = Atlas.material(sheet.image.cropping(to: r) ?? sheet.image)
            m.multiply.contents = NSColor(white: light, alpha: 1); m.shaderModifiers = [.fragment: "if (_surface.diffuse.a < 0.1) { discard_fragment(); }"]; m.blendMode = .replace; return m
        }
        let b = SCNBox(width: CGFloat(w) / 16 + grow, height: CGFloat(h) / 16 + grow, length: CGFloat(d) / 16 + grow, chamferRadius: 0)
        b.materials = [face(u + d, v + d, w, h, 0.85), face(u + d + w, v + d, d, h, 0.65), face(u + 2 * d + w, v + d, w, h, 0.85), face(u, v + d, d, h, 0.65), face(u + d, v, w, d, 1), face(u + d + w, v, w, d, 0.5)]
        return SCNNode(geometry: b)
    }
    /// Converts the game's coordinates (pixels, y down, facing -z, ground at 24) into a node standing on the ground.
    static func build(_ sheet: Pixels, _ bs: [B], k: Int = 1, extra: ((SCNNode) -> Void)? = nil) -> SCNNode {
        let root = SCNNode()
        for b in bs {
            let joint = SCNNode(); joint.position = SCNVector3(b.px / 16, (24 - b.py) / 16, b.pz / 16); joint.name = b.name
            let n = box(sheet, b.u, b.v, b.w, b.h, b.d, k: k); n.position = SCNVector3((b.ox + Double(b.w) / 2) / 16, -(b.oy + Double(b.h) / 2) / 16, (b.oz + Double(b.d) / 2) / 16); n.eulerAngles.y = .pi
            let tilt = SCNNode(); if b.flat { tilt.eulerAngles.x = -.pi / 2 }
            tilt.addChildNode(n); joint.addChildNode(tilt); root.addChildNode(joint)
        }
        extra?(root); return root
    }
    static func legs(_ u: Int, _ v: Int, _ h: Int, _ x: Double, _ y: Double, _ f: Double, _ b: Double) -> [B] {
        [(-x, f), (x, f), (-x, b), (x, b)].map { B(u: u, v: v, w: 4, h: h, d: 4, ox: -2, oy: 0, oz: -2, px: $0.0, py: y, pz: $0.1, name: "leg") }
    }
    enum Mob: CaseIterable { case creeper, pig, cow, sheep, enderman, ghast }
    static let mobs: [Mob: SCNNode] = {
        var out: [Mob: SCNNode] = [:]
        func add(_ m: Mob, _ f: String, _ b: [B], k: Int = 1, _ x: ((SCNNode) -> Void)? = nil) { if let s = GameFiles.read("entity/" + f) { out[m] = build(s, b, k: k, extra: x) } }
        add(.creeper, "creeper/creeper", [B(u: 0, v: 0, w: 8, h: 8, d: 8, ox: -4, oy: -8, oz: -4, px: 0, py: 6, pz: 0, name: "head"), B(u: 16, v: 16, w: 8, h: 12, d: 4, ox: -4, oy: 0, oz: -2, px: 0, py: 6, pz: 0)] + legs(0, 16, 6, 2, 18, -4, 4))
        add(.pig, "pig/pig_temperate", [B(u: 0, v: 0, w: 8, h: 8, d: 8, ox: -4, oy: -4, oz: -8, px: 0, py: 12, pz: -6, name: "head"), B(u: 16, v: 16, w: 4, h: 3, d: 1, ox: -2, oy: 0, oz: -9, px: 0, py: 12, pz: -6, name: "head"),
                                        B(u: 28, v: 8, w: 10, h: 16, d: 8, ox: -5, oy: -10, oz: -7, px: 0, py: 11, pz: 2, flat: true)] + legs(0, 16, 6, 3, 18, -5, 7))
        add(.cow, "cow/cow_temperate", [B(u: 0, v: 0, w: 8, h: 8, d: 6, ox: -4, oy: -4, oz: -6, px: 0, py: 4, pz: -8, name: "head"), B(u: 18, v: 4, w: 12, h: 18, d: 10, ox: -6, oy: -10, oz: -7, px: 0, py: 5, pz: 2, flat: true)] + legs(0, 16, 12, 4, 12, -6, 7))
        add(.sheep, "sheep/sheep", [B(u: 0, v: 0, w: 6, h: 6, d: 8, ox: -3, oy: -4, oz: -6, px: 0, py: 6, pz: -8, name: "head")] + legs(0, 16, 12, 3, 12, -5, 7)) { root in
            guard let w = GameFiles.read("entity/sheep/sheep_wool") else { return }
            let n = box(w, 28, 8, 8, 16, 6, grow: 0.22), t = SCNNode(); n.position = SCNVector3(0, 2.0 / 16, -4.0 / 16); n.eulerAngles.y = .pi
            t.eulerAngles.x = -.pi / 2; t.position = SCNVector3(0, 19.0 / 16, 2.0 / 16); t.addChildNode(n); root.addChildNode(t)
        }
        add(.enderman, "enderman/enderman", [B(u: 0, v: 0, w: 8, h: 8, d: 8, ox: -4, oy: -8, oz: -4, px: 0, py: -14, pz: 0, name: "head"), B(u: 32, v: 16, w: 8, h: 12, d: 4, ox: -4, oy: 0, oz: -2, px: 0, py: -14, pz: 0)]
            + [-5.0, 5].map { B(u: 56, v: 0, w: 2, h: 30, d: 2, ox: -1, oy: -2, oz: -1, px: $0, py: -12, pz: 0) } + [-2.0, 2].map { B(u: 56, v: 0, w: 2, h: 30, d: 2, ox: -1, oy: 0, oz: -1, px: $0, py: -6, pz: 0, name: "leg") }) { root in
            guard let e = GameFiles.read("entity/enderman/enderman_eyes") else { return }
            let n = box(e, 0, 0, 8, 8, 8, grow: 0.02); n.position = SCNVector3(0, 42.0 / 16, 0); n.eulerAngles.y = .pi; root.addChildNode(n)
        }
        let feet = (0..<9).map { B(u: 0, v: 0, w: 2, h: 8 + $0 * 5 % 7, d: 2, ox: -1, oy: 0, oz: -1, px: Double($0 % 3) * 5 - 5, py: 15, pz: Double($0 / 3) * 5 - 5, name: "leg") }
        add(.ghast, "ghast/ghast", [B(u: 0, v: 0, w: 16, h: 16, d: 16, ox: -8, oy: -8, oz: -8, px: 0, py: 8, pz: 0)] + feet, k: 2) { $0.scale = SCNVector3(4, 4, 4) }
        return out
    }()

    final class Dragon {
        let root = SCNNode(); private var necks: [SCNNode] = [], wings: [(SCNNode, SCNNode)] = [], jaw = SCNNode(), tail: [SCNNode] = []
        init?() {
            guard let s = GameFiles.read("entity/enderdragon/dragon"), s.w == 256 else { return nil }
            func part(_ to: SCNNode, _ u: Int, _ v: Int, _ w: Int, _ h: Int, _ d: Int, _ x: Double, _ y: Double, _ z: Double) {
                let n = Models.box(s, u, v, w, h, d); n.position = SCNVector3((x + Double(w) / 2) / 16, -(y + Double(h) / 2) / 16, (z + Double(d) / 2) / 16); n.eulerAngles.y = .pi; to.addChildNode(n)
            }
            part(root, 0, 0, 24, 24, 64, -12, 0, -16)
            for z in [-10.0, 10, 30] { part(root, 220, 53, 2, 6, 12, 8, -6, z); part(root, 220, 53, 2, 6, 12, -10, -6, z) }      // back plates, moved aside to leave room to stand
            func spine(_ n: Int, _ z0: Double, _ dz: Double) -> [SCNNode] { (0..<n).map { i in let b = SCNNode(); part(b, 192, 104, 10, 10, 10, -5, -5, -5); part(b, 48, 0, 2, 4, 6, -1, -9, -3); b.position = SCNVector3(0, -0.75, (z0 + Double(i) * dz) / 16); root.addChildNode(b); return b } }
            necks = spine(5, -21, -10); tail = spine(12, 53, 10)
            let head = SCNNode()
            part(head, 176, 44, 12, 5, 16, -6, -1, -24); part(head, 112, 30, 16, 16, 16, -8, -8, -10)
            for x in [-5.0, 3] { part(head, 0, 0, 2, 4, 6, x, -12, -4); part(head, 112, 0, 2, 2, 4, x, -3, -22) }
            part(jaw, 176, 65, 12, 4, 16, -6, 0, -16); jaw.position = SCNVector3(0, -4.0 / 16, -8.0 / 16); head.addChildNode(jaw)
            head.position = SCNVector3(0, -0.1, -0.35); necks.last!.addChildNode(head)
            for side in [1.0, -1] {
                let wing = SCNNode(), tip = SCNNode(), mirror = SCNNode(); mirror.scale = SCNVector3(side, 1, 1); mirror.position = SCNVector3(side * -12 / 16, -5.0 / 16, 2.0 / 16)
                part(wing, 112, 88, 56, 8, 8, -56, -4, -4); part(tip, 112, 136, 56, 4, 4, -56, -2, -2)
                for (n, v) in [(wing, 88), (tip, 144)] {
                    let p = SCNPlane(width: 3.5, height: 3.5), m = Atlas.material(s.image.cropping(to: CGRect(x: 0, y: v, width: 56, height: 56))!)
                    m.shaderModifiers = [.fragment: "if (_surface.diffuse.a < 0.1) { discard_fragment(); }"]; p.materials = [m]
                    let q = SCNNode(geometry: p); q.eulerAngles.x = -.pi / 2; q.position = SCNVector3(-1.75, 0, 1.875); n.addChildNode(q)
                }
                tip.position = SCNVector3(-3.5, 0, 0); wing.addChildNode(tip); mirror.addChildNode(wing); root.addChildNode(mirror); wings.append((wing, tip))
            }
            for (x, z) in [(-12.0, 2.0), (12, 2)] { let l = SCNNode(); part(l, 112, 104, 8, 24, 8, -4, -4, -4); l.position = SCNVector3(x / 16, -20.0 / 16, z / 16); l.eulerAngles.x = 1.1; root.addChildNode(l) }
            for x in [-16.0, 16] { let l = SCNNode(); part(l, 0, 0, 16, 32, 16, -8, -4, -8); l.position = SCNVector3(x / 16, -16.0 / 16, 42.0 / 16); l.eulerAngles.x = 1; root.addChildNode(l) }
            root.eulerAngles.y = -.pi / 2
        }
        func fly(_ t: Double) {
            let f = t * 3.4
            for (w, tip) in wings { w.eulerAngles.z = -(sin(f) * 0.42 + 0.1); tip.eulerAngles.z = (sin(f - 0.9) + 0.5) * 0.42 }
            for (i, n) in necks.enumerated() { n.position.y = CGFloat(-0.8 - Double(i) * 0.1 + sin(f * 0.5 - Double(i) * 0.5) * 0.05 * Double(i)); n.position.x = CGFloat(sin(t * 0.6 - Double(i) * 0.3) * 0.05 * Double(i)) }
            for (i, n) in tail.enumerated() { n.position.y = CGFloat(-0.75 + sin(f * 0.5 - Double(i) * 0.45) * 0.045 * Double(i)); n.position.x = CGFloat(sin(t * 0.8 - Double(i) * 0.35) * 0.07 * Double(i)) }
            jaw.eulerAngles.x = CGFloat(-0.12 - 0.12 * max(0, sin(t * 0.7)))
        }
    }

    /// An obsidian frame filled with the game's moving portal texture.
    static func netherPortal() -> (SCNNode, SCNMaterial) {
        let root = SCNNode(); var f = Mesh(), p = Mesh()
        for z in -2...1 { for y in 0...4 {          // the usual size: a frame 4 wide and 5 tall
            if z == -2 || z == 1 || y == 0 || y == 4 { f.block(0, Float(y) - 1, Float(z), .obsidian) } else {
                let i = p.uv.count; p.quad([0.5, Float(y) - 1, Float(z)], [0.5, Float(y) - 1, Float(z) + 1], [0.5, Float(y), Float(z) + 1], [0.5, Float(y), Float(z)], .white, .one)
                p.uv.replaceSubrange(i..<i + 4, with: [[0, 1], [1, 1], [1, 0], [0, 0]])
            }
        } }
        let m = Atlas.material(GameFiles.read("block/nether_portal")?.image ?? NSColor(red: 0.45, green: 0.1, blue: 0.8, alpha: 0.7) as Any); m.blendMode = .alpha; m.transparency = 0.85; m.diffuse.wrapT = .repeat
        root.addChildNode(SCNNode(geometry: f.geometry(Atlas.material))); let n = SCNNode(geometry: p.geometry(m)); n.renderingOrder = 5; root.addChildNode(n); return (root, m)
    }
}

/// How a finished line leaves. Runs on the GPU: every little block of a letter knows its own place through its texture coordinates.
enum Breaking: Int, CaseIterable {
    case crumble, splitOpen, portal, fallingSand, enderDust, doors, blast, domino, melt, slices, tornado, flock, spin, mined, balloons, hop, shards, squash, rainfall, fireworks, punched, fireflies
    static let sad: Set<Breaking> = [.crumble, .splitOpen, .fallingSand, .enderDust, .melt, .shards, .rainfall], happy: Set<Breaking> = [.blast, .flock, .spin, .hop, .balloons, .tornado, .squash, .fireworks], angry: Set<Breaking> = [.punched, .blast, .shards, .slices, .mined, .squash, .domino, .tornado], calm: Set<Breaking> = [.fireflies, .enderDust, .balloons, .flock, .doors, .spin]
    /// The endings that suit a feeling, and those that would spoil it.
    static func fit(_ f: Feel) -> (Set<Breaking>, Set<Breaking>) {
        guard f.top > 0.3 else { return ([], []) }
        return f.top == f.angry ? (angry, [.balloons, .hop, .spin, .flock, .enderDust, .fireflies, .fireworks]) : f.top == f.calm ? (calm, [.blast, .shards, .slices, .squash, .tornado, .mined, .punched]) : f.top == f.sad ? (sad, happy.union([.punched])) : (happy, sad.union([.punched]))
    }
    static var force: Breaking?                    // for the checks
    /// Shuffled like a deck of cards: all of them are used before any comes back, and never the same one twice running.
    static func order(_ count: Int, seed: Int) -> [Breaking] {
        var out: [Breaking] = [], round = 0
        while out.count < count {
            var deck = shuffled(seed % 9973, round * 2 + 301)
            if deck.first == out.last { deck.append(deck.removeFirst()) }
            out += deck; round += 1
        }
        return out
    }
    /// The same deck, but a sad or happy line mostly picks an ending that feels like it, and never one of the opposite kind.
    static func order(_ moods: [Feel], seed: Int) -> [Breaking] {
        var out: [Breaking] = [], deck: [Breaking] = [], round = 0
        for (i, v) in moods.enumerated() {
            if deck.count < 4 { deck += shuffled(seed % 9973, round * 2 + 301).filter { !deck.contains($0) }; round += 1 }
            let (like, unlike) = fit(v), recent = out.suffix(3)
            var next = deck.first { !unlike.contains($0) && !recent.contains($0) } ?? shuffled(i, 305).first { !unlike.contains($0) && !recent.contains($0) }!
            if !like.isEmpty, chance(i, seed % 9973, 303) < 0.8 { next = deck.first { like.contains($0) && !recent.contains($0) } ?? like.sorted { chance($0.rawValue, i, 304) < chance($1.rawValue, i, 304) }.first { !recent.contains($0) }! }
            deck.removeAll { $0 == next }; out.append(next)
        }
        return out
    }
    var lasts: Double { self == .portal ? 1.7 : 1.45 }
    static let shader = """
    #pragma arguments
    float leaving;
    float kind;
    float unitSize;
    float wordX;
    float wordY;
    float ground;
    float halfWidth;
    float flip;
    float holeY;
    float sweep;
    #pragma body
    if (leaving >= 0.0) {
        float2 id = _geometry.texcoords[0];
        float h1 = fract(sin(dot(id, float2(12.9898, 78.233)) + wordX * 3.1) * 43758.5453);
        float h2 = fract(h1 * 17.31), h3 = fract(h1 * 91.7);
        float3 v = _geometry.position.xyz;
        float3 c = float3((id.x + 0.5) * unitSize, (id.y + 0.5) * unitSize, 0.0);
        float3 q = v - c;
        float3 o = float3(0.0); float s = 1.0; float t = leaving; int k = int(kind + 0.5);
        float letter = floor(id.x / 6.0);
        float mid = (letter * 6.0 + 2.5) * unitSize;                    // middle of this letter
        float along = clamp((wordX + mid) / (2.0 * halfWidth) + 0.5, 0.0, 1.0); if (flip < 0.0) { along = 1.0 - along; }
        float lh = fract(sin(wordX * 7.7 + letter * 3.3) * 951.13);      // one random number a letter
        float side = (wordX + c.x) < 0.0 ? -1.0 : 1.0;
        float3 p = v; bool placed = false;
        if (k == 0) {                                                   // crumbles into blocks that pile up on the ground
            float tt = max(0.0, t - 0.28 * h1 - 0.035 * id.y - 0.1 * (0.5 + 0.5 * sin(c.x * 2.0 + wordX)));
            o.y = max(-6.0 * tt * tt, ground - c.y + h2 * 0.12 + 0.03);
            o.x = (h2 - 0.5) * 0.7 * min(tt, 0.45); o.z = (h3 - 0.75) * 0.8 * min(tt, 0.45); s = 1.0 - smoothstep(1.0, 1.3, t);
        } else if (k == 1) {                                            // slides apart
            float e = smoothstep(0.0, 1.15, t); o.x = side * e * 6.5; o.y = e * 0.25; s = 1.0 - smoothstep(1.0, 1.25, t);
        } else if (k == 2) {                                            // a portal follows the line and swallows it letter by letter
            float gap = wordX + c.x - sweep;                             // how far in front of the portal this block still is
            float g = 1.0 - clamp(gap / 1.7, 0.0, 1.0); g = g * g * smoothstep(0.1, 0.35, t);
            p.x = c.x - gap * g * 0.55; p.y = mix(c.y, holeY - wordY, g * 0.65); p.z = sin(t * 55.0 + letter * 2.0) * 0.05 * g;
            p += float3(q.x * (1.0 + 3.0 * g), q.y * (1.0 - 0.5 * g), q.z);          // drawn out towards it
            if (gap <= 0.0) { p = float3(c.x, holeY - wordY, 0.0); }      // swallowed
            placed = true;
        } else if (k == 3) {                                            // letters drop like sand
            float tt = max(0.0, t - 0.6 * along); o.y = -11.0 * tt * tt; s = (c.y + o.y < ground - 0.2) ? 0.0 : 1.0;
        } else if (k == 4) {                                            // rises as dust
            float tt = max(0.0, t - 0.65 * h1); o.y = tt * tt * 2.6; o.x = sin(h2 * 6.28 + t * 7.0) * 0.22 * tt; o.z = -tt * 0.6; s = max(0.0, 1.0 - tt * 1.7);
        } else if (k == 5) {                                            // swings open like double doors
            float e = smoothstep(0.0, 0.8, t); float X = wordX + c.x; float r = halfWidth - abs(X); float a = e * 1.72;
            o.x = side * (halfWidth - r * cos(a)) - X; o.z = -r * sin(a); if (t > 1.15) { s = 0.0; }
        } else if (k == 6) {                                            // blown away from him
            float3 d = normalize(float3((wordX + c.x) * 0.55, c.y - 0.1, -1.3)); float go = 1.0 - exp(-3.2 * t);
            o = d * go * (1.5 + 4.5 * h1); o.y += 2.2 * t * h2 - 3.6 * t * t; o.y = max(o.y, ground - c.y + 0.04); s = 1.0 - smoothstep(0.95, 1.4, t);
        } else if (k == 7) {                                            // dominoes, falling away
            float tt = clamp((t - 0.62 * along) / 0.42, 0.0, 1.0); float a = tt * tt * 1.55;
            float late = max(0.0, t - 0.62 * along - 0.42);
            p = float3(v.x, v.y * cos(a) + v.z * sin(a), v.z * cos(a) - v.y * sin(a)); p.y += max(-7.0 * late * late, ground + 0.05) ; if (late <= 0.0) { p.y -= max(0.0, ground + 0.05); }
            if (late > 0.55) { p = float3(mid, ground, 0.0); } placed = true;
        } else if (k == 8) {                                            // melts and drips
            float col = fract(sin((id.x + wordX * 11.0) * 4.7) * 731.3); float tt = max(0.0, t - 0.25 * col);
            float fall = tt * tt * (1.4 + 3.2 * col); p.y = v.y - fall * (1.25 - id.y * 0.05); p.x = v.x + sin(v.y * 6.0 + t * 5.0) * 0.03 * min(1.0, tt * 3.0);
            float under = max(0.0, ground + 0.03 - p.y); p.y = max(p.y, ground + 0.03); p.z = v.z - min(0.6, under * 0.35) * (h1 + 0.3); p.x += (h2 - 0.5) * min(0.8, under * 0.5);
            if (t > 1.2) { p.y -= (t - 1.2) * 0.6; } placed = true;
        } else if (k == 9) {                                            // cut into strips that slide opposite ways
            float row = id.y; float dir = (fmod(row + 1.0, 2.0) * 2.0 - 1.0) * flip; float tt = max(0.0, t - 0.05 * row); o.x = dir * tt * tt * 7.5; s = 1.0 - smoothstep(1.05, 1.3, t);
        } else if (k == 10) {                                           // whirlwind
            float X = wordX + c.x; float e = smoothstep(0.0, 0.6, t); float a = t * t * 9.0 * flip; float r = X * (1.0 - 0.7 * e);
            o.x = r * cos(a) - X; o.z = -abs(X) * 0.2 * e + r * sin(a) * e - e * 2.6; o.y = t * t * 3.4 * (0.35 + h1); s = 1.0 - smoothstep(0.85, 1.35, t);
        } else if (k == 11) {                                           // turns into a flock and flies off
            float tt = max(0.0, t - 0.4 * h1); o.z = -tt * tt * 9.0; o.y = tt * (1.4 + h3) + sin(t * 13.0 + h2 * 6.28) * 0.22 * min(1.0, tt * 3.0); o.x = (h2 - 0.5 + 0.8 * flip) * 3.2 * tt * tt;
            q.y *= 1.0 - 0.6 * min(1.0, tt * 4.0) * (0.5 + 0.5 * sin(t * 30.0 + h2 * 6.28)); s = 1.0 - smoothstep(1.0, 1.4, t);
        } else if (k == 12) {                                           // each letter spins like a coin until it is gone
            float tt = max(0.0, t - 0.45 * along); float a = tt * tt * 16.0 * flip; float z = max(0.0, 1.0 - tt * tt * 1.35); float dx = (v.x - mid) * z;
            p = float3(mid + dx * cos(a) + v.z * sin(a), v.y * z + tt * 0.9, v.z * cos(a) - dx * sin(a)); placed = true;
        } else if (k == 13) {                                           // mined block by block, dropping little items
            float X = clamp((wordX + c.x) / (2.0 * halfWidth) + 0.5, 0.0, 1.0); if (flip < 0.0) { X = 1.0 - X; } float tt = t - 0.8 * X - 0.12 * h1;
            if (tt > 0.0) { s = 0.42 * (1.0 - smoothstep(0.4, 0.6, tt)); o.y = max(1.6 * tt - 6.5 * tt * tt, ground - c.y + 0.08); o.x = (h2 - 0.5) * tt; o.z = (h3 - 0.7) * tt; }
        } else if (k == 14) {                                           // letters float off like balloons
            float tt = max(0.0, t - 0.5 * lh); float a = sin(tt * 5.0 + lh * 6.28) * 0.35 * min(1.0, tt * 2.0); float2 d = float2(v.x - mid, v.y - 3.5 * unitSize);
            p = float3(mid + d.x * cos(a) - d.y * sin(a) + sin(tt * 3.0 + lh * 9.0) * 0.25 * tt, 3.5 * unitSize + d.x * sin(a) + d.y * cos(a) + tt * tt * 3.6, v.z - tt * 0.8); if (t > 1.4) { p = float3(mid, 9.0, 0.0); } placed = true;
        } else if (k == 15) {                                           // letters jump down and tumble off to the sides
            float tt = max(0.0, t - 0.3 * lh); float way = (wordX + mid) < 0.0 ? -1.0 : 1.0; float a = -way * tt * 5.5; float2 d = float2(v.x - mid, v.y - 3.5 * unitSize);
            float base = 3.5 * unitSize; float y1 = base + 2.6 * tt - 7.5 * tt * tt; float low = ground + 0.35; if (y1 < low) { float b = tt - 0.62; y1 = low + max(0.0, 1.7 * b - 6.0 * b * b); }
            p = float3(mid + way * tt * tt * 4.5 + d.x * cos(a) - d.y * sin(a), y1 + d.x * sin(a) + d.y * cos(a), v.z - tt * 0.6); placed = true; if (t > 1.35) { p = float3(mid, ground - 1.0, 0.0); }
        } else if (k == 16) {                                           // breaks like a window
            float piece = floor((wordX + c.x) * 1.5 + c.y * 1.1 * flip) + 13.0 * floor(c.y * 1.9 - (wordX + c.x) * 0.55 * flip); float hs = fract(sin(piece * 12.7) * 4375.5); float hr = fract(hs * 37.0);
            float crack = min(1.0, t * 9.0) * 0.05; float tt = max(0.0, t - 0.18 - 0.4 * hs);
            o.x = (hs - 0.5) * (crack * 2.0 + 1.6 * tt); o.z = -(hr * 1.6 + 0.2) * tt - crack * hr; o.y = (hr - 0.5) * crack - 6.0 * tt * tt; if (c.y + o.y < ground) { s = 0.0; }
        } else if (k == 18) {                                           // every block becomes a raindrop
            float tt = max(0.0, t - 0.85 * h1); float e = min(1.0, tt * 7.0); o.y = -1.2 * tt - 9.0 * tt * tt; q.x *= 1.0 - 0.6 * e; q.z *= 1.0 - 0.6 * e; q.y *= 1.0 + 2.5 * e;
            if (c.y + o.y < ground) { s = 0.0; }
        } else if (k == 19) {                                           // letters shoot up one after another and burst like fireworks
            float tt = max(0.0, t - 0.4 * lh); float up = min(tt, 0.34) / 0.34; float rise = (1.0 - (1.0 - up) * (1.0 - up)) * (1.0 + 0.9 * lh); float b = max(0.0, tt - 0.34);
            float a1 = h1 * 6.2832; float z1 = h2 * 2.0 - 1.0; float r1 = sqrt(max(0.0, 1.0 - z1 * z1)); float3 d = float3(r1 * cos(a1), z1, r1 * sin(a1));
            float go = (1.0 - exp(-6.0 * b)) * (1.0 + 0.35 * h3); float in1 = min(1.0, b * 12.0);
            p = mix(c, float3(mid, 3.5 * unitSize, 0.0), in1) + float3(0.0, rise, 0.0) + d * go + float3(0.0, -1.6 * b * b, 0.0) + q * (1.0 - smoothstep(0.3, 0.66, b)); placed = true;
        } else if (k == 20) {                                           // hit by his fist: letters tumble away from the blow
            float X = wordX + mid; float tt = max(0.0, t - 0.03 * abs(X)); float a = tt * (6.0 + 7.0 * lh) * (X < 0.0 ? 1.0 : -1.0); float2 d = float2(v.x - mid, v.y - 3.5 * unitSize); float go = 1.0 - exp(-2.6 * tt);
            float y1 = max(3.5 * unitSize + (1.2 + 2.6 * lh) * tt - 5.5 * tt * tt, ground + 0.3);
            p = float3(mid + X * 0.9 * go + d.x * cos(a) - d.y * sin(a), y1 + d.x * sin(a) + d.y * cos(a), v.z - go * (5.0 + 6.0 * lh)); if (t > 1.3) { p = float3(mid, ground - 1.0, 0.0); } placed = true;
        } else if (k == 21) {                                           // comes apart into slow points of light
            float tt = max(0.0, t - 0.5 * h1); float e = min(1.0, tt * 3.0); o.x = sin(tt * 3.0 + h2 * 6.28) * 0.55 * e + (h3 - 0.5) * 1.6 * tt; o.y = tt * (0.5 + 1.1 * h2) + sin(tt * 4.0 + h3 * 6.28) * 0.18 * e; o.z = -tt * h3;
            s = mix(1.0, 0.38, e) * (1.0 - smoothstep(1.05, 1.42, t)) * (0.75 + 0.25 * sin(t * 9.0 + h1 * 6.28));
        } else {                                                        // squashed flat, then puffs away
            float e = smoothstep(0.05, 0.2, t); float back = 0.12 * sin(min(1.0, max(0.0, t - 0.2) * 4.0) * 3.14); float tall = 1.0 - 0.9 * e + back; float tt = max(0.0, t - 0.5 - 0.25 * h1);
            p = float3(v.x + (wordX + v.x) * 0.12 * e, (v.y + wordY - ground - wordY) * tall + ground, v.z * (1.0 + e)); p.y += tt * tt * 1.6; p.x += side * tt * 1.4 * h2; p = mix(p, float3(c.x, p.y, 0.0), smoothstep(0.0, 0.5, tt) * 0.0);
            if (tt > 0.45) { p = float3(c.x, ground, 0.0); } placed = true;
        }
        _geometry.position.xyz = placed ? p : c + q * s + o;
    }
    """
    static func set(_ m: SCNMaterial, _ v: [String: Double]) { for (k, x) in v { m.setValue(NSNumber(value: Float(x)), forKey: k) } }
    static let still: [String: Double] = ["leaving": -1, "kind": 0, "unitSize": 0.09, "wordX": 0, "wordY": 0, "ground": 0, "halfWidth": 3, "flip": 1, "holeY": 2, "sweep": -9]
}

/// A normal portal that appears out of nowhere beside a line, turned towards the words, then follows them from first to last and swallows them.
final class Mouth {
    let root = SCNNode(); private let gate = Models.netherPortal(); private var sparks: [SCNNode] = []
    static let height = 2.5                                            // middle of the opening
    var x = 0.0, half = 3.0, scale = 1.0, lift = 0.0                               // the line it is after: where, half its width, its size
    /// Where the portal is along the line, in the line's own units.
    func sweep(_ age: Double) -> Double { let e = min(1, max(0, (age - 0.3) / 1.1)), k = 0.5 * e + 0.5 * e * e * (3 - 2 * e), a = -half - 1.4 / scale; return a + (half + 0.5 / scale - a) * k }
    init() {
        root.isHidden = true; gate.0.position = SCNVector3(-0.5, -1.5, 0); root.addChildNode(gate.0); root.eulerAngles.y = .pi / 3
        let m = [NSColor(srgbRed: 0.85, green: 0.45, blue: 1, alpha: 1), NSColor(srgbRed: 0.55, green: 0.15, blue: 0.95, alpha: 1)].map { Atlas.material($0) }
        sparks = (0..<34).map { i in let b = SCNBox(width: 0.13, height: 0.13, length: 0.13, chamferRadius: 0); b.materials = [m[i % 2]]; let n = SCNNode(geometry: b); root.addChildNode(n); return n }
    }
    func update(_ age: Double, _ clock: Double) {
        let k = min(pop(min(1, age / 0.3)), 1 - ease((age - 1.45) / 0.25)); root.isHidden = k < 0.02; root.scale = SCNVector3(k, k, k); root.position = SCNVector3(x, Mouth.height + lift, sweep(age) * scale)
        let f = Int(clock * 30) % 32; gate.1.diffuse.contentsTransform = SCNMatrix4Translate(SCNMatrix4MakeScale(1, 1.0 / 32, 1), 0, CGFloat(f) / 32, 0)
        for (i, n) in sparks.enumerated() {
            let u = (age * 1.5 + hash(i, 401)).truncatingRemainder(dividingBy: 1), a = hash(i, 402) * 2 * .pi + u * u * 4, r = (1 - u * u) * (1.3 + hash(i, 403) * 1.6)
            n.position = SCNVector3(-(1 - u) * (1.2 + 2.6 * hash(i, 404)), sin(a) * r, cos(a) * r); let z = 1.6 - u; n.scale = SCNVector3(z, z, z); n.eulerAngles = SCNVector3(a, a * 2, 0)
        }
    }
}

private func chance(_ a: Int, _ b: Int, _ c: Int = 0) -> Double { hash(a, b, c) }
private func shuffled(_ a: Int, _ b: Int) -> [Breaking] { Breaking.allCases.sorted { hash($0.rawValue, a, b) < hash($1.rawValue, a, b) } }

/// What the overlay needs to know about the walk right now.
final class Trip { var purple = 0.0, black = 0.0, hearts = 10, hurt = 0.0, toast: Stage?, toastAge = 0.0, line = 0, progress = 0.0, chat: String?, chatFade = 1.0 }

/// Hearts, hunger, hotbar and the experience bar (which shows how far the song is).
struct GameHUD: View {
    static let art: [String: CGImage] = {
        var o: [String: CGImage] = [:]
        for n in ["hud/hotbar", "hud/hotbar_selection", "hud/heart/container", "hud/heart/full", "hud/food_empty", "hud/food_full", "hud/experience_bar_background", "hud/experience_bar_progress", "hud/crosshair", "toast/advancement"] { o[n] = GameFiles.read("gui/sprites/" + n)?.image }
        for n in items + Stage.allCases.map(\.toast.1) { o[n] = GameFiles.read(n)?.image }
        return o
    }()
    static let items = ["item/music_disc_cat", "item/diamond_sword", "item/diamond_pickaxe", "item/golden_apple", "item/ender_pearl", "item/flint_and_steel", "item/ender_eye", "item/firework_rocket", "item/elytra"]
    var trip: Trip; var u: CGFloat
    func pic(_ n: String, _ w: CGFloat, _ h: CGFloat) -> some View { Group { if let i = GameHUD.art[n] { Image(decorative: i, scale: 1).interpolation(.none).resizable() } else { Color.clear } }.frame(width: w * u, height: h * u) }
    var body: some View {
        VStack(spacing: u) {
            HStack(spacing: 0) {
                ZStack(alignment: .leading) { ForEach(0..<10, id: \.self) { i in ZStack { pic("hud/heart/container", 9, 9); if i < trip.hearts { pic("hud/heart/full", 9, 9) } }.offset(x: CGFloat(i) * 8 * u) } }.frame(width: 81 * u, alignment: .leading)
                Spacer(minLength: 0)
                ZStack(alignment: .leading) { ForEach(0..<10, id: \.self) { i in ZStack { pic("hud/food_empty", 9, 9); pic("hud/food_full", 9, 9) }.offset(x: CGFloat(i) * 8 * u) } }.frame(width: 81 * u, alignment: .leading)
            }.frame(width: 182 * u)
            ZStack(alignment: .leading) {
                pic("hud/experience_bar_background", 182, 5)
                pic("hud/experience_bar_progress", 182, 5).mask(alignment: .leading) { Rectangle().frame(width: 182 * u * min(1, max(0, trip.progress))) }
            }.overlay { if trip.line > 0 { let i = Letters.image([("\(trip.line)", [0.5, 1, 0.13])]); Image(decorative: i, scale: 1).interpolation(.none).resizable().frame(width: CGFloat(i.width) * u, height: CGFloat(i.height) * u).offset(y: -5 * u) } }
            ZStack(alignment: .leading) {
                pic("hud/hotbar", 182, 22)
                ForEach(GameHUD.items.indices, id: \.self) { i in pic(GameHUD.items[i], 16, 16).offset(x: CGFloat(3 + i * 20) * u) }
                pic("hud/hotbar_selection", 24, 23).offset(x: -u)
            }
        }
    }
}
struct Toast: View {
    var stage: Stage; var age: Double; var u: CGFloat
    var body: some View {
        let s = min(ease(age / 0.5), 1 - ease((age - 4.5) / 0.5))
        ZStack(alignment: .topLeading) {
            if let b = GameHUD.art["toast/advancement"] { Image(decorative: b, scale: 1).interpolation(.none).resizable() } else { Color(white: 0.13) }
            if let i = GameHUD.art[stage.toast.1] { Image(decorative: i, scale: 1).interpolation(.none).resizable().frame(width: 16 * u, height: 16 * u).offset(x: 8 * u, y: 8 * u) }
            text("Advancement Made!", [1, 1, 0.33]).offset(x: 30 * u, y: 7 * u); text(stage.toast.0, .one).offset(x: 30 * u, y: 18 * u)
        }.frame(width: 160 * u, height: 32 * u).offset(x: (1 - s) * 165 * u)
    }
    func text(_ t: String, _ c: SIMD3<Double>) -> some View { let i = Letters.image([(t, c)]), k = min(1, 124 / CGFloat(i.width)); return Image(decorative: i, scale: 1).interpolation(.none).resizable().frame(width: CGFloat(i.width) * u * k, height: CGFloat(i.height) * u * k) }
}
