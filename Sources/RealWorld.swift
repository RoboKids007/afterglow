import SceneKit

/// Pieces of real Minecraft worlds to walk through: the player's own saved one, and one generated just for this app (Nether and End included). Trees standing right in the way are left out of the picture; the save itself is never touched.
final class RealWorld {
    /// A straight stretch that can be walked (or rowed). `along` 0 runs east-west, 1 north-south; `a` is where it begins and `b` which row it is.
    struct Run { var along: Int, a: Int, b: Int, length: Int, boat: Bool, biome: Int }
    /// A stretch turned so that he walks towards +x: which way it faces and where his first step is.
    struct Site: Equatable { var turn: Int, x: Int, z: Int, x0: Int, boat: Bool, biome: String, dim = 0
        /// The end of an End walk is made level, with the portal home in it.
        var flat: ClosedRange<Int>?, level = 0, gate = 0
        func at(_ X: Int, _ Z: Int) -> (Int, Int) { let d = X - x0; switch turn { case 0: return (x + d, z + Z); case 1: return (x - Z, z + d); case 2: return (x - d, z - Z); default: return (x + Z, z - d) } }
        var hot: Bool { ["desert", "badlands", "savanna"].contains { biome.contains($0) } }
        var snowy: Bool { ["grove", "snow", "frozen", "ice", "jagged"].contains { biome.contains($0) } }
    }
    static var shared: RealWorld?, off = false, pick: String?          // pick: only this kind of land (for the checks)
    static var ready: RealWorld? { off ? nil : shared }
    private static var started = false

    let land: Surface, walks: [Run], boats: [Run], atlas: RealAtlas
    private var kept: [SIMD2<Int>: WorldFile.Chunk] = [:], order: [SIMD2<Int>] = []; private let lock = NSLock()

    /// Looks through the newest saved world once, in the background. Takes a second or two.
    static func wake(wait: Bool = false) {
        guard !started else { return }; started = true
        func go() { let w = RealWorld(Array(saves().lazy.compactMap { Surface.whole($0) }.prefix(1)) + made()); if wait { shared = w } else { DispatchQueue.main.async { shared = w } } }
        if wait { go() } else { DispatchQueue.global(qos: .utility).async(execute: go) }
    }
    static func saves() -> [URL] {
        let d = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/minecraft/saves"), fm = FileManager.default
        func date(_ u: URL) -> Date { (try? u.appendingPathComponent("level.dat").resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        return ((try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []).sorted { date($0) > date($1) }
            .flatMap { s in ["dimensions/minecraft/overworld/region", "region"].map { s.appendingPathComponent($0) } }.filter { fm.fileExists(atPath: $0.path) }
    }
    /// The places generated for this app, kept in its own folder.
    static func made() -> [Surface.Part] {
        let d = URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support/Afterglow/world")
        guard let j = (try? Data(contentsOf: d.appendingPathComponent("places.json"))).flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [[Any]] else { return [] }
        return j.compactMap { p in guard p.count == 5, let dim = p[0] as? String, let x = p[2] as? Int, let z = p[3] as? Int, let h = p[4] as? Int, h >= 128, h <= 1024 else { return nil }
            return Surface.Part(folder: d.appendingPathComponent(dim), rx: (x - h) >> 4, rz: (z - h) >> 4, w: h / 8, l: h / 8, dim: dim == "the_nether" ? 1 : dim == "the_end" ? 2 : 0) }
    }
    init?(_ parts: [Surface.Part]) {
        guard let s = Surface.read(parts) else { return nil }
        land = s; (walks, boats) = RealWorld.search(s); guard walks.count >= 20 else { return nil }
        atlas = RealAtlas(s.names)
    }

    /// Finds every straight stretch where each step is at most one block up or down, nothing solid is in the way, and the ground stays dry.
    static func search(_ s: Surface) -> ([Run], [Run]) {
        var walks: [Run] = [], boats: [Run] = []
        // How many unexplored chunks lie above and to the left of each chunk, so any rectangle can be asked about at once.
        let cw = s.w / 16 + 1, cl = s.l / 16 + 1; var gone = [Int](repeating: 0, count: cw * cl)
        for z in 1..<cl { for x in 1..<cw {
            let hole = s.seen[(z - 1) * (cw - 1) + x - 1] ? 0 : 1
            gone[z * cw + x] = hole + gone[(z - 1) * cw + x] + gone[z * cw + x - 1] - gone[(z - 1) * cw + x - 1]
        } }
        for along in 0...1 {
            let A = along == 0 ? s.w : s.l, B = along == 0 ? s.l : s.w, da = along == 0 ? 1 : s.w, db = along == 0 ? s.w : 1
            for b in stride(from: 46, to: B - 46, by: 2) {
                var run = 0, trees = 0, prev = 0, past: [Int] = [], sea = 0
                func end(_ a: Int) {
                    if run >= 90, Double(trees) < Double(run) * 0.35 { walks.append(Run(along: along, a: a - run, b: b, length: run, boat: false, biome: Int(s.biome[(a - run / 2) * da + b * db]))) }
                    run = 0; trees = 0; past = []
                }
                /// Explored land all round, so the edge of the world never comes into view.
                func inland(_ a: Int) -> Bool {
                    guard a >= 72, a < A - 72 else { return false }
                    let x = along == 0 ? a : b, z = along == 0 ? b : a, rx = along == 0 ? 72 : 44, rz = along == 0 ? 44 : 72
                    guard x >= rx, z >= rz, x + rx < s.w, z + rz < s.l else { return false }
                    let p = (x - rx) >> 4, q = ((x + rx) >> 4) + 1, u = (z - rz) >> 4, v = ((z + rz) >> 4) + 1
                    return gone[v * cw + q] - gone[u * cw + q] - gone[v * cw + p] + gone[u * cw + p] == 0
                }
                func dock(_ a: Int) { if sea >= 130 { boats.append(Run(along: along, a: a - sea, b: b, length: sea, boat: true, biome: Int(s.biome[(a - sea / 2) * da + b * db]))) }; sea = 0 }
                for a in 0..<A {
                    let j = a * da + b * db, h = Int(s.ground[j]), inside = inland(a), cave = s.dims.indices.contains(Int(s.biome[j])) && s.dims[Int(s.biome[j])] == 1; var ok = inside && s.ground[j] != Surface.none && s.water[j] == Surface.none && (run == 0 || abs(h - prev) <= 1), wood = 0
                    if ok, past.count >= 6, abs(h - past[past.count - 6]) > (cave ? 4 : 3) { ok = false }                     // no cliffs or long staircases
                    if ok { for o in -3...3 { let k = j + o * db, g = Int(s.ground[k]); if g < -900 || (cave ? o == 0 && Int(s.roof[k]) - h < 5 : g - h > (abs(o) <= 2 ? 1 : 2)) || (abs(o) <= 1 && s.water[k] != Surface.none) { ok = false; break }; if s.trunk[k] { wood += 1 } } }
                    if ok { run += 1; trees += wood; prev = h; past.append(h) } else { end(a) }
                    if inside, (-4...4).allSatisfy({ s.water[j + $0 * db] == 62 }) { sea += 1 } else { dock(a) }
                }
                end(A); dock(A)
            }
        }
        // Open sea all looks alike, so the boat keeps to water with a shore in sight.
        let near = boats.filter { r in stride(from: r.a, to: r.a + r.length, by: 12).filter { a in [-30, -20, 20, 30].contains { o in let j = r.along == 0 ? (r.b + o) * s.w + a : a * s.w + r.b + o; return s.water[j] == Surface.none && s.ground[j] != Surface.none } }.count * 12 > r.length / 2 }
        return (walks, near.count >= 5 ? near : boats)
    }
    /// Picks a stretch at random: first the kind of land, then the spot, then which way to walk it.
    func site(_ boat: Bool, need: Int, x0: Int, seed: Int, _ n: Int, dim: Int = 0, not used: Set<String> = []) -> Site? {
        let long = (boat ? boats : walks).filter { $0.length > need && land.dims[$0.biome] == dim && (RealWorld.pick.map(land.biomes[$0.biome].contains) ?? true) }, new = long.filter { !used.contains(land.biomes[$0.biome]) }, fits = new.isEmpty ? long : new; guard !fits.isEmpty else { return nil }
        func dice(_ k: Int) -> Double { hash(n * 7 + k, seed % 9973, 701) * 0.9999 }
        let kinds = Array(Set(fits.map(\.biome))).sorted(), kind = kinds[Int(dice(1) * Double(kinds.count))], some = fits.filter { $0.biome == kind }, r = some[Int(dice(2) * Double(some.count))]
        let slack = max(0, r.length - need - 1), back = dice(3) < 0.5, from = r.a + Int(dice(4) * Double(slack + 1)), first = back ? min(r.a + r.length - 1, from + need) : from
        let turn = r.along == 0 ? (back ? 2 : 0) : (back ? 3 : 1), x = r.along == 0 ? first : r.b, z = r.along == 0 ? r.b : first
        return Site(turn: turn, x: x + land.x0, z: z + land.z0, x0: x0, boat: boat, biome: land.biomes[kind], dim: dim)
    }

    // MARK: heights
    /// Where feet stand (or the boat floats) in one column; nil outside the explored part.
    func floor(_ s: Site, _ X: Int, _ Z: Int) -> Int? {
        let (x, z) = s.at(X, Z); guard x >= land.x0, z >= land.z0, x < land.x0 + land.w, z < land.z0 + land.l else { return nil }
        if let f = s.flat, f.contains(X), abs(Z) <= 2 { return s.level }
        let i = land.i(x, z), g = land.ground[i], w = land.water[i]
        if s.dim == 1, Z != 0, abs(Z) <= 3, let c = floor(s, X, 0), Int(g) + 1 > c + 1 { return c + (abs(Z) == 3 ? 1 : 0) }          // the passage cut for him
        return g == Surface.none ? nil : Int(w > g && w < 900 ? w : g) + 1
    }
    /// The height under him, with every block edge smoothed into a step.
    func foot(_ s: Site, _ X: Double) -> Double {
        let r = 0.7, a = X - r, b = X + r; var sum = 0.0, k = 0.0
        for i in Int(a.rounded(.down))...Int(b.rounded(.down)) { let part = min(b, Double(i + 1)) - max(a, Double(i)); if part > 0, let h = floor(s, i, 0) { sum += Double(h) * part; k += part } }
        return k > 0 ? sum / k : 63
    }
    func tree(_ s: Site, _ X: Int, _ Z: Int) -> Bool { let (x, z) = s.at(X, Z); return floor(s, X, Z) != nil && land.trunk[land.i(x, z)] }
    /// The highest ground across the lane on the way up to a line of words, so no bank hides them.
    func crest(_ s: Site, _ X: Double) -> Double { var h = foot(s, X); let top = h + 3; for x in Int(X) - 9...Int(X) { for z in -4...4 { if let f = floor(s, x, z) { h = max(h, min(top, Double(f))) } } }; return h }
    func has(_ biome: String, dim: Int = 0) -> Bool { walks.contains { land.dims[$0.biome] == dim && (biome.isEmpty || land.biomes[$0.biome].contains(biome)) } }
    /// Room for something big floating in the air there.
    func airy(_ s: Site, _ X: Int, _ Z: Int, from: Int, to: Int) -> Bool { let (x, z) = s.at(X, Z); guard x >= land.x0, z >= land.z0, x < land.x0 + land.w, z < land.z0 + land.l else { return false }; let i = land.i(x, z); return Int(land.ground[i]) < from && Int(land.roof[i]) > to }
    func dry(_ s: Site, _ X: Int, _ Z: Int) -> Bool { let (x, z) = s.at(X, Z); guard floor(s, X, Z) != nil else { return false }; let i = land.i(x, z); return land.water[i] == Surface.none && !land.trunk[i] }

    // MARK: blocks
    private func chunk(_ c: SIMD2<Int>) -> WorldFile.Chunk? { lock.lock(); defer { lock.unlock() }; return kept[c] }
    private func fetch(_ want: Set<SIMD2<Int>>) {
        lock.lock(); let miss = want.filter { kept[$0] == nil }; lock.unlock(); guard !miss.isEmpty else { return }
        for (r, cs) in Dictionary(grouping: miss, by: { SIMD2($0.x >> 5, $0.y >> 5) }) {
            var got: [SIMD2<Int>: WorldFile.Chunk] = [:]
            _ = r; for p in land.parts { let own = cs.filter { $0.x >= p.fx && $0.y >= p.fz && $0.x < p.fx + p.w && $0.y < p.fz + p.l }, d = SIMD2(p.rx - p.fx, p.rz - p.fz)
                for (q, real) in Dictionary(grouping: own.map { $0 &+ d }, by: { SIMD2($0.x >> 5, $0.y >> 5) }) { WorldFile.region(p.folder.appendingPathComponent("r.\(q.x).\(q.y).mca"), only: { real.contains(SIMD2($0, $1)) }) { got[SIMD2($0, $1) &- d] = $2 } } }
            lock.lock(); for c in cs { kept[c] = got[c] ?? WorldFile.Chunk(); order.append(c) }; while order.count > 500 { kept[order.removeFirst()] = nil }; lock.unlock()
        }
    }
    /// For the checks: sees the blocks of each slice just before they are drawn.
    static var inspect: (([UInt16], [UInt16], Int, Int, Int, Int) -> Void)?
    /// What still stands: wood that reaches the ground through other wood, and leaves within seven steps of such wood, as in the game.
    func standing(_ v: [UInt16], W: Int, L: Int, H: Int, from: Int, to: Int) -> [Bool] {
        let kinds = atlas.looks.map(\.kind); var on = [Bool](repeating: false, count: v.count), wood: [Int] = [], leaves: [Int] = []
        for x in 0..<W { for z in from...to { let k = (x * L + z) * H; for y in 1..<H where kinds[Int(v[k + y])] == 2 && kinds[Int(v[k + y - 1])] == 5 { on[k + y] = true; wood.append(k + y) } } }
        func inside(_ x: Int, _ y: Int, _ z: Int) -> Bool { x >= 0 && x < W && z >= from && z <= to && y >= 0 && y < H }
        var n = 0; while n < wood.count { let c = wood[n]; n += 1; let y = c % H, z = c / H % L, x = c / H / L
            for a in -1...1 { for b in -1...1 { for d in -1...1 where inside(x + a, y + d, z + b) { let q = ((x + a) * L + z + b) * H + y + d; if !on[q], kinds[Int(v[q])] == 2 { on[q] = true; wood.append(q) } } } } }
        var ring = wood
        for _ in 0..<7 { leaves = []; for c in ring { let y = c % H, z = c / H % L, x = c / H / L
            for (a, d, b) in [(1, 0, 0), (-1, 0, 0), (0, 1, 0), (0, -1, 0), (0, 0, 1), (0, 0, -1)] where inside(x + a, y + d, z + b) { let q = ((x + a) * L + z + b) * H + y + d; if !on[q], kinds[Int(v[q])] == 3 { on[q] = true; leaves.append(q) } } }; ring = leaves }
        return on
    }
    /// A tree that lost its trunk to the path goes completely, with its branches, its leaves and the snow on them. What belongs to other trees stays.
    private func fell(_ v: inout [UInt16], _ old: [UInt16], W: Int, L: Int, H: Int, from: Int, to: Int) {
        let looks = atlas.looks; var cut = false
        for k in (0..<W).flatMap({ x in (from...to).map { x * L + $0 } }) where !cut { for y in 0..<H where looks[Int(old[k * H + y])].kind == 2 && v[k * H + y] == 0 { cut = true; break } }
        guard cut else { return }; let was = standing(old, W: W, L: L, H: H, from: from, to: to), now = standing(v, W: W, L: L, H: H, from: from, to: to)
        for x in 0..<W { for z in from...to { let k = (x * L + z) * H; for y in 0..<H {
            let q = looks[Int(v[k + y])]; if q.kind == 2 || q.kind == 3, was[k + y], !now[k + y] { v[k + y] = 0 }
            else if q.kind == 4, y > 0, v[k + y - 1] == 0, old[k + y - 1] != 0 { v[k + y] = 0 } } } }
    }
    static let half = 40
    /// One slice of the land, 16 blocks along his way. `clear` = places beside the path kept free, `craters` = where the ground has been blown up.
    func slice(_ s: Site, _ i: Int, clear: [SIMD2<Int>] = [], craters: [SIMD2<Int>] = []) -> (land: Mesh, water: Mesh) {
        let half = RealWorld.half, size = 16, edge = 12, xa = i * size - edge, W = size + 2 * edge, L = half * 2 + 3, za = -half - 1
        // The Nether and the End are drawn whole, from the lowest to the highest block in sight; the overworld only from its surface up.
        let whole = s.dim > 0, mid = floor(s, i * size + 8, 0) ?? 63, low0 = s.dim == 1 ? 26 : max(28, mid - 34), high0 = s.dim == 1 ? 124 : mid + 64
        var g = [Int](repeating: -999, count: W * L), wet = g, top = g, bio = [Int](repeating: 0, count: W * L), at = [SIMD2<Int>](repeating: .zero, count: W * L), want: Set<SIMD2<Int>> = []
        for x in 0..<W { for z in 0..<L {
            let k = x * L + z, (wx, wz) = s.at(xa + x, za + z); at[k] = [wx, wz]
            guard wx >= land.x0, wz >= land.z0, wx < land.x0 + land.w, wz < land.z0 + land.l else { continue }
            let j = land.i(wx, wz); if whole { if land.seen[(wz >> 4) * (land.w / 16) + wx >> 4] { g[k] = low0; top[k] = high0; bio[k] = Int(land.biome[j]); want.insert([wx >> 4, wz >> 4]) }; continue }
            guard land.ground[j] != Surface.none else { continue }
            g[k] = Int(land.ground[j]); wet[k] = land.water[j] < 900 ? Int(land.water[j]) : -999; top[k] = max(g[k], Int(land.leaf[j])) + 3; bio[k] = Int(land.biome[j]); want.insert([wx >> 4, wz >> 4])
        } }
        fetch(want)
        guard let lo = g.filter({ $0 > -900 }).min(), let hi = top.max() else { return (Mesh(), Mesh()) }
        let y0 = lo - 1, H = hi - y0 + 2; var v = [UInt16](repeating: 0, count: W * L * H)
        var tables: [SIMD3<Int>: [UInt16]] = [:], held: [SIMD2<Int>: WorldFile.Chunk] = [:]; for c in want { held[c] = chunk(c) }
        for k in 0..<W * L where g[k] > -900 {
            let c = SIMD2(at[k].x >> 4, at[k].y >> 4), low = (at[k].y & 15) * 16 + (at[k].x & 15); guard let ch = held[c] else { continue }
            var Y = max(y0, g[k] - 40)
            while Y <= top[k] {
                let sy = Y >> 4, stop = min(top[k], sy * 16 + 15)
                if let sec = ch.sections[sy] {
                    let key = SIMD3(c.x, sy, c.y), t = tables[key] ?? { let t = sec.names.map { atlas.id($0) }; tables[key] = t; return t }()
                    if !(t.count == 1 && t[0] == 0) { for y in Y...stop { v[k * H + y - y0] = t[sec.at((y & 15) * 256 + low)] } }
                }
                Y = stop + 1
            }
        }
        // Things that do not fill their block (crops, chests, slabs) need the ground under them drawn too.
        let gravel = atlas.id("gravel")
        for k in 0..<W * L where g[k] > -900 && !whole { var d = g[k]; while d > y0, !atlas.looks[Int(v[k * H + d - y0])].solid { d -= 1 }; if atlas.looks[Int(v[k * H + d - y0])].solid { g[k] = d } else { v[k * H + g[k] - y0] = gravel } }
        // Overhangs and cave mouths: where a neighbour is lower, the ground of a column is what lies under its lowest gap in sight.
        if !whole { for _ in 0..<8 { var moved = false, next = g
            for x in 1..<W - 1 { for z in 1..<L - 1 { let k = x * L + z; guard g[k] > -900 else { continue }
                var low = g[k]; for n in [k + L, k - L, k + 1, k - 1] where g[n] > -900 { low = min(low, g[n]) }; low = max(low, y0 + 1); guard low < g[k] else { continue }
                var y = g[k], gap = 0; while y > low { y -= 1; if !atlas.looks[Int(v[k * H + y - y0])].solid { gap = y } }
                if gap > 0 { while gap > y0, !atlas.looks[Int(v[k * H + gap - y0])].solid { gap -= 1 }; next[k] = gap; moved = true } } }
            g = next; if !moved { break } } }
        // Whatever is hollow below that is closed with stone, or the sky would show through the hill.
        if !whole { let stone = atlas.id("stone"); for k in 0..<W * L where g[k] > -900 { for y in y0..<max(y0, g[k]) where !atlas.looks[Int(v[k * H + y - y0])].solid { v[k * H + y - y0] = stone } } }
        let grown = v
        // Make room: his lane, and a little space for whoever stands beside it.
        for x in 0..<W { let X = xa + x, f = floor(s, X, 0) ?? 63
            for z in 0..<L { let Z = za + z, a = abs(Z), k = x * L + z, guest = clear.contains { let d = $0 &- SIMD2(X, Z); return d.x * d.x + d.y * d.y <= 7 }; guard a <= 3 || guest, g[k] > -900 else { continue }
                let trunk = land.trunk[land.i(at[k].x, at[k].y)], roof = f + 6 - max(0, a - 2)
                for y in max(g[k] + 1, y0)...max(g[k] + 1, top[k]) where y - y0 < H { let q = atlas.looks[Int(v[k * H + y - y0])]; if q.kind == 2 && trunk || (y <= roof && (q.kind == 2 || q.kind == 3 || (q.kind == 4 && (a <= 1 || guest || q.tall)))) { v[k * H + y - y0] = 0 } }
            } }
        // Grass grows where a tree stood.
        let lawn = atlas.id("grass_block"), soil = atlas.id("dirt")
        for x in 0..<W { for Z in -3...3 { let k = x * L + Z - za; if g[k] > -900, tree(s, xa + x, Z), v[k * H + g[k] - y0] == soil { v[k * H + g[k] - y0] = lawn } } }
        // In the Nether a passage is cut through narrow spots: seven blocks wide and seven high.
        if s.dim == 1 { let rock = atlas.id("netherrack"); for x in 0..<W { guard let c = floor(s, xa + x, 0) else { continue }; for Z in -3...3 { let k = x * L + Z - za, f = floor(s, xa + x, Z) ?? c; guard g[k] > -900 else { continue }
            for y in max(f, y0)...max(f, c + 6 - max(0, abs(Z) - 1)) where y - y0 < H { v[k * H + y - y0] = 0 }
            if f >= c, f - 1 >= y0, !atlas.looks[Int(v[k * H + f - 1 - y0])].solid { v[k * H + f - 1 - y0] = rock } } } }
        // Level ground around the portal home.
        if let flat = s.flat { let stone = atlas.id("end_stone"); for x in 0..<W where flat.contains(xa + x) { for Z in -2...2 { let k = x * L + Z - za; guard g[k] > -900 else { continue }
            for y in s.level - 5...s.level + 7 where y >= y0 && y - y0 < H { v[k * H + y - y0] = y >= s.level ? 0 : y == s.level - 1 && abs(xa + x - s.gate) <= 1 && abs(Z) <= 1 ? atlas.stars : stone } } } }
        fell(&v, grown, W: W, L: L, H: H, from: -20 - za, to: 20 - za)
        // Trees whose trunk stands beyond the edge of the picture are left out, or their leaves would hang there.
        for (a, b, keep) in [(1, 20, 1...9), (L - 21, L - 2, L - 10...L - 2)] { let on = standing(v, W: W, L: L, H: H, from: a, to: b)
            for x in 0..<W { for z in keep { let k = (x * L + z) * H; for y in 0..<H where !on[k + y] { let q = atlas.looks[Int(v[k + y])].kind; if q == 2 || q == 3 { v[k + y] = 0 } } } } }
        RealWorld.inspect?(v, grown, W, L, H, edge)
        for c in craters { let f = floor(s, c.x, c.y) ?? 63; for x in 0..<W { for z in 0..<L { let X = xa + x, Z = za + z, k = x * L + z; guard abs(X - c.x) < 5, abs(Z - c.y) < 5, g[k] > -900 else { continue }
            var cut = false; for y in stride(from: min(f + 4, y0 + H - 1), to: max(f - 5, y0), by: -1) { let d = Double((X - c.x) * (X - c.x) + (Z - c.y) * (Z - c.y) + (y - f + 1) * (y - f + 1)).squareRoot() + hash(X, Z, 77) * 0.7; if d < 3.1 { v[k * H + y - y0] = 0; cut = true } }
            if cut { while g[k] > y0, v[k * H + g[k] - y0] == 0 { g[k] -= 1 } } } } }

        var m = Mesh(), w = Mesh(); m.v.reserveCapacity(40000); let looks = atlas.looks
        func shade(_ x: Int, _ z: Int, _ y: Int) -> Float { let k = x * L + z; return g[k] > -900 && Int(land.leaf[land.i(at[k].x, at[k].y)]) > y + 1 ? 0.72 : 1 }
        for x in edge..<edge + size { for z in 1..<L - 1 {
            let k = x * L + z; guard g[k] > -900 else { continue }
            let X = Float(xa + x), Z = Float(za + z), sides = [k + L, k - L, k + 1, k - 1]                         // ahead, behind, right, left
            let grass = atlas.grass[land.biomes[bio[k]]] ?? RealAtlas.plainGrass, tree = atlas.foliage[land.biomes[bio[k]]] ?? RealAtlas.plainLeaves
            var bottom = g[k]; for n in sides { bottom = min(bottom, g[n] > -900 ? g[n] + 1 : g[k]) }; bottom = max(bottom, y0, g[k] - 40)
            func open(_ n: Int, _ y: Int, _ leaf: Bool) -> Bool { if g[n] < -900 { return false }; if y <= g[n] { return false }; let q = looks[Int(v[n * H + y - y0])]; return !(q.solid || (leaf && q.kind == 3)) }
            if bottom <= top[k] { for y in bottom...min(top[k], y0 + H - 2) {
                let q = looks[Int(v[k * H + y - y0])]; if q.kind == 0 || q.kind == 1 { continue }
                let Y = Float(y), leaf = q.kind == 3, tint = q.tint == 1 ? grass : q.tint == 2 ? tree : q.colour
                if q.shape == 1 {                                                                               // flowers and grass stand a little off centre, as in the game
                    let dx = q.tall ? 0 : Float(hash(at[k].x, at[k].y, 5) - 0.5) * 0.4, dz = q.tall ? 0 : Float(hash(at[k].x, at[k].y, 6) - 0.5) * 0.4, l = SIMD4<Float>(repeating: shade(x, z, y)), a = X + dx, b = Z + dz
                    m.put([a + 0.1, Y, b + 0.1], [a + 0.9, Y, b + 0.9], [a + 0.9, Y + 1, b + 0.9], [a + 0.1, Y + 1, b + 0.1], q.side, l, tint); m.put([a + 0.1, Y, b + 0.9], [a + 0.9, Y, b + 0.1], [a + 0.9, Y + 1, b + 0.1], [a + 0.1, Y + 1, b + 0.9], q.side, l, tint); continue
                }
                let l0 = shade(x, z, y)
                if q.shape == 2 { m.put([X, Y + 0.03, Z + 1], [X + 1, Y + 0.03, Z + 1], [X + 1, Y + 0.03, Z], [X, Y + 0.03, Z], q.top, .init(repeating: l0), tint); continue }
                let t = q.height, i0: Float = q.shape == 3 ? 0.375 : 0, i1 = 1 - i0
                let above = y + 1 <= g[k] ? false : { let u = looks[Int(v[k * H + y + 1 - y0])]; return !(u.solid || (leaf && u.kind == 3)) }()
                if above || t < 1 {
                    // Corners darken where blocks meet, and the ground is dimmer under trees.
                    func up(_ n: Int) -> Bool { y + 1 <= g[n] || looks[Int(v[n * H + y + 1 - y0])].solid }
                    func corner(_ a: Int, _ b: Int) -> Float { let p = up(k + a * L), r = up(k + b), d = up(k + a * L + b), o: Float = p && r ? 0.5 : 1 - (p ? 0.2 : 0) - (r ? 0.2 : 0) - (d && !(p || r) ? 0.2 : 0)
                        return leaf ? 0.95 : o * (l0 + shade(x + a, z, y) + shade(x, z + b, y) + shade(x + a, z + b, y)) / 4 }
                    m.put([X + i0, Y + t, Z + i1], [X + i1, Y + t, Z + i1], [X + i1, Y + t, Z + i0], [X + i0, Y + t, Z + i0], q.top, [corner(-1, 1), corner(1, 1), corner(1, -1), corner(-1, -1)], tint)
                }
                let sideTint = q.plainSide ? SIMD3<Float>.one : tint, d: Float = y > g[k] && !whole ? 0.92 : 1, thin = i0 > 0
                if thin || open(sides[1], y, leaf) { m.put([X + i0, Y, Z + i0], [X + i0, Y, Z + i1], [X + i0, Y + t, Z + i1], [X + i0, Y + t, Z + i0], q.side, .init(repeating: 0.6 * d), sideTint, t) }
                if thin || open(sides[0], y, leaf) { m.put([X + i1, Y, Z + i1], [X + i1, Y, Z + i0], [X + i1, Y + t, Z + i0], [X + i1, Y + t, Z + i1], q.side, .init(repeating: 0.6 * d), sideTint, t) }
                if z <= half + 1, thin || open(sides[2], y, leaf) { m.put([X + i0, Y, Z + i1], [X + i1, Y, Z + i1], [X + i1, Y + t, Z + i1], [X + i0, Y + t, Z + i1], q.side, .init(repeating: 0.8 * d), sideTint, t) }          // only the side turned towards the path can be seen
                if z >= half + 1, thin || open(sides[3], y, leaf) { m.put([X + i1, Y, Z + i0], [X + i0, Y, Z + i0], [X + i0, Y + t, Z + i0], [X + i1, Y + t, Z + i0], q.side, .init(repeating: 0.8 * d), sideTint, t) }
                if y > g[k] + 1, !looks[Int(v[k * H + y - 1 - y0])].solid, !(leaf && looks[Int(v[k * H + y - 1 - y0])].kind == 3) { m.put([X, Y, Z], [X + 1, Y, Z], [X + 1, Y, Z + 1], [X, Y, Z + 1], q.bottom, .init(repeating: 0.5), tint) }
            } }
            if wet[k] > g[k] {
                let Y = Float(wet[k]) + 0.88, n = w.uv.count, u = Float(at[k].x & 15), t = Float(at[k].y & 15); w.quad([X, Y, Z + 1], [X + 1, Y, Z + 1], [X + 1, Y, Z], [X, Y, Z], .white, .one); w.uv.replaceSubrange(n..<n + 4, with: [[u, t + 1], [u + 1, t + 1], [u + 1, t], [u, t]])
            }
        } }
        return (m, w)
    }
}

extension Mesh {
    /// Like `quad`, but from the big sheet of real blocks and with a colour. `part` = how much of the picture's height is used.
    mutating func put(_ a: V, _ b: V, _ p: V, _ d: V, _ t: Int, _ k: SIMD4<Float>, _ c: SIMD3<Float>, _ part: Float = 1) {
        let i = Int32(v.count), u = (Float(t % 32 * 32) + 8.02) / 1024, w = (Float(t / 32 * 32) + 8.02) / 1024, s: Float = 15.96 / 1024, y = w + s * (1 - part)
        v += [a, b, p, d]; uv += [[u, w + s], [u + s, w + s], [u + s, y], [u, y]]
        for j in 0..<4 { self.c.append(SIMD4(c * k[j], 1)) }
        idx += [i, i + 1, i + 2, i, i + 2, i + 3]
    }
}

/// Every block the world uses, with its pictures from the player's own game files on one 1024 by 1024 sheet.
final class RealAtlas {
    /// kind as in Surface.kind; shape 0 cube, 1 crossed plant, 2 flat on the ground, 3 thin post; tint 0 own colour, 1 grass, 2 leaves.
    struct Look { var kind: UInt8 = 0, shape = 0, top = 0, side = 0, bottom = 0, tint = 0, sheer = false, colour = SIMD3<Float>.one, plainSide = false, height: Float = 1, tall = false; var solid: Bool { shape == 0 && height == 1 && !sheer && (kind == 5 || kind == 2 || kind == 6) } }
    private(set) var looks = [Look()]
    private var ids: [String: UInt16] = [:]; private(set) var sheer: Set<String> = []
    let material: SCNMaterial, water: SCNMaterial, stars: UInt16, pictures: Int
    static func linear(_ r: Double, _ g: Double, _ b: Double) -> SIMD3<Float> { SIMD3(Float(pow(r / 255, 2.2)), Float(pow(g / 255, 2.2)), Float(pow(b / 255, 2.2))) }
    static let plainGrass = linear(121, 192, 90), plainLeaves = linear(89, 174, 48)
    let grass: [String: SIMD3<Float>] = ["taiga": linear(134, 183, 131), "old_growth_spruce_taiga": linear(134, 183, 131), "old_growth_pine_taiga": linear(134, 184, 127), "birch_forest": linear(136, 187, 103), "old_growth_birch_forest": linear(136, 187, 103), "dark_forest": linear(80, 122, 50), "grove": linear(128, 180, 151), "jagged_peaks": linear(128, 180, 151),
        "river": linear(142, 185, 113), "ocean": linear(142, 185, 113), "cold_ocean": linear(142, 185, 113), "deep_cold_ocean": linear(142, 185, 113), "beach": linear(145, 189, 89), "stony_shore": linear(138, 182, 137), "meadow": linear(131, 187, 109), "plains": linear(145, 189, 89), "savanna": linear(191, 183, 85), "desert": linear(191, 183, 85), "jungle": linear(89, 201, 60), "swamp": linear(106, 112, 57), "cherry_grove": linear(182, 219, 97)]
    let foliage: [String: SIMD3<Float>] = ["taiga": linear(104, 164, 100), "old_growth_spruce_taiga": linear(104, 164, 100), "old_growth_pine_taiga": linear(104, 165, 95), "birch_forest": linear(107, 169, 65), "old_growth_birch_forest": linear(107, 169, 65), "plains": linear(119, 171, 47), "savanna": linear(174, 164, 42), "jungle": linear(48, 187, 11)]
    func id(_ name: String) -> UInt16 { ids[name] ?? 0 }

    init(_ names: Set<String>) {
        var tiles: [String] = [], where_: [String: Int] = [:]
        // All pictures are read at once first, a few at a time.
        let list = Array(Set(names.flatMap { RealAtlas.pictures($0).flatMap { $0 } })).sorted(); DispatchQueue.concurrentPerform(iterations: list.count) { _ = GameFiles.read("block/" + list[$0]) }
        func tile(_ options: [String]) -> Int? { for o in options { if let i = where_[o] { return i }; if tiles.count < 1022, let p = GameFiles.read("block/" + o), p.w >= 16 { where_[o] = tiles.count; tiles.append(o); return tiles.count - 1 } }; return nil }
        for n in names.sorted() {
            let base = String(n.split(separator: ";").first ?? ""), kind = Surface.kind(n); if kind == 0 { continue }; if kind == 1 { ids[n] = UInt16(looks.count); looks.append(Look(kind: 1)); continue }
            let p = RealAtlas.pictures(n); guard let side = tile(p[1]), let top = tile(p[0] + p[1]) else { continue }
            var l = Look(kind: kind, top: top, side: side, bottom: tile(p[2] + p[0]) ?? top)
            switch base {
            case "grass_block": if !n.contains("snowy") { l.tint = 1; l.plainSide = true }; l.bottom = tile(["dirt"]) ?? side
            case "short_grass", "tall_grass", "fern", "large_fern", "bush", "sugar_cane": l.tint = 1
            case "spruce_leaves": l.colour = RealAtlas.linear(97, 153, 97)
            case "birch_leaves": l.colour = RealAtlas.linear(128, 167, 85)
            case "oak_leaves", "dark_oak_leaves", "jungle_leaves", "acacia_leaves", "mangrove_leaves": l.tint = 2
            case "leaf_litter": l.colour = RealAtlas.linear(163, 117, 70)
            case "lily_pad": l.colour = RealAtlas.linear(32, 128, 48)
            default: break }
            l.sheer = kind == 5 && [top, side].contains { GameFiles.read("block/" + tiles[$0]).map(RealAtlas.holes) ?? false }; if l.sheer { sheer.insert(base) }          // glass and the like: what is behind must be drawn
            if kind == 4 { l.shape = 1; l.tall = n.contains("half=") || base == "sugar_cane" }
            if ["leaf_litter", "wildflowers", "pink_petals", "lily_pad", "moss_carpet", "pale_moss_carpet"].contains(base) { l.shape = 2 }
            if base == "snow" { let k = n.split(separator: "=").last.flatMap { Float($0) } ?? 1; l.shape = 0; l.height = k / 8; if k <= 1 { l.height = 0.125 } }
            if base.hasSuffix("_slab"), !n.contains("double") { l.height = 0.5 }
            if base == "chorus_plant" || base == "end_rod" { l.shape = 3 }; if base == "chorus_flower" { l.shape = 0 }
            if base == "dirt_path" || base == "farmland" { l.height = 0.9375 }
            if base.hasSuffix("fence") || base.hasSuffix("_wall") || base == "iron_bars" || base == "iron_chain" { l.shape = 3; l.kind = 5 }; if base == "bamboo" { l.shape = 3 }
            ids[n] = UInt16(looks.count); looks.append(l)
        }
        var sheet = Pixels(w: 1024, h: 1024)
        for (t, n) in tiles.enumerated() {
            let s = GameFiles.read("block/" + n)!, over = n == "grass_block_side" ? GameFiles.read("block/grass_block_side_overlay") : nil
            for cy in 0..<32 { for cx in 0..<32 {
                let x = (cx + 8) % 16, y = (cy + 8) % 16, q = s[x * s.w / 16, y * s.w / 16]
                var c = q; if let o = over?[x, y], o.w > 127 { c = [UInt8(Double(o.x) * 0.51), UInt8(Double(o.y) * 0.73), UInt8(Double(o.z) * 0.43), 255] }
                let edge = !((8..<24).contains(cx) && (8..<24).contains(cy)); if edge, RealAtlas.holes(s) { continue }          // plants and leaves keep an empty border
                sheet[t % 32 * 32 + cx, t / 32 * 32 + cy] = c
            } }
        }
        // The star field of the end portal, in the last square.
        for cy in 0..<32 { for cx in 0..<32 { let q = hash((cx + 8) % 16, (cy + 8) % 16, 501); sheet[31 * 32 + cx, 31 * 32 + cy] = q > 0.93 ? [120, 230, 210, 255] : q > 0.86 ? [40, 110, 120, 255] : [6, 14, 20, 255] } }
        stars = UInt16(looks.count); looks.append(Look(kind: 5, top: 1023, side: 1023, bottom: 1023, height: 0.75)); pictures = tiles.count
        material = Atlas.land(Atlas.mipped(sheet)); water = Atlas.material(NSColor(srgbRed: 0.2, green: 0.38, blue: 0.75, alpha: 0.85))
        water.blendMode = .alpha; water.writesToDepthBuffer = false; water.diffuse.wrapS = .repeat; water.diffuse.wrapT = .repeat; water.diffuse.mipFilter = .linear
    }
    private static func holes(_ p: Pixels) -> Bool { stride(from: 3, to: 16 * p.w * 4, by: 4).contains { p.px[$0] < 100 } && !stride(from: 3, to: p.w * 4, by: 4).allSatisfy { p.px[$0] > 100 } }
    /// The picture names to try for the top, the sides and the bottom.
    static func pictures(_ full: String) -> [[String]] {
        let parts = full.split(separator: ";").map(String.init); var n = parts.first ?? ""; let up = full.contains("half=upper"), flat = full.contains("axis=")
        if n.hasPrefix("infested_") { n = String(n.dropFirst(9)) }
        switch n {
        case "grass_block": return full.contains("snowy") ? [["snow"], ["grass_block_snow"], ["dirt"]] : [["grass_block_top"], ["grass_block_side"], ["dirt"]]
        case "podzol", "mycelium", "dirt_path": return [full.contains("snowy") ? ["snow"] : [n + "_top"], full.contains("snowy") ? ["grass_block_snow"] : [n + "_side"], ["dirt"]]
        case "snow", "snow_block": return [["snow"], ["snow"], ["snow"]]
        case "magma_block": return [["magma"], ["magma"], ["magma"]]
        case "lava": return [["lava_still"], ["lava_still"], []]
        case "crimson_nylium", "warped_nylium": return [[n], [n + "_side"], ["netherrack"]]
        case "sweet_berry_bush": return [[], ["sweet_berry_bush_stage3"], []]
        case "bamboo": return [[], ["bamboo_stalk"], []]
        case "leaf_litter", "wildflowers", "pink_petals", "lily_pad": return [[n], [n], []]
        case "pointed_dripstone", "glow_lichen", "vine", "cobweb", "cave_vines", "cave_vines_plant", "torch", "wall_torch", "chest", "tripwire", "campfire", "small_dripleaf", "big_dripleaf", "big_dripleaf_stem", "spore_blossom": return [[], [], []]
        default: break }
        if full.contains("half=upper") || full.contains("half=lower"), !n.hasSuffix("door") { return [[], [n + (up ? "_top" : "_bottom")], []] }
        if ["large_fern", "tall_grass", "peony", "lilac", "rose_bush", "sunflower"].contains(n) { return [[], [n + "_bottom"], []] }
        if n.hasSuffix("_log") || n.hasSuffix("_stem") { return flat ? [[n], [n], [n]] : [[n + "_top"], [n], [n + "_top"]] }
        if n.hasSuffix("_wood") { let l = n.replacingOccurrences(of: "_wood", with: "_log"); return [[l], [l], [l]] }
        for e in ["_stairs", "_slab", "_fence_gate", "_fence", "_wall", "_pressure_plate", "_button"] where n.hasSuffix(e) { let m = String(n.dropLast(e.count)), o = [m, m + "s", m + "_planks", m + "_block"]; return [o, o, o] }
        return [[n + "_top", n], [n, n + "_side", n + "_stage3", n + "_front"], [n + "_bottom", n + "_top", n]]
    }
}
