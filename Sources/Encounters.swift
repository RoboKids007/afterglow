import SceneKit

/// Something that happens beside the path. Everything is worked out from how far he still has to walk, so skipping around in a song always looks right.
struct Encounter {
    enum Kind: CaseIterable { case creeper, ghast, skeleton, tree, golem, diamonds, hello; var isPlayer: Bool { [.tree, .golem, .diamonds, .hello].contains(self) } }
    var kind: Kind, stage: Stage, x: Double, side: Double, leg: Int, at = 0.0, pace = 4.317, base = 0.0          // `at` = the moment he is level with it
    var z: Double { side * (stage == .fortress ? 4 : 5) }
    /// Seconds before he walks past at which the ground breaks.
    var boom: Double? { kind == .creeper ? -2 : kind == .ghast ? -2.3 : nil }

    /// One or two moments in each place; a player turns up only now and then.
    static func plan(_ places: [Leg], _ legs: [Leg], seed: Int, mood: Mood = Mood()) -> [Encounter] {
        var out: [Encounter] = [], sinceEgg = Int(hash(seed % 997, 101) * 4), eggs = 0
        for (i, l) in places.enumerated() where l.stage != .dragon && !l.stage.boat {
            let long = l.t1 - l.t0, spots = long > 25 || (long > 17 && mood.feel(l.t0).angry > 0.3) || (long > 21 && hash(i, seed % 997, 103) < 0.5) ? [0.42, 0.82] : [0.6]
            for f in spots {
                let r = hash(out.count, seed % 997, 104), v = mood.feel(l.t0 + long * f), roll = hash(i, seed % 997, 107 + Int(f * 100)), kind: Kind
                if roll < max(v.sad * 0.6, v.calm * 0.8) { continue }                          // sad: mostly on his own
                if sinceEgg >= 3 + Int(hash(eggs, seed % 997, 106) * 3) || (l.stage == .endCity && sinceEgg >= 2) || (l.stage.world != 1 && roll < v.happy * 0.7) {          // happy: friends instead of monsters
                    let jobs: [Kind] = [.plains: [.tree, .golem], .desert: [.golem, .diamonds], .snow: [.tree, .diamonds], .wild: [.tree, .golem, .diamonds, .hello], .stronghold: [.diamonds, .hello]][l.stage] ?? [.hello]
                    kind = jobs[Int(hash(eggs, seed % 997, 105) * 0.999 * Double(jobs.count))]; eggs += 1; sinceEgg = 0
                } else {
                    sinceEgg += 1
                    switch l.stage {
                    case .plains: kind = .creeper
                    case .desert: kind = r < 0.5 ? .creeper : .skeleton
                    case .snow: kind = .skeleton
                    case .wild: kind = r < 0.55 ? .creeper : .skeleton
                    case .nether, .fortress: kind = .ghast
                    case .stronghold: kind = r < 0.5 ? .creeper : .skeleton
                    default: continue
                    }
                }
                let t = l.t0 + long * f, k = legs.lastIndex { $0.t0 <= t } ?? 0, g = legs[k], x = (g.x0 + (t - g.t0) * g.pace).rounded()
                out.append(Encounter(kind: kind, stage: l.stage, x: x, side: r * 7 - floor(r * 7) < 0.5 ? -1 : 1, leg: k, at: g.t0 + (x - g.x0) / g.pace, pace: g.pace))
            }
        }
        return out
    }
}

/// A person-shaped figure with bending elbows and knees.
final class Rig {
    let root = SCNNode(), upper = SCNNode(), head = SCNNode(), body = SCNNode(), armR = SCNNode(), armL = SCNNode(), legR = SCNNode(), legL = SCNNode(), elbowR = SCNNode(), elbowL = SCNNode(), kneeR = SCNNode(), kneeL = SCNNode()
    init(thin: Bool = false) {
        let up = 12.0 / 16, leg = thin ? 2.0 : 1.9
        upper.position = SCNVector3(0, up, 0); root.addChildNode(upper)
        for (n, x, y) in [(head, 0.0, 12.0), (body, 0, 12), (armR, 5, 10), (armL, -5, 10)] { n.position = SCNVector3(x / 16, y / 16, 0); upper.addChildNode(n) }
        for (n, x) in [(legR, leg), (legL, -leg)] { n.position = SCNVector3(x / 16, up, 0); root.addChildNode(n) }
        for (n, p) in [(elbowR, armR), (elbowL, armL)] { n.position = SCNVector3(0, -4.0 / 16, 0); p.addChildNode(n) }
        for (n, p) in [(kneeR, legR), (kneeL, legL)] { n.position = SCNVector3(0, -6.0 / 16, 0); p.addChildNode(n) }
    }
    /// One box in the game's own numbers (y down); `cut` picks some of its rows.
    static func box(_ s: Pixels, _ u: Int, _ v: Int, _ w: Int, _ h: Int, _ d: Int, _ ox: Double, _ oy: Double, _ oz: Double, grow g: Double, cut: Range<Int>? = nil) -> SCNNode {
        let r = cut ?? 0..<h, n = r.count
        func face(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ light: CGFloat) -> SCNMaterial {
            let m = Atlas.material(s.image.cropping(to: CGRect(x: x, y: y, width: w, height: h)) ?? s.image)
            m.multiply.contents = NSColor(white: light, alpha: 1); m.shaderModifiers = [.fragment: "if (_surface.diffuse.a < 0.1) { discard_fragment(); }"]; return m
        }
        let b = SCNBox(width: (CGFloat(w) + 2 * g) / 16, height: (CGFloat(n) + 2 * g) / 16, length: (CGFloat(d) + 2 * g) / 16, chamferRadius: 0), y = v + d + r.lowerBound
        b.materials = [face(u + d, y, w, n, 0.85), face(u + d + w, y, d, n, 0.65), face(u + 2 * d + w, y, w, n, 0.85), face(u, y, d, n, 0.65), r.lowerBound > 0 ? face(u + d, y, w, d, 1) : face(u + d, v, w, d, 1), r.upperBound < h ? face(u + d, y + n - d, w, d, 0.5) : face(u + d + w, v, w, d, 0.5)]          // a limb cut at the joint shows what is next to the cut, not the shoulder or the sole
        let node = SCNNode(geometry: b); node.eulerAngles.y = .pi
        node.position = SCNVector3(-(ox + Double(w) / 2) / 16, -(oy + Double(r.lowerBound) + Double(n) / 2) / 16, (oz + Double(d) / 2) / 16); return node
    }
    func limb(_ top: SCNNode, _ low: SCNNode, _ s: Pixels, _ u: Int, _ v: Int, _ w: Int, _ d: Int, _ ox: Double, _ oy: Double, _ oz: Double, grow: Double, only: Int = 0) {
        if only != 2 { top.addChildNode(Rig.box(s, u, v, w, 12, d, ox, oy, oz, grow: grow, cut: 0..<6)) }
        let b = Rig.box(s, u, v, w, 12, d, ox, oy, oz, grow: grow - (grow > 0 ? 0.02 : 0), cut: 6..<12); b.position.y -= low.position.y; low.addChildNode(b)
    }
    func skin(_ s: Pixels) {
        head.addChildNode(Rig.box(s, 0, 0, 8, 8, 8, -4, -8, -4, grow: 0)); head.addChildNode(Rig.box(s, 32, 0, 8, 8, 8, -4, -8, -4, grow: 0.5))
        body.addChildNode(Rig.box(s, 16, 16, 8, 12, 4, -4, 0, -2, grow: 0))
        limb(armR, elbowR, s, 40, 16, 4, 4, -3, -2, -2, grow: 0); limb(armL, elbowL, s, 32, 48, 4, 4, -1, -2, -2, grow: 0)
        limb(legR, kneeR, s, 0, 16, 4, 4, -2, 0, -2, grow: 0); limb(legL, kneeL, s, 16, 48, 4, 4, -2, 0, -2, grow: 0)
        // Seen from above, the plain tops of the legs get the same cloth as their fronts.
        for (n, u, v) in [(legR, 4, 20), (legL, 20, 52)] { if let g = n.childNodes.last(where: { $0.geometry != nil })?.geometry, let c = s.image.cropping(to: CGRect(x: u, y: v, width: 4, height: 4)) { g.materials[4].diffuse.contents = c } }
    }
    func bones(_ s: Pixels) {
        head.addChildNode(Rig.box(s, 0, 0, 8, 8, 8, -4, -8, -4, grow: 0)); body.addChildNode(Rig.box(s, 16, 16, 8, 12, 4, -4, 0, -2, grow: 0))
        for (a, b) in [(armR, elbowR), (armL, elbowL)] { limb(a, b, s, 40, 16, 2, 2, -1, -2, -1, grow: 0) }
        for (a, b) in [(legR, kneeR), (legL, kneeL)] { limb(a, b, s, 0, 16, 2, 2, -1, 0, -1, grow: 0) }
    }
    func cloak(_ s: Pixels) {       // the stray's rags, same shape as thick clothes
        head.addChildNode(Rig.box(s, 0, 0, 8, 8, 8, -4, -8, -4, grow: 0.25)); body.addChildNode(Rig.box(s, 16, 16, 8, 12, 4, -4, 0, -2, grow: 0.25))
    }
    func armour(_ outer: Pixels, _ inner: Pixels) {
        head.addChildNode(Rig.box(outer, 0, 0, 8, 8, 8, -4, -8, -4, grow: 1)); body.addChildNode(Rig.box(outer, 16, 16, 8, 12, 4, -4, 0, -2, grow: 1.01))
        body.addChildNode(Rig.box(inner, 16, 16, 8, 12, 4, -4, 0, -2, grow: 0.5))
        for (a, b, x) in [(armR, elbowR, -3.0), (armL, elbowL, -1)] { limb(a, b, outer, 40, 16, 4, 4, x, -2, -2, grow: 1) }
        for (a, b) in [(legR, kneeR), (legL, kneeL)] { limb(a, b, inner, 0, 16, 4, 4, -2, 0, -2, grow: 0.5); limb(a, b, outer, 0, 16, 4, 4, -2, 0, -2, grow: 1, only: 2) }
    }
    func rest(_ clock: Double) {
        for n in [upper, head, body, armR, armL, legR, legL, elbowR, elbowL, kneeR, kneeL] { n.eulerAngles = SCNVector3Zero }
        armR.eulerAngles.z = CGFloat(0.06 + sin(clock * 1.7) * 0.03); armL.eulerAngles.z = -armR.eulerAngles.z; elbowR.eulerAngles.x = 0.2; elbowL.eulerAngles.x = 0.2
        root.position.y = 0
    }
    /// How far a bump at `c` has risen at `p`, on a circle of length 1.
    private static func bump(_ p: Double, _ c: Double, _ w: Double) -> Double { var d = abs(p - c); d = min(d, 1 - d); return d < w ? 0.5 + 0.5 * cos(d / w * .pi) : 0 }
    /// The whole body in motion. `n` counts steps, `run` goes from 0 (walking) to 1 (running), `a` from standing still to full stride.
    func move(_ n: Double, run: Double, amount a: Double, turn: Double = 0, style: Double = 0) {
        func mix(_ w: Double, _ r: Double) -> Double { (w + (r - w) * run) * a }
        let made = Clip.ready; var low = 0.0, lean = 0.05
        /// The two animators' versions of one track, blended by style and by speed. Their angles are degrees, tipping backwards when positive.
        func clip(_ k: String) -> SIMD3<Double> {
            let q = n / 2; func two(_ c: [Clip]) -> SIMD3<Double> { style < 0.001 ? c[0].at(k, q) : style > 0.999 ? c[1].at(k, q) : c[0].at(k, q) * (1 - style) + c[1].at(k, q) * style }
            return run < 0.001 ? two(Clip.walks) : run > 0.999 ? two(Clip.runs) : two(Clip.walks) * (1 - run) + two(Clip.runs) * run
        }
        let deg = Double.pi / 180, chest = made ? clip("torso.rotation") * deg * a : .zero; if made { lean = chest.x }
        for (leg, knee, arm, elbow, off, s) in [(legR, kneeR, armR, elbowR, 0.0, 1.0), (legL, kneeL, armL, elbowL, 0.5, -1)] {
            let p = (n / 2 + off) - floor(n / 2 + off), c = cos(2 * .pi * p), q = cos(2 * .pi * (p - 0.04))                 // 0 = this heel touches down
            var hip = mix(0.06 + 0.5 * c, 0.3 + 0.86 * c + 0.12 * cos(4 * .pi * p)), bend = mix(0.08 + 1.0 * Rig.bump(p, 0.7, 0.28) + 0.22 * Rig.bump(p, 0.12, 0.14), 0.3 + 1.55 * Rig.bump(p, 0.68, 0.32) + 0.3 * Rig.bump(p, 0.15, 0.15))
            if made { let side = s > 0 ? "right" : "left"; hip = (-clip(side + "Leg.rotation").x * deg + max(0, clip(side + "Leg.position").y) * 0.06) * a }          // where they lift the whole leg, he lifts his knee
            leg.eulerAngles = SCNVector3(hip, 0, s * 0.02); knee.eulerAngles.x = CGFloat(-bend)
            arm.eulerAngles = SCNVector3(mix(-0.5 * q, 0.1 - 0.95 * q), 0, s * mix(0.07, 0.16)); elbow.eulerAngles.x = CGFloat(0.12 + mix(0.22 - 0.18 * q, 1.45 - 0.25 * q))
            if made { let v = clip(s > 0 ? "rightArm.rotation" : "leftArm.rotation") * deg * a; arm.eulerAngles = SCNVector3(-v.x + lean, 0, v.z + s * 0.03); elbow.eulerAngles.x = CGFloat(0.12 + mix(0.22 - 0.18 * q, 1.1 - 0.35 * q)) }
            low = max(low, (cos(hip) + cos(hip - bend)) * 6 / 16)
        }
        let p = n / 2 - floor(n / 2), twist = cos(2 * .pi * p), bounce = abs(sin(.pi * n))
        upper.eulerAngles = SCNVector3(-mix(0.05 + 0.02 * bounce, 0.34 + 0.05 * bounce), mix(0.1, 0.24) * twist, mix(0.03, 0.06) * sin(2 * .pi * p) + turn)
        if made { upper.eulerAngles = SCNVector3(-lean - 0.02 * bounce * a, -chest.y, chest.z + turn); head.eulerAngles = SCNVector3(lean * 0.9, chest.y, -chest.z - turn * 0.6) }
        else { head.eulerAngles = SCNVector3(mix(0.05, 0.3), -mix(0.1, 0.24) * twist, -turn * 0.6) }                                 // eyes stay on the road
        root.position.y += CGFloat(low - 0.75 + mix(0, 0.13) * pow(abs(sin(.pi * (n - (made ? 0.16 : 0)))), 1.4))                                           // the lower foot is on the ground, except in the air between running steps
    }
    /// Sitting and rowing: reach forward, lean back into the pull. `p` is the angle of the oars.
    func row(_ p: Double) {
        let pull = sin(p), dip = cos(p)
        upper.eulerAngles = SCNVector3(0.1 - 0.24 * pull, 0, 0); head.eulerAngles = SCNVector3(-0.05 + 0.18 * pull, 0, 0)
        for (arm, elbow, leg, knee, s) in [(armR, elbowR, legR, kneeR, 1.0), (armL, elbowL, legL, kneeL, -1)] {
            arm.eulerAngles = SCNVector3(0.95 + 0.42 * pull + 0.16 * dip, 0, s * (0.42 - 0.12 * pull)); elbow.eulerAngles = SCNVector3(0.75 - 0.6 * pull, 0, 0)
            leg.eulerAngles = SCNVector3(1.42, 0, s * 0.14); knee.eulerAngles.x = CGFloat(-0.35 + 0.12 * pull)
        }
    }
    /// Legs at a moment of the stride: `swing` 1 = right leg furthest forward, `lift` = how far the leg coming through is off the ground.
    func step(_ swing: Double, right: Double, left: Double, amount a: Double) {
        legR.eulerAngles.x = CGFloat(0.52 * swing * a); legL.eulerAngles.x = CGFloat(-0.52 * swing * a)
        kneeR.eulerAngles.x = CGFloat(-(0.08 + 0.95 * right) * a); kneeL.eulerAngles.x = CGFloat(-(0.08 + 0.95 * left) * a)
    }
}

/// Walks and runs made by Malfu and McVader (MIT License, see Animations/CREDITS.txt), read from the app's own folder.
final class Clip {
    static let walks = [Clip("malfu-walking", 0.5, 1), Clip("mcvader-walking", 1.0 / 3, 2)].compactMap { $0 }, runs = [Clip("malfu-running", 0.5, 1), Clip("mcvader-running", 0, 1)].compactMap { $0 }
    static let ready = walks.count == 2 && runs.count == 2
    private var tracks: [String: [(t: Double, v: SIMD3<Double>)]] = [:]; private let offset: Double, cycles: Double      // `offset` = where the right heel lands
    init?(_ name: String, _ offset: Double, _ cycles: Double) {
        self.offset = offset; self.cycles = cycles
        guard let u = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Animations"), let d = try? Data(contentsOf: u), let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let a = (j["animations"] as? [String: Any])?.values.first as? [String: Any], let long = a["animation_length"] as? Double, let bones = a["bones"] as? [String: [String: Any]] else { return nil }
        for (b, cs) in bones { for (c, any) in cs {
            guard let keys = any as? [String: Any] else { continue }
            tracks["\(b).\(c)"] = keys.compactMap { k, v in guard let t = Double(k), t < long - 0.001, let q = (v as? [String: Any])?["vector"] as? [Double], q.count == 3 else { return nil }; return (t / long, SIMD3(q[0], q[1], q[2])) }.sorted { $0.t < $1.t }
        } }
    }
    /// The value of one track at stride position `p`, moving smoothly through the author's keys and never past them.
    func at(_ track: String, _ p: Double) -> SIMD3<Double> {
        guard let k = tracks[track], !k.isEmpty else { return .zero }; if k.count == 1 { return k[0].v }
        let raw = p / cycles + offset, x = raw - floor(raw), n = k.count, i = (k.lastIndex { $0.t <= x } ?? -1)
        func near(_ i: Int) -> (t: Double, v: SIMD3<Double>) { let w = Int(floor(Double(i) / Double(n))), q = k[i - w * n]; return (q.t + Double(w), q.v) }
        let a = near(i - 1), b = near(i), c = near(i + 1), d = near(i + 2), h = c.t - b.t, u = (x - b.t) / h
        func slope(_ l: (t: Double, v: SIMD3<Double>), _ m: (t: Double, v: SIMD3<Double>), _ r: (t: Double, v: SIMD3<Double>)) -> SIMD3<Double> {
            let s0 = (m.v - l.v) / (m.t - l.t), s1 = (r.v - m.v) / (r.t - m.t); var o = SIMD3<Double>.zero
            for j in 0..<3 where s0[j] * s1[j] > 0 { o[j] = 2 * s0[j] * s1[j] / (s0[j] + s1[j]) }; return o
        }
        let u2 = u * u, u3 = u2 * u, m0 = slope(a, b, c) * h, m1 = slope(b, c, d) * h
        let w0: Double = 2 * u3 - 3 * u2 + 1, w1: Double = u3 - 2 * u2 + u, w2: Double = 3 * u2 - 2 * u3, w3: Double = u3 - u2
        var o = SIMD3<Double>.zero
        for j in 0..<3 { let e: Double = b.v[j] * w0 + m0[j] * w1, f: Double = c.v[j] * w2 + m1[j] * w3; o[j] = e + f }
        return o
    }
}

/// An oak boat, built from the game's own sizes, with working oars and splashes.
final class Boat {
    let root = SCNNode(); private var oars: [(SCNNode, Double)] = [], drops: [SCNNode] = []
    init() {
        guard let s = GameFiles.read("entity/boat/oak") else { return }
        let hull = SCNNode(); hull.position.y = 0.375; root.addChildNode(hull)
        func part(_ to: SCNNode, _ u: Int, _ v: Int, _ w: Int, _ h: Int, _ d: Int, _ x: Double, _ y: Double, _ z: Double) {
            let n = Models.box(s, u, v, w, h, d); n.eulerAngles.y = .pi; n.position = SCNVector3((x + Double(w) / 2) / 16, -(y + Double(h) / 2) / 16, (z + Double(d) / 2) / 16); to.addChildNode(n)
        }
        func joint(_ x: Double, _ y: Double, _ z: Double, _ rx: Double, _ ry: Double) -> SCNNode { let n = SCNNode(); n.position = SCNVector3(x / 16, -y / 16, z / 16); n.eulerAngles = SCNVector3(-rx, ry, 0); hull.addChildNode(n); return n }
        part(joint(0, 3, 1, .pi / 2, 0), 0, 0, 28, 16, 3, -14, -9, -3)
        part(joint(-15, 4, 4, 0, .pi * 1.5), 0, 19, 18, 6, 2, -13, -7, -1); part(joint(15, 4, 0, 0, .pi / 2), 0, 27, 16, 6, 2, -8, -7, -1)
        part(joint(0, 4, -9, 0, .pi), 0, 35, 28, 6, 2, -14, -7, -1); part(joint(0, 4, 9, 0, 0), 0, 43, 28, 6, 2, -14, -7, -1)
        for (v, z) in [(0, 9.0), (20, -9)] { let j = joint(3, -5, z, 0, 0); part(j, 62, v, 2, 2, 18, -1, 0, -5); part(j, 62, v, 1, 6, 7, -1.001, -3, 8); oars.append((j, z > 0 ? 1 : -1)) }
        let m = Atlas.material(NSColor(srgbRed: 0.75, green: 0.87, blue: 1, alpha: 1)); drops = (0..<18).map { _ in let b = SCNBox(width: 0.06, height: 0.06, length: 0.06, chamferRadius: 0); b.materials = [m]; let n = SCNNode(geometry: b); root.addChildNode(n); return n }
    }
    func row(_ p: Double, _ on: Double) {
        let x = -Double.pi / 3 + (Double.pi / 3 - 0.262) * (sin(-p) + 1) / 2, y = (-Double.pi / 4 + .pi / 2 * (sin(1 - p) + 1) / 2) * on
        for (j, s) in oars { j.simdOrientation = simd_quatf(angle: Float(s > 0 ? y : .pi - y), axis: [0, 1, 0]) * simd_quatf(angle: Float(-x), axis: [1, 0, 0]) }
        // Drops fly up where a blade has just gone in.
        let a = ((p - 2.4) / (2 * .pi) - floor((p - 2.4) / (2 * .pi))) * 1.5, n0 = Int(floor((p - 2.4) / (2 * .pi)))
        for (i, n) in drops.enumerated() { let s: Double = i % 2 == 0 ? 1 : -1; n.isHidden = a > 0.55 || on < 0.5; n.position = SCNVector3(0.2 - a * 1.5 + (hash(i, n0, 231) - 0.5) * (0.3 + a), 0.1 + (1.2 + 1.3 * hash(i, n0, 232)) * a - 4.9 * a * a, s * (1.45 + (hash(i, n0, 233) - 0.5) * (0.4 + a))) }
    }
}

/// Everyone and everything that can turn up. Made once and reused, because only one moment is near at a time.
final class Cast {
    let stage = SCNNode()
    private var rigs: [String: Rig] = [:], props: [String: SCNNode] = [:]
    private let puffs: [SCNNode], frames: [[SCNMaterial]], bits: [SCNNode], cracks: [SCNMaterial]
    init() {
        frames = [0.95, 0.75, 0.55].map { l in (0..<16).compactMap { i in GameFiles.read("particle/explosion_\(i)").map { let m = Atlas.material($0.image); m.multiply.contents = NSColor(white: l, alpha: 1); m.blendMode = .alpha; m.writesToDepthBuffer = false; return m } } }        // smoke in three greys
        cracks = (0..<10).compactMap { i in GameFiles.read("block/destroy_stage_\(i)").map { let m = Atlas.material($0.image); m.blendMode = .alpha; m.writesToDepthBuffer = false; return m } }
        puffs = (0..<16).map { _ in let n = SCNNode(geometry: SCNPlane(width: 1, height: 1)); n.constraints = [SCNBillboardConstraint()]; n.renderingOrder = 20; return n }
        bits = (0..<30).map { _ in SCNNode() }
        (puffs + bits).forEach { $0.isHidden = true; stage.addChildNode($0) }
    }
    /// Runs every scene once out of sight, so all pictures are already loaded when one is needed.
    static func rehearse() {
        let c = Cast(), t = Trip()
        for k in Encounter.Kind.allCases { for s in [Stage.plains, .desert, .snow, .nether] { for u in [-4.2, -2.6, -1.5] { _ = c.play(Encounter(kind: k, stage: s, x: 0, side: 1, leg: 0), u, u * 4, 1, t) } } }
    }
    // MARK: things
    private func rig(_ name: String) -> Rig {
        if let r = rigs[name] { return r }
        let r = Rig(thin: name != "player")
        if name == "player" {
            r.skin(GameFiles.read("entity/player/wide/alex") ?? Skin.sheet)
            if let o = GameFiles.read("entity/equipment/humanoid/netherite"), let i = GameFiles.read("entity/equipment/humanoid_leggings/netherite") { r.armour(o, i) }
            let tag = Cast.sign("Alex"); tag.position = SCNVector3(0, 2.45, 0); r.root.addChildNode(tag)
            for t in ["netherite_sword", "netherite_pickaxe"] { let i = Cast.item(t); i.name = t; i.position = SCNVector3(-0.06, -0.36, -0.02); i.eulerAngles.y = .pi / 2; r.elbowR.addChildNode(i) }
        } else {
            if let s = GameFiles.read("entity/skeleton/" + name) { r.bones(s) }; if name == "stray", let c = GameFiles.read("entity/skeleton/stray_overlay") { r.cloak(c) }
            for t in ["bow", "bow_pulling_2"] {
                let i = Cast.item(t), h = SCNNode(), k = Float(0.5).squareRoot(); i.position = SCNVector3(-5.0 / 16, -5.0 / 16, 0); h.name = t; h.addChildNode(i); h.position = SCNVector3(0, -0.45, 0)
                let ex = SIMD3<Float>(0, k, -k), ey = SIMD3<Float>(0, -k, -k); h.simdOrientation = simd_quatf(simd_float3x3(ex, ey, simd_cross(ex, ey))); r.elbowR.addChildNode(h)
            }
        }
        stage.addChildNode(r.root); rigs[name] = r; return r
    }
    private func prop(_ name: String, _ make: () -> SCNNode) -> SCNNode { if let n = props[name] { n.isHidden = false; return n }; let n = make(); stage.addChildNode(n); props[name] = n; return n }
    /// A flat game picture with one pixel of thickness, held at its handle.
    static func item(_ name: String) -> SCNNode {
        guard let p = GameFiles.read(name.contains("/") ? name : "item/" + name) else { return SCNNode() }
        var m = Mesh(); let u: Float = 1 / 16
        for y in 0..<16 { for x in 0..<16 where p[x, y].w > 100 {
            let q = p[x, y], lin = SIMD4<Float>(pow(Float(q.x) / 255, 2.2), pow(Float(q.y) / 255, 2.2), pow(Float(q.z) / 255, 2.2), 1), X = (Float(x) - 3) * u, Y = (Float(12 - y)) * u, first = m.c.count
            m.box(X, Y, -u / 2, u, u, .white); for i in first..<m.c.count { m.c[i] = SIMD4(m.c[i].x * lin.x, m.c[i].y * lin.y, m.c[i].z * lin.z, 1) }
        } }
        return SCNNode(geometry: m.geometry(Atlas.material(NSColor.white)))
    }
    static func sign(_ t: String) -> SCNNode {
        let i = Letters.image([(t, .one)]); var p = Pixels(w: i.width + 3, h: i.height + 2), s = p
        if let c = CGContext(data: nil, width: p.w, height: p.h, bitsPerComponent: 8, bytesPerRow: p.w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) {
            c.setFillColor(CGColor(gray: 0, alpha: 0.35)); c.fill(CGRect(x: 0, y: 0, width: p.w, height: p.h)); c.interpolationQuality = .none; c.draw(i, in: CGRect(x: 2, y: 1, width: i.width, height: i.height))
            if let d = c.makeImage() { let g = SCNPlane(width: CGFloat(p.w) / 34, height: CGFloat(p.h) / 34), m = Atlas.material(d); m.blendMode = .alpha; g.materials = [m]; let n = SCNNode(geometry: g); n.constraints = [SCNBillboardConstraint()]; n.renderingOrder = 21; return n }
        }
        s = p; p = s; return SCNNode()
    }
    private static func own(_ m: Models.Mob) -> SCNNode {
        let n = Models.mobs[m]?.clone() ?? SCNNode()
        n.enumerateHierarchy { c, _ in if let g = c.geometry?.copy() as? SCNGeometry { g.materials = g.materials.map { $0.copy() as! SCNMaterial }; c.geometry = g } }; return n
    }
    /// A tint added over everything a figure is made of: white for a fuse, red for a hit.
    private func glow(_ n: SCNNode, _ c: NSColor) { n.enumerateHierarchy { x, _ in x.geometry?.materials.forEach { $0.emission.contents = c } } }
    private func block(_ tex: String, _ fallback: Tile) -> SCNNode {
        let b = SCNBox(width: 1, height: 1, length: 1, chamferRadius: 0), i = GameFiles.read("block/" + tex)?.image, top = tex == "oak_log" ? GameFiles.read("block/oak_log_top")?.image : i
        b.materials = [0.8, 0.6, 0.8, 0.6, 1, 0.5].enumerated().map { k, l in let m = Atlas.material((k > 3 ? top : i) ?? NSColor.brown as Any); m.multiply.contents = NSColor(white: l, alpha: 1); return m }; return SCNNode(geometry: b)
    }
    static func ground(_ s: Stage) -> [Tile] { switch s { case .plains, .wild: return [.dirt, .dirt, .grassSide]; case .desert: return [.sand, .sandstone]; case .snow: return [.dirt, .snow]; case .nether: return [.rock]; case .fortress: return [.netherBrick]; case .stronghold: return [.stoneBrick, .crackedBrick]; default: return [.endStone] } }

    // MARK: effects
    private func boom(_ age: Double, _ x: Double, _ y: Double, _ z: Double, size: Double, count: Int = 16) {
        for (i, n) in puffs.enumerated() {
            let a = age - hash(i, 201) * 0.28 * size, f = Int(a / 0.5 * 16); guard i < count, a >= 0, f < frames[i % 3].count else { continue }
            n.isHidden = false; n.geometry!.materials = [frames[i % 3][f]]; let k = (1.1 + hash(i, 202)) * size * 1.3; n.scale = SCNVector3(k, k, k)
            n.position = SCNVector3(x + (hash(i, 203) - 0.5) * 3.4 * size, y + hash(i, 204) * 2.4 * size, z + (hash(i, 205) - 0.5) * 3.4 * size)
        }
    }
    private func debris(_ age: Double, _ e: Encounter, _ z: Double) {
        let tiles = Cast.ground(e.stage); guard age >= 0, age < 2.2 else { return }
        for (i, n) in bits.enumerated() {
            let name = "bit\(e.stage.rawValue)\(i % tiles.count)"
            if n.name != name { n.name = name; var m = Mesh(); let s: Float = 0.3; m.box(-s / 2, -s / 2, -s / 2, s, s, tiles[i % tiles.count]); n.geometry = m.geometry(Atlas.material) }
            // Thrown up and outward; pieces heading for the path are kept short so nothing reaches his face.
            let a = hash(i, 211) * 2 * .pi, v = 1.5 + hash(i, 212) * 3.5, up = 4.5 + hash(i, 213) * 5, vz = sin(a) * v, out = vz * e.side < 0 ? vz * 0.35 : vz, land = (up + (up * up + 24 * 0.5).squareRoot()) / 24, t = min(age, land)
            n.isHidden = false; let k = 1 - ease((age - 1.6) / 0.5); n.scale = SCNVector3(k, k, k)
            n.position = SCNVector3(cos(a) * v * t, 0.6 + up * t - 12 * t * t, z + out * t); n.eulerAngles = SCNVector3(t * 7 * hash(i, 214), t * 6, 0)
        }
    }
    private func drop(_ name: String, _ age: Double, _ x: Double, _ z: Double, _ clock: Double, small: Double = 0.5) {
        guard age > 0 else { return }
        let n = prop("drop" + name) { let h = SCNNode(); if name == "oak_log" { h.addChildNode(block("oak_log", .log)) } else { let i = Cast.item(name); i.position = SCNVector3(-5.0 / 16, -5.0 / 16, 0); h.addChildNode(i) }; return h }
        n.scale = SCNVector3(small, small, small); n.eulerAngles.y = CGFloat(clock * 1.4); n.position = SCNVector3(x, 0.32 + sin(clock * 2.2) * 0.07 + max(0, 0.7 - age * 3), z)
    }

    // MARK: the moment itself
    /// Returns how hard the view should shake.
    func play(_ e: Encounter?, _ t: Double, _ X: Double, _ clock: Double, _ trip: Trip) -> Double {
        stage.isHidden = e == nil; trip.chat = nil
        guard let e else { return 0 }
        rigs.values.forEach { $0.root.isHidden = true }; props.values.forEach { $0.isHidden = true }; (puffs + bits).forEach { $0.isHidden = true }
        let o = e.side, dx = X - e.x; stage.position = SCNVector3(e.x, e.base, 0)       // t: seconds until he is level with it, negative before
        func toward(_ x: Double, _ z: Double) -> CGFloat { CGFloat(atan2(-x, -z)) }                                 // models face -z
        var shake = 0.0
        switch e.kind {
        case .creeper:
            let b = e.boom!, age = t - b, n = prop("creeper") { Cast.own(.creeper) }, z = e.z + o * max(0, min(4, (b - 1.6 - t) * 1.6)), fuse = min(1, max(0, 1 + age / 1.5))
            n.isHidden = age >= 0; n.position = SCNVector3(0, 0, z); n.eulerAngles.y = toward(dx, -z)
            let k = 1 + pow(fuse, 4) * 0.35 + (fuse > 0 ? sin(age * 90) * 0.012 * fuse : 0); n.scale = SCNVector3(k, 1 + pow(fuse, 4) * 0.12, k)
            glow(n, fuse > 0 && Int((age + 10) * 8) % 2 == 0 ? NSColor(white: 0.55, alpha: 1) : .black)
            var j = 0.0; for c in n.childNodes where c.name == "leg" { c.eulerAngles.x = fuse > 0 ? 0 : CGFloat(sin(t * 9 + (j == 1 || j == 2 ? .pi : 0)) * 0.5); j += 1 }
            if age >= 0 { boom(age, 0, 0.3, e.z, size: 1.25); debris(age, e, e.z); shake = exp(-age * 4.5) * 0.045 * sin(age * 47) }
        case .ghast:
            let b = e.boom!, age = t - b, fire = b - 1.7, open = t > fire - 0.6 && t < fire + 0.5, g = SIMD3<Double>(9, 7 + sin(clock * 0.8) * 0.5, o * 13), m = SIMD3<Double>(8, 8.5, o * 11)
            let calm = prop("ghast") { Cast.own(.ghast) }, mad = prop("ghastmad") { let n = Cast.own(.ghast); if let s = GameFiles.read("entity/ghast/ghast_shooting") { n.childNodes.first?.childNodes.first?.childNodes.first?.geometry = Models.box(s, 0, 0, 16, 16, 16, k: 2).geometry }; return n }
            calm.isHidden = open; mad.isHidden = !open
            for n in [calm, mad] { n.position = SCNVector3(g.x, g.y, g.z); n.eulerAngles.y = toward(dx - g.x, -g.z); var j = 0.0; for c in n.childNodes where c.name == "leg" { c.eulerAngles.x = CGFloat(0.2 * sin(clock * 1.8 + j) + 0.25); j += 1 } }
            if t > fire, age < 0 {
                let f = (t - fire) / 1.7, n = prop("fireball") { let i = Cast.item("fire_charge"), h = SCNNode(); i.position = SCNVector3(-5.0 / 16, -5.0 / 16, 0); h.addChildNode(i); h.scale = SCNVector3(1.5, 1.5, 1.5); return h }
                let p = m + (SIMD3(0, 0.2, e.z) - m) * f; n.position = SCNVector3(p.x, p.y, p.z); n.eulerAngles = SCNVector3(clock * 5, -.pi / 2, 0)
            }
            if age >= 0 { boom(age, 0, 0.3, e.z, size: 1.1); debris(age, e, e.z); shake = exp(-age * 4.5) * 0.035 * sin(age * 47) }
        case .skeleton:
            let r = rig(e.stage == .snow ? "stray" : e.stage == .desert ? "parched" : "skeleton"), shots = [-5.0, -3.6, -2.2]; r.root.isHidden = false; r.rest(clock)
            r.root.position = SCNVector3(0, 0, e.z); r.root.eulerAngles.y = toward(dx, -e.z)
            let next = shots.first { $0 > t }, last = shots.last { $0 <= t }, pull = next.map { max(0, 1 - ($0 - t) / 0.9) } ?? 0, aim = min(1, max(0, (t + 7) / 0.5)) * (t > -1.4 ? max(0, 1 + (-1.4 - t) / 0.5) : 1)
            r.armR.eulerAngles = SCNVector3(1.5 * aim, 0, 0); r.armL.eulerAngles = SCNVector3((1.5 - 0.1 * pull) * aim, -0.55 * aim, 0); r.elbowR.eulerAngles.x = 0.2 * (1 - aim); r.elbowL.eulerAngles.x = CGFloat(0.2 + 0.9 * pull * aim)
            for n in r.elbowR.childNodes where n.name != nil { n.isHidden = (n.name == "bow") == (pull > 0.35) }
            r.head.eulerAngles.x = -0.06
            for (i, s) in shots.enumerated() where t > s && s <= (last ?? -99) {
                // Aimed at where he is about to be, and always a near miss across the path in front of him.
                let from = SIMD3<Double>(-0.5, 1.45, e.z - o * 0.5), gx = s * e.pace + 5.6 + Double(i) * 0.4, to = SIMD3<Double>(gx, 0.12, -o * (1.4 + Double(i) * 0.5)), f = min(1, (t - s) / 0.55), g = 0.5
                func at(_ f: Double) -> SIMD3<Double> { var p = from + (to - from) * f; p.y += g * 4 * f * (1 - f); return p }
                let p = at(f), d = at(min(1, f + 0.02)) - at(min(1, f + 0.02) - 0.02), n = prop("arrow\(i)") { Cast.arrow() }, stuck = t - s - 0.55
                n.position = SCNVector3(p.x, p.y, p.z); n.simdOrientation = simd_quatf(from: [1, 0, 0], to: simd_normalize(SIMD3<Float>(d))) * simd_quatf(angle: stuck > 0 ? Float(sin(stuck * 55) * 0.16 * exp(-stuck * 6)) : 0, axis: [0, 0, 1])
            }
        default:
            let r = rig("player"), done = -3.7, meet = min(1, max(0, (t - done - 0.35) / 0.45)), work = t < done; r.root.isHidden = false; r.rest(clock)
            for n in r.elbowR.childNodes where n.name != nil { n.isHidden = n.name != (e.kind == .diamonds ? "netherite_pickaxe" : "netherite_sword") || (e.kind == .tree && work) }     // trees are punched by hand, of course
            r.root.position = SCNVector3(0, 0, e.z); let job: CGFloat = e.kind == .hello ? toward(dx, -e.z) : toward(0.25, o); var turn = toward(dx, -e.z) - job
            while turn > .pi { turn -= 2 * .pi }; while turn < -.pi { turn += 2 * .pi }
            r.root.eulerAngles.y = job + turn * CGFloat(ease(meet))
            let beat = 0.42, s = ((t / beat) - floor(t / beat)), blow = sin(min(1, s * 1.5) * .pi)
            if work && e.kind != .hello { r.armR.eulerAngles = SCNVector3(0.7 + 1.1 * blow, -0.3 * blow, 0); r.elbowR.eulerAngles.x = CGFloat(0.5 - 0.4 * blow); r.body.eulerAngles.y = CGFloat(-0.12 * blow); r.legR.eulerAngles.x = -0.15; r.legL.eulerAngles.x = 0.18 }
            switch e.kind {
            case .tree:
                let stump = prop("stump") { block("oak_log", .log) }; stump.position = SCNVector3(0.25, 0.5, e.z + o * 1.35)
                let top = prop("tree") {                                          // everything above the block being punched; its foot is at 0
                    var m = Mesh(); for y in 0..<3 { m.block(-0.5, Float(y), -0.5, .log, top: .logTop) }
                    for dy in 0..<4 { let w = dy < 2 ? 2 : 1; for a in -w...w { for b in -w...w where !(abs(a) == w && abs(b) == w && (dy == 3 || hash(a, b, dy) < 0.5)) && !(a == 0 && b == 0 && dy < 2) { m.block(Float(a) - 0.5, Float(1 + dy), Float(b) - 0.5, .leaves, 0.85) } } }
                    return SCNNode(geometry: m.geometry(Atlas.material))
                }
                // Once the block is gone the tree drops onto its stump, falls over away from the path and is gone.
                let age = t - done, tip = min(1, max(0, (age - 0.12) / 0.85)), left = 1 - ease((age - 1.25) / 0.3)
                top.position = SCNVector3(0.25, 2 - min(1, max(0, age) / 0.12) * 1, e.z + o * 1.35); top.eulerAngles = SCNVector3(CGFloat(o * .pi / 2 * tip * tip), 0, 0); top.isHidden = left <= 0.01; let k = CGFloat(max(0.01, left)); top.scale = SCNVector3(k, k, k)
                if age > 1.25 { boom(age - 1.25, 0.25, 0.8, e.z + o * 3.4, size: 0.5, count: 9) }
                let log = prop("log") { block("oak_log", .log) }; log.position = SCNVector3(0.25, 1.5, e.z + o * 1.35); log.isHidden = !work
                crack(t, done, SCNVector3(0.25, 1.5, e.z + o * 1.35)); drop("oak_log", t - done, 0.5, e.z + o * 0.7, clock, small: 0.28); chip(t, beat, .log, work, 0.25, 1.5, e.z + o * 0.85)
                say(trip, t, "oh hi! just punching a tree")
            case .diamonds:
                let rock = prop("rock") { var m = Mesh(); for (x, y, z) in [(-1, 0, 0), (0, 0, 0), (1, 0, 0), (1, 1, 0), (-1, 0, 1), (0, 0, 1), (0, 1, 1), (1, 1, 1), (0, 2, 1), (1, 0, 1)] { m.block(Float(x) - 0.5, Float(y), Float(z) - 0.5, .stone) }; return SCNNode(geometry: m.geometry(Atlas.material)) }
                rock.position = SCNVector3(0.25, 0, e.z + o * 1.35); rock.scale = SCNVector3(1, 1, o); rock.geometry?.firstMaterial?.isDoubleSided = true
                let at = SCNVector3(0.25, 1.5, e.z + o * 1.35), ore = prop("ore") { block("diamond_ore", .stone) }; ore.position = at; ore.isHidden = !work
                crack(t, done, at); drop("diamond", t - done, 0.45, e.z + o * 0.6, clock); chip(t, beat, .stone, work, 0.25, 1.5, e.z + o * 0.85); say(trip, t, "hi!! look, DIAMONDS!")
            case .golem:
                let n = prop("golem") { Cast.golem() }, age = t - done, hit = work && s > 0.3 && s < 0.62; n.isHidden = age > 0.95
                n.position = SCNVector3(0.3, 0, e.z + o * (1.9 + (hit ? 0.08 : 0))); n.eulerAngles = SCNVector3(0, toward(0, -o), 0)
                let fall = ease(age / 0.55); n.simdOrientation = simd_quatf(angle: Float(toward(0, -o)), axis: [0, 1, 0]) * simd_quatf(angle: Float(fall * .pi / 2), axis: [0, 0, 1])
                glow(n, hit || age > 0 ? NSColor(srgbRed: 0.5, green: 0, blue: 0, alpha: 1) : .black)
                var j = 0.0; for c in n.childNodes where c.name == "arm" { c.eulerAngles.x = CGFloat(max(0, sin(t * 3.4 + j)) * 1.5 * (work ? 1 : 0)); j += .pi }
                if age > 0.8 { boom(age - 0.8, 0.3, 0.2, e.z + o * 1.9, size: 0.55, count: 9) }
                drop("iron_ingot", age - 0.9, 0.7, e.z + o * 1.3, clock); drop("block/poppy", age - 0.9, -0.3, e.z + o * 1.6, clock); say(trip, t, "hi! don't mind me, I needed iron")
            default:
                let bob = t > -6 && t < -3.4 && Int((t + 20) * 4.5) % 2 == 0           // the well-known crouching hello
                if bob { r.root.position.y = -0.12; r.upper.eulerAngles.x = -0.45; r.head.eulerAngles.x = 0.4; r.legR.eulerAngles.x = 0.25; r.kneeR.eulerAngles.x = -0.5; r.legL.eulerAngles.x = 0.25; r.kneeL.eulerAngles.x = -0.5 }
                say(trip, t, "hi! nice song :)")
            }
            if meet > 0 {                                                                 // faces him and waves, sword in the other hand's side
                let w = ease(min(1, meet * 1.5)); r.armL.eulerAngles = SCNVector3(0, 0, -(2.55 + sin(t * 11) * 0.12) * w); r.elbowL.eulerAngles = SCNVector3(0, 0, sin(t * 11) * 0.5 * w - 0.15); r.head.eulerAngles.z = CGFloat(0.1 * w)
            }
        }
        return shake
    }
    private func say(_ trip: Trip, _ t: Double, _ s: String) { if t > -3, t < 1.2 { trip.chat = "<Alex> " + s; trip.chatFade = min(1, (1.2 - t) / 0.4) } }
    private func crack(_ t: Double, _ done: Double, _ p: SCNVector3) {
        let k = 1 - (done - t) / 3.4; guard k > 0, k < 1, !cracks.isEmpty else { return }
        let n = prop("crack") { let b = SCNBox(width: 1.012, height: 1.012, length: 1.012, chamferRadius: 0), n = SCNNode(geometry: b); n.renderingOrder = 3; return n }; n.position = p; n.geometry!.materials = [cracks[min(cracks.count - 1, Int(k * 10))]]
    }
    /// Little pieces knocked off with every blow.
    private func chip(_ t: Double, _ beat: Double, _ tile: Tile, _ on: Bool, _ x: Double, _ y: Double, _ z: Double) {
        guard on else { return }; let a = (t / beat - floor(t / beat)) * beat - 0.14; guard a > 0 else { return }; let n0 = Int(floor(t / beat))
        for i in 0..<7 { let n = bits[i], name = "chip\(tile.rawValue)"; if n.name != name { n.name = name; var m = Mesh(); m.box(-0.05, -0.05, -0.05, 0.1, 0.1, tile); n.geometry = m.geometry(Atlas.material) }
            n.isHidden = false; n.scale = SCNVector3(1, 1, 1); n.position = SCNVector3(x + (hash(i, n0, 221) - 0.5) * 2.4 * (a + 0.2), y + (hash(i, n0, 222) - 0.2) * a * 3 - 9 * a * a, z + (hash(i, n0, 223) - 0.5) * a) }
    }
    static func arrow() -> SCNNode {
        let root = SCNNode(); guard let i = GameFiles.read("entity/projectiles/arrow")?.image.cropping(to: CGRect(x: 0, y: 0, width: 16, height: 5)) else { return root }
        let p = SCNPlane(width: 0.9, height: 0.28), m = Atlas.material(i); m.shaderModifiers = [.fragment: "if (_surface.diffuse.a < 0.1) { discard_fragment(); }"]; p.materials = [m]
        for a in [CGFloat.pi / 4, -.pi / 4] { let n = SCNNode(geometry: p); n.position.x = -0.38; n.eulerAngles.x = a; root.addChildNode(n) }; return root
    }
    static func golem() -> SCNNode {
        let root = SCNNode(); guard let s = GameFiles.read("entity/iron_golem/iron_golem") else { return root }
        func j(_ name: String, _ x: Double, _ y: Double, _ z: Double, _ bs: [(Int, Int, Int, Int, Int, Double, Double, Double, Double)]) {
            let n = SCNNode(); n.name = name; n.position = SCNVector3(-x / 16, (24 - y) / 16, z / 16); for b in bs { n.addChildNode(Rig.box(s, b.0, b.1, b.2, b.3, b.4, b.5, b.6, b.7, grow: b.8)) }; root.addChildNode(n)
        }
        j("head", 0, -7, -2, [(0, 0, 8, 10, 8, -4, -12, -5.5, 0), (24, 0, 2, 4, 2, -1, -5, -7.5, 0)])
        j("body", 0, -7, 0, [(0, 40, 18, 12, 11, -9, -2, -6, 0), (0, 70, 9, 5, 6, -4.5, 10, -3, 0.5)])
        j("arm", 0, -7, 0, [(60, 21, 4, 30, 6, -13, -2.5, -3, 0)]); j("arm", 0, -7, 0, [(60, 58, 4, 30, 6, 9, -2.5, -3, 0)])
        j("leg", -4, 11, 0, [(37, 0, 6, 16, 5, -3.5, -3, -3, 0)]); j("leg", 5, 11, 0, [(60, 0, 6, 16, 5, -3.5, -3, -3, 0)]); return root
    }
}
