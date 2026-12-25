import Compression
import Foundation

/// Reads a saved Minecraft world. Only ever reads: files are opened, looked at and closed.
struct WorldFile {
    /// Block names (with the few properties that change how they look) and which of them fills each spot.
    struct Section { var names: [String]; var bits: Int; var data: [UInt64]
        func at(_ i: Int) -> Int { if data.isEmpty { return 0 }; let per = 64 / bits; return Int((data[i / per] >> UInt64(i % per * bits)) & ((1 << UInt64(bits)) - 1)) }        // i = y * 256 + z * 16 + x
    }
    struct Chunk { var sections: [Int: Section] = [:]; var biomes: [Int: String] = [:]; var full = false }

    /// Unpacks into one buffer that is used again for every chunk.
    private final class Room { var size = 1 << 20; var p: UnsafeMutablePointer<UInt8>; init() { p = .allocate(capacity: size) }; deinit { p.deallocate() }
        func inflate(_ d: UnsafeRawBufferPointer) -> Int {
            while true {
                let n = compression_decode_buffer(p, size, d.baseAddress!.assumingMemoryBound(to: UInt8.self) + 2, d.count - 2, nil, COMPRESSION_ZLIB)
                if n < size { return n }; guard size < 1 << 26 else { return 0 }; p.deallocate(); size *= 3; p = .allocate(capacity: size)
            }
        }
    }
    /// Every finished chunk of one region file, by chunk position.
    static func region(_ file: URL, only: ((Int, Int) -> Bool)? = nil, _ found: (Int, Int, Chunk) -> Void) {
        let p = file.lastPathComponent.split(separator: "."); guard p.count == 4, let rx = Int(p[1]), let rz = Int(p[2]), let d = try? Data(contentsOf: file, options: .alwaysMapped), d.count >= 8192 else { return }
        let room = Room()
        d.withUnsafeBytes { b in
            for i in 0..<1024 { autoreleasepool {
                let cx = rx * 32 + i % 32, cz = rz * 32 + i / 32; if let only, !only(cx, cz) { return }
                let o = (Int(b[i * 4]) << 16 | Int(b[i * 4 + 1]) << 8 | Int(b[i * 4 + 2])) * 4096; guard o > 0, o + 5 < b.count else { return }
                let n = Int(b[o]) << 24 | Int(b[o + 1]) << 16 | Int(b[o + 2]) << 8 | Int(b[o + 3]); guard b[o + 4] == 2, n > 10, o + 4 + n <= b.count else { return }
                let size = room.inflate(UnsafeRawBufferPointer(rebasing: b[o + 5..<o + 4 + n])); guard size > 0 else { return }
                var r = Reader(b: UnsafeBufferPointer(start: room.p, count: size)); let c = r.chunk(); if c.full { found(cx, cz, c) }
            } }
        }
    }

    /// Minecraft's tagged format, skipping whatever is not needed.
    private struct Reader {
        let b: UnsafeBufferPointer<UInt8>; var p = 0
        init(b: UnsafeBufferPointer<UInt8>) { self.b = b }
        mutating func num(_ n: Int) -> Int { guard p + n <= b.count else { p = b.count; return 0 }; var v = 0; for _ in 0..<n { v = v << 8 | Int(b[p]); p += 1 }; return n == 4 ? Int(Int32(truncatingIfNeeded: v)) : n == 1 ? Int(Int8(truncatingIfNeeded: v)) : v }
        mutating func text() -> String { let n = num(2); guard p + n <= b.count else { p = b.count; return "" }; defer { p += n }; return String(decoding: b[p..<p + n], as: UTF8.self) }
        mutating func skip(_ t: Int) {
            switch t {
            case 1: p += 1
            case 2: p += 2
            case 3, 5: p += 4
            case 4, 6: p += 8
            case 7: let n = num(4); p += n
            case 8: let n = num(2); p += n
            case 9: let k = num(1), n = num(4); for _ in 0..<max(0, n) where p < b.count { skip(k) }
            case 10: fields { r, k, _ in r.skip(k) }
            case 11: let n = num(4); p += n * 4
            case 12: let n = num(4); p += n * 8
            default: p = b.count
            }
        }
        mutating func fields(_ f: (inout Reader, Int, String) -> Void) { while p < b.count { let k = num(1); if k == 0 { return }; let n = text(); f(&self, k, n) } }
        mutating func list(_ f: (inout Reader, Int) -> Void) { let k = num(1), n = num(4); for _ in 0..<max(0, n) where p < b.count { f(&self, k) } }
        mutating func chunk() -> Chunk {
            var c = Chunk(); _ = num(1); _ = text()
            fields { r, k, n in
                if n == "Status" { c.full = r.text().hasSuffix("full") } else if n == "sections" {
                    r.list { r, _ in
                        var y = 0, s: Section?, biome: String?
                        r.fields { r, k, n in
                            if n == "Y" { y = k == 1 ? r.num(1) : r.num(4) } else if n == "block_states" { s = r.states() } else if n == "biomes" {
                                r.fields { r, k, n in if n == "palette" { r.list { r, _ in let t = r.text(); if biome == nil { biome = String(t.dropFirst(10)) } } } else { r.skip(k) } }
                            } else { r.skip(k) }
                        }
                        if let s { c.sections[y] = s }; if let biome { c.biomes[y] = biome }
                    }
                } else { r.skip(k) }
            }
            return c
        }
        mutating func states() -> Section {
            var names: [String] = [], data: [UInt64] = []
            fields { r, k, n in
                if n == "palette" {
                    r.list { r, k in                                      // newer versions write plain names, older ones a small record for each
                        if k == 8 { names.append(String(r.text().dropFirst(10))); return }
                        var name = "", more = ""
                        r.fields { r, k, n in
                            if k == 8 && (n == "Name" || n == "id" || n == "") { name = String(r.text().dropFirst(10)) } else if k == 10 && (n == "Properties" || n == "properties") {
                                r.fields { r, k, n in if k == 8 { let v = r.text(); if n == "layers" || n == "half" || n == "type" || (n == "axis" && v != "y") || (n == "snowy" && v == "true") { more += ";\(n)=\(v)" } } else { r.skip(k) } }
                            } else { r.skip(k) }
                        }
                        names.append(name + more)
                    }
                } else if n == "data" { let c = r.num(4); data.reserveCapacity(c); for _ in 0..<c { var v: UInt64 = 0; for _ in 0..<8 { v = v << 8 | UInt64(r.p < r.b.count ? r.b[r.p] : 0); r.p += 1 }; data.append(v) } } else { r.skip(k) }
            }
            return Section(names: names, bits: max(4, Int.bitWidth - max(0, names.count - 1).leadingZeroBitCount), data: names.count > 1 ? data : [])
        }
    }
}

/// The surface of a world, seen from above: how high the ground is, where the water is, and where trees stand.
final class Surface {
    let x0: Int, z0: Int, w: Int, l: Int
    var ground: [Int16], water: [Int16], leaf: [Int16], trunk: [Bool], biome: [UInt8] = [], biomes: [String] = [], names: Set<String> = []
    static let none: Int16 = -999
    static let softWords = ["leaves", "log", "fern", "poppy", "dandelion", "tulip", "daisy", "orchid", "bluet", "allium", "cornflower", "lily", "bush", "vine", "mushroom", "sapling", "seagrass", "kelp", "bamboo", "sugar_cane", "petals", "litter", "azalea", "lichen", "moss_carpet", "torch", "cobweb", "bee_nest", "cocoa", "propagule", "roots", "pickle", "coral", "rose", "lilac", "peony", "sunflower", "fire", "chorus", "cactus", "fungus", "crimson_stem", "warped_stem", "wart_block", "shroomlight", "weeping", "twisting"]
    /// 0 air, 1 water, 2 trunk, 3 leaves, 4 small plants, 5 solid ground, 6 lava
    static func kind(_ full: String) -> UInt8 {
        let n = full.split(separator: ";").first ?? "air"
        if n.hasSuffix("air") { return 0 }; if n == "water" || n == "bubble_column" || n.contains("kelp") || n.contains("seagrass") { return 1 }; if n == "lava" { return 6 }
        if n == "snow" || n == "short_grass" || n == "tall_grass" || n == "firefly_bush" || n.hasSuffix("dry_grass") || n.hasSuffix("_flower") || n.hasSuffix("sprouts") || n.hasSuffix("eyeblossom") || n.hasSuffix("candle") || n.hasSuffix("lantern") && n != "sea_lantern" && n != "jack_o_lantern" { return 4 }
        if n.hasSuffix("_log") || n.hasSuffix("_wood") || n.hasSuffix("_stem") || n == "cactus" { return 2 }; if n.hasSuffix("leaves") || n.contains("wart_block") || n == "shroomlight" { return 3 }
        if ["wildflowers", "wheat", "potatoes", "carrots", "beetroots", "rail", "ladder", "glass_pane", "spore_blossom", "sculk_vein", "small_dripleaf", "pointed_dripstone"].contains(n) || n.hasSuffix("_bud") || n.hasSuffix("_cluster") || n.hasSuffix("_sign") || n.hasSuffix("_rail") { return 4 }
        return softWords.contains { n.contains($0) } ? 4 : 5
    }
    init(x0: Int, z0: Int, w: Int, l: Int) { self.x0 = x0; self.z0 = z0; self.w = w; self.l = l; ground = Array(repeating: Surface.none, count: w * l); water = ground; leaf = ground; trunk = Array(repeating: false, count: w * l); biome = Array(repeating: 0, count: w * l) }
    func i(_ x: Int, _ z: Int) -> Int { (z - z0) * w + x - x0 }

    /// A rectangle of one saved world, and where it is laid on the big map. All in chunks. dim: 0 overworld, 1 Nether, 2 End.
    struct Part { var folder: URL, rx: Int, rz: Int, w: Int, l: Int, fx = 0, fz = 0, dim = 0 }
    var parts: [Part] = [], dims: [Int] = [], seen: [Bool] = [], roof: [Int16] = []
    /// The whole explored rectangle of a saved world.
    static func whole(_ folder: URL) -> Part? {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "mca" }
        let at = files.compactMap { f -> (Int, Int)? in let p = f.lastPathComponent.split(separator: "."); return p.count == 4 ? Int(p[1]).flatMap { a in Int(p[2]).map { (a, $0) } } : nil }
        guard let ax = at.map(\.0).min(), let bx = at.map(\.0).max(), let az = at.map(\.1).min(), let bz = at.map(\.1).max(), bx - ax < 12, bz - az < 12 else { return nil }
        return Part(folder: folder, rx: ax * 32, rz: az * 32, w: (bx - ax + 1) * 32, l: (bz - az + 1) * 32)
    }
    static func read(_ folder: URL) -> Surface? { whole(folder).flatMap { read([$0]) } }
    /// Lays all the parts out on one map, with a strip of nothing between them so that no walk goes from one into another.
    static func read(_ given: [Part]) -> Surface? {
        guard !given.isEmpty else { return nil }
        var parts = given, x = 0, z = 0, wide = 0; let tall = max(128, parts.map(\.l).max()!)
        for i in parts.indices { if z > 0, z + parts[i].l > tall { x += wide + 1; z = 0; wide = 0 }; parts[i].fx = x; parts[i].fz = z; z += parts[i].l + 1; wide = max(wide, parts[i].w) }
        let s = Surface(x0: 0, z0: 0, w: (x + wide) * 16, l: tall * 16), lock = NSLock(), cw = s.w / 16
        s.parts = parts; s.seen = Array(repeating: false, count: cw * s.l / 16); s.roof = Array(repeating: 999, count: s.w * s.l)
        let q = OperationQueue(); q.maxConcurrentOperationCount = 5
        for p in parts { for rx in (p.rx >> 5)...((p.rx + p.w - 1) >> 5) { for rz in (p.rz >> 5)...((p.rz + p.l - 1) >> 5) { q.addOperation {
            func inside(_ x: Int, _ z: Int) -> Bool { x >= p.rx && z >= p.rz && x < p.rx + p.w && z < p.rz + p.l }
            WorldFile.region(p.folder.appendingPathComponent("r.\(rx).\(rz).mca"), only: inside) { cx, cz, c in
                let lowest = p.dim == 1 ? 1 : 2; var said: Set<String> = []; for (Y, sec) in c.sections where Y >= lowest { said.formUnion(sec.names) }
                var g = [Int16](repeating: none, count: 256), wt = g, lf = g, tr = [Bool](repeating: false, count: 256), left = 256, rf = [Int16](repeating: 999, count: 256)
                if p.dim == 1 {
                    // Under a roof: the floor of the tallest hollow in each column.
                    var col = [UInt8](repeating: 0, count: 256 * 112)
                    for Y in 1...7 { if let sec = c.sections[Y] { let kinds = sec.names.map(kind); if kinds.allSatisfy({ $0 == 0 }) { continue }; for j in 0..<4096 { col[(j & 255) * 112 + (Y - 1) * 16 + j >> 8] = kinds[sec.at(j)] } } }
                    for k in 0..<256 {
                        var best = 4, top = 999, y = 111, wood = false, crown = none, lastSolid = 127
                        while y >= 0 { let v = col[k * 112 + y]
                            if v >= 5 { let gap = lastSolid - (y + 16) - 1; if gap > best, y + 16 < 95 { best = gap; g[k] = Int16(y + 16); top = lastSolid; tr[k] = wood; lf[k] = crown; wt[k] = v == 6 ? 999 : none }; lastSolid = y + 16; wood = false; crown = none }
                            else if v == 2 { wood = true; crown = max(crown, Int16(y + 16)) } else if v == 3 { crown = max(crown, Int16(y + 16)) }
                            y -= 1 }
                        rf[k] = Int16(top)
                    }
                    left = 0
                }
                for Y in c.sections.keys.sorted(by: >) where Y >= 2 && left > 0 {
                    let sec = c.sections[Y]!, kinds = sec.names.map(kind); if kinds.allSatisfy({ $0 == 0 }) { continue }
                    for y in (0..<16).reversed() { for k in 0..<256 where g[k] == none {
                        let v = kinds[sec.at(y * 256 + k)], h = Int16(Y * 16 + y)
                        switch v { case 1: if wt[k] == none { wt[k] = h }; case 2: if lf[k] == none { lf[k] = h }; tr[k] = true; case 3: if lf[k] == none { lf[k] = h }; case 5, 6: g[k] = h; left -= 1; if v == 6 { wt[k] = 999 }; default: break }
                    } }
                }
                if p.dim == 0 { for k in 0..<256 where g[k] == none { g[k] = 31 } }          // very deep water and ravines: a bottom nobody can see
                // The kind of land is read high up, so a cave below never counts.
                let b = (p.dim == 0 ? c.biomes[9] ?? c.biomes[7] : nil) ?? c.biomes[4] ?? c.biomes.values.first ?? "?", fx = cx - p.rx + p.fx, fz = cz - p.rz + p.fz; lock.lock(); s.names.formUnion(said)
                let bi = s.biomes.firstIndex(of: b) ?? { s.biomes.append(b); s.dims.append(p.dim); return s.biomes.count - 1 }(); s.seen[fz * cw + fx] = true
                for k in 0..<256 { let j = s.i(fx * 16 + k % 16, fz * 16 + k / 16); s.ground[j] = g[k]; s.water[j] = wt[k]; s.leaf[j] = lf[k]; s.trunk[j] = tr[k]; s.biome[j] = UInt8(bi); s.roof[j] = rf[k] }
                lock.unlock()
            }
        } } } }
        q.waitUntilAllOperationsAreFinished(); return s
    }
}
