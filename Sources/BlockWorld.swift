import SceneKit
import SwiftUI

// A first-person walk through a Minecraft-style world. Textures, skin and font are read from the user's own
// installed copy of Minecraft each time; nothing is copied into this project. Without one, simple painted blocks are used.

func hash(_ x: Int, _ z: Int, _ s: Int = 0) -> Double {
    var h = UInt64(bitPattern: Int64(x &* 374761393 &+ z &* 668265263 &+ s &* 1274126177))
    h = (h ^ (h >> 13)) &* 1274126177; h ^= h >> 16
    return Double(h % 10007) / 10007
}
func noise(_ x: Double, _ z: Double, _ s: Int) -> Double {
    let ix = Int(floor(x)), iz = Int(floor(z)); var fx = x - floor(x), fz = z - floor(z)
    fx = fx * fx * (3 - 2 * fx); fz = fz * fz * (3 - 2 * fz)
    let a = hash(ix, iz, s) * (1 - fx) + hash(ix + 1, iz, s) * fx, b = hash(ix, iz + 1, s) * (1 - fx) + hash(ix + 1, iz + 1, s) * fx
    return a * (1 - fz) + b * fz
}

struct Pixels {
    var w: Int, h: Int, px: [UInt8]
    init(w: Int, h: Int) { self.w = w; self.h = h; px = [UInt8](repeating: 0, count: w * h * 4) }
    init?(_ png: Data) {
        guard let i = NSBitmapImageRep(data: png)?.cgImage else { return nil }
        self.init(w: i.width, h: i.height)
        px.withUnsafeMutableBytes { p in
            let c = CGContext(data: p.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            c?.setBlendMode(.copy); c?.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height))
        }
    }
    subscript(_ x: Int, _ y: Int) -> SIMD4<UInt8> {
        get { let i = (y * w + x) * 4; return [px[i], px[i + 1], px[i + 2], px[i + 3]] }
        set { let i = (y * w + x) * 4; for k in 0..<4 { px[i + k] = newValue[k] } }
    }
    var image: CGImage {
        CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                provider: CGDataProvider(data: Data(px) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }
}

enum GameFiles {
    /// The newest installed game file that holds the standard textures.
    static let jar: String? = {
        let dir = NSHomeDirectory() + "/Library/Application Support/minecraft/versions", fm = FileManager.default
        let all = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).map { "\(dir)/\($0)/\($0).jar" }.filter { fm.fileExists(atPath: $0) }
        return all.sorted { $0.compare($1, options: .numeric) == .orderedDescending }.first { read("block/dirt", $0) != nil }
    }()
    private static var kept: [String: Pixels?] = [:]; private static let lock = NSLock()
    static func read(_ name: String, _ jar: String? = GameFiles.jar) -> Pixels? {
        guard let jar else { return nil }
        let id = jar + name; lock.lock(); let old = kept[id]; lock.unlock(); if let old { return old }
        let p = load(name, jar); lock.lock(); kept[id] = .some(p); lock.unlock(); return p
    }
    private static func load(_ name: String, _ jar: String) -> Pixels? {
        let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        p.arguments = ["-p", jar, "assets/minecraft/textures/\(name).png"]; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        // Not waitUntilExit(): on the main thread that keeps drawing windows meanwhile, which could start this same load again.
        let done = DispatchSemaphore(value: 0); p.terminationHandler = { _ in done.signal() }
        guard (try? p.run()) != nil else { return nil }
        let d = out.fileHandleForReading.readDataToEndOfFile(); done.wait()
        return p.terminationStatus == 0 ? Pixels(d) : nil
    }
}

enum Tile: Int, CaseIterable {
    case grass, grassSide, dirt, path, pathSide, stone, sand, sandstone, snow, snowSide, log, logTop, leaves, cactus, cactusTop, rock, lava, glow
    case pineLog, pine, ice, poppy, dandelion, tallGrass, deadBush
    case netherBrick, redBrick, soulSand, obsidian, crying, endStone, endBrick, purpur, purpurTop, chorus, chorusFlower, daisy, cornflower, allium, tulip, stoneBrick, mossyBrick, crackedBrick, books, frameTop, frameSide, torch, starry, crystal, rod, lily, white        // white stays last: at a distance a tile can pick up a speck of its neighbour
    /// Texture name, tint (the game colours grass and leaves by biome), and a plain colour if the game is not installed.
    var spec: (String, SIMD3<Double>?, SIMD3<Double>) {
        let g: SIMD3<Double> = [0.569, 0.741, 0.349]
        switch self {
        case .grass: return ("grass_block_top", g, [0.45, 0.7, 0.3])
        case .grassSide: return ("grass_block_side", nil, [0.5, 0.42, 0.27])
        case .dirt: return ("dirt", nil, [0.52, 0.38, 0.26])
        case .path: return ("dirt_path_top", nil, [0.6, 0.5, 0.3])
        case .pathSide: return ("dirt_path_side", nil, [0.52, 0.38, 0.26])
        case .stone: return ("stone", nil, [0.5, 0.5, 0.5])
        case .sand: return ("sand", nil, [0.86, 0.81, 0.64])
        case .sandstone: return ("sandstone", nil, [0.84, 0.78, 0.6])
        case .snow: return ("snow", nil, [0.96, 0.99, 1])
        case .snowSide: return ("grass_block_snow", nil, [0.7, 0.65, 0.6])
        case .log: return ("oak_log", nil, [0.42, 0.33, 0.2])
        case .logTop: return ("oak_log_top", nil, [0.6, 0.48, 0.3])
        case .leaves: return ("oak_leaves", [0.467, 0.671, 0.184], [0.25, 0.5, 0.15])
        case .cactus: return ("cactus_side", nil, [0.33, 0.5, 0.17])
        case .cactusTop: return ("cactus_top", nil, [0.35, 0.55, 0.2])
        case .rock: return ("netherrack", nil, [0.4, 0.15, 0.15])
        case .lava: return ("lava_still", nil, [0.9, 0.4, 0.08])
        case .glow: return ("glowstone", nil, [0.75, 0.55, 0.3])
        case .pineLog: return ("spruce_log", nil, [0.23, 0.15, 0.08])
        case .pine: return ("spruce_leaves", [0.38, 0.6, 0.38], [0.18, 0.32, 0.18])
        case .ice: return ("packed_ice", nil, [0.55, 0.7, 0.98])
        case .poppy: return ("poppy", nil, [0.85, 0.15, 0.1])
        case .dandelion: return ("dandelion", nil, [1, 0.85, 0.2])
        case .tallGrass: return ("short_grass", g, [0.45, 0.7, 0.3])
        case .deadBush: return ("dead_bush", nil, [0.45, 0.32, 0.15])
        case .white: return ("", nil, [1, 1, 1])
        case .netherBrick: return ("nether_bricks", nil, [0.17, 0.08, 0.1])
        case .redBrick: return ("red_nether_bricks", nil, [0.27, 0.03, 0.04])
        case .soulSand: return ("soul_sand", nil, [0.32, 0.24, 0.2])
        case .obsidian: return ("obsidian", nil, [0.06, 0.04, 0.1])
        case .crying: return ("crying_obsidian", nil, [0.2, 0.05, 0.4])
        case .endStone: return ("end_stone", nil, [0.86, 0.87, 0.62])
        case .endBrick: return ("end_stone_bricks", nil, [0.85, 0.88, 0.63])
        case .purpur: return ("purpur_block", nil, [0.66, 0.49, 0.66])
        case .purpurTop: return ("purpur_pillar_top", nil, [0.67, 0.5, 0.67])
        case .chorus: return ("chorus_plant", nil, [0.37, 0.22, 0.37])
        case .chorusFlower: return ("chorus_flower", nil, [0.6, 0.48, 0.6])
        case .daisy: return ("oxeye_daisy", nil, [0.95, 0.95, 0.9])
        case .cornflower: return ("cornflower", nil, [0.3, 0.45, 0.95])
        case .allium: return ("allium", nil, [0.7, 0.45, 0.9])
        case .tulip: return ("pink_tulip", nil, [1, 0.7, 0.85])
        case .stoneBrick: return ("stone_bricks", nil, [0.48, 0.48, 0.48])
        case .mossyBrick: return ("mossy_stone_bricks", nil, [0.45, 0.48, 0.4])
        case .crackedBrick: return ("cracked_stone_bricks", nil, [0.46, 0.46, 0.46])
        case .books: return ("bookshelf", nil, [0.5, 0.4, 0.25])
        case .frameTop: return ("end_portal_frame_top", nil, [0.35, 0.47, 0.38])
        case .frameSide: return ("end_portal_frame_side", nil, [0.6, 0.65, 0.45])
        case .torch: return ("torch", nil, [1, 0.8, 0.3])
        case .starry: return ("", nil, [0.02, 0.05, 0.07])
        case .crystal: return ("", nil, [1, 0.45, 0.95])
        case .rod: return ("", nil, [1, 0.96, 0.9])
        case .lily: return ("lily_pad", [0.13, 0.5, 0.19], [0.13, 0.5, 0.19])
        }
    }
    var glows: Bool { [.lava, .glow, .torch, .starry, .crystal, .rod].contains(self) }
    var isPlant: Bool { [.poppy, .dandelion, .tallGrass, .deadBush, .torch, .daisy, .cornflower, .allium, .tulip].contains(self) }
}

enum Atlas {
    /// All block textures on one sheet. Each 16×16 tile sits in a 32×32 cell surrounded by its own repeated pixels, so neighbours never bleed in at the edges.
    static let sheet: Pixels = {
        var out = Pixels(w: 256, h: 256); let overlay = GameFiles.read("block/grass_block_side_overlay")
        for t in Tile.allCases {
            let (name, tint, plain) = t.spec, src = name.isEmpty ? nil : GameFiles.read("block/" + name), ox = t.rawValue % 8 * 32, oy = t.rawValue / 8 * 32
            for cy in 0..<32 { for cx in 0..<32 {
                let x = (cx + 8) % 16, y = (cy + 8) % 16; var c: SIMD4<Double>
                if t.isPlant && !((8..<24).contains(cx) && (8..<24).contains(cy)) { continue }
                if let s = src, s.w >= 16, s.h >= 16 { let p = s[x * s.w / 16, y * s.w / 16]; c = [Double(p.x), Double(p.y), Double(p.z), Double(p.w)] }
                else {
                    let k = t == .white ? 255 : (0.78 + hash(x, y, t.rawValue) * 0.22) * 255, gone = t.isPlant && (abs(x - 8) > 2 || y < 6)
                    c = gone ? .zero : [plain.x * k, plain.y * k, plain.z * k, 255]
                }
                if t == .starry { let q = hash(x, y, 501); c = q > 0.93 ? [120, 230, 210, 255] : q > 0.86 ? [40, 110, 120, 255] : [6, 14, 20, 255] }        // the end portal's star field
                if src != nil, let k = tint { c *= [k.x, k.y, k.z, 1] }
                if t == .grassSide, let o = overlay?[x, y], o.w > 127 { let g = Tile.grass.spec.1!; c = [Double(o.x) * g.x, Double(o.y) * g.y, Double(o.z) * g.z, 255] }
                out[ox + cx, oy + cy] = [UInt8(c.x), UInt8(c.y), UInt8(c.z), UInt8(c.w)]
            } }
        }
        return out
    }()
    static var image: CGImage { sheet.image }
    /// The sheet with only three smaller copies for the distance. Any smaller and neighbouring tiles would mix into each other.
    static let texture: Any = mipped(sheet)
    static func mipped(_ sheet: Pixels) -> Any {
        let levels = 4, d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb, width: sheet.w, height: sheet.h, mipmapped: true)
        d.mipmapLevelCount = levels; d.usage = .shaderRead
        guard let tex = MTLCreateSystemDefaultDevice()?.makeTexture(descriptor: d) else { return sheet.image }
        var p = sheet
        for level in 0..<levels {
            var bytes: [UInt8] = []; bytes.reserveCapacity(p.w * p.h * 4)
            for y in 0..<p.h { for x in 0..<p.w { let c = p[x, y]; bytes += [c.x, c.y, c.z, c.w] } }
            tex.replace(region: MTLRegionMake2D(0, 0, p.w, p.h), mipmapLevel: level, withBytes: bytes, bytesPerRow: p.w * 4)
            var half = Pixels(w: p.w / 2, h: p.h / 2)
            for y in 0..<half.h { for x in 0..<half.w {
                var sum = SIMD4<Double>.zero
                for k in 0..<4 { let c = p[x * 2 + k % 2, y * 2 + k / 2], a = Double(c.w); sum += SIMD4(Double(c.x) * a, Double(c.y) * a, Double(c.z) * a, a) }
                if sum.w > 0 { half[x, y] = [UInt8(sum.x / sum.w), UInt8(sum.y / sum.w), UInt8(sum.z / sum.w), UInt8(sum.w / 4)] }
            } }
            p = half
        }
        return tex
    }
    static func material(_ contents: Any) -> SCNMaterial {
        let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = contents
        m.diffuse.magnificationFilter = .nearest; m.diffuse.minificationFilter = .nearest; m.diffuse.mipFilter = .none
        m.isDoubleSided = true
        m.blendMode = .replace; return m                             // always solid; holes in leaves are cut out below, never blended
    }
    static let material: SCNMaterial = land(texture)
    /// Everything made of land: the mood and the light are set on all of these together.
    static var lands: [SCNMaterial] = []
    static func set(_ v: Double, _ k: String) { for m in lands { m.setValue(NSNumber(value: Float(v)), forKey: k) } }
    static func land(_ sheet: Any) -> SCNMaterial {
        let m = material(sheet); m.diffuse.mipFilter = .linear
        // `mood` drains the colour out of the land when it is below zero and freshens it a little above.
        m.shaderModifiers = [.surface: "#pragma arguments\nfloat mood;\nfloat lr;\nfloat lg;\nfloat lb;\n#pragma body\nfloat grey = dot(_surface.diffuse.rgb, float3(0.3, 0.59, 0.11));\n_surface.diffuse.rgb = mood < 0.0 ? mix(_surface.diffuse.rgb, grey * float3(0.5, 0.6, 0.78), -mood * 0.72) : max(float3(0.0), mix(float3(grey), _surface.diffuse.rgb, 1.0 + 0.1 * mood)) * (1.0 + 0.08 * mood);\n_surface.diffuse.rgb *= float3(lr, lg, lb);",
                             .fragment: "if (_surface.diffuse.a < 0.4) { discard_fragment(); }\n_output.color.a = 1.0;"]; m.setValue(NSNumber(value: Float(0)), forKey: "mood"); for k in ["lr", "lg", "lb"] { m.setValue(NSNumber(value: Float(1)), forKey: k) }       // holes in leaves and plants
        if Thread.isMainThread { lands.append(m) } else { DispatchQueue.main.async { lands.append(m) } }; return m
    }
}

struct Mesh {
    typealias V = SIMD3<Float>
    var v: [V] = [], uv: [SIMD2<Float>] = [], c: [SIMD4<Float>] = [], idx: [Int32] = []
    /// Corners go: bottom-left, bottom-right, top-right, top-left as seen from outside. k = brightness of each corner.
    mutating func quad(_ a: V, _ b: V, _ p: V, _ d: V, _ t: Tile, _ k: SIMD4<Float>) {
        let i = Int32(v.count), u = (Float(t.rawValue % 8 * 32) + 8.02) / 256, w = (Float(t.rawValue / 8 * 32) + 8.02) / 256, s: Float = 15.96 / 256, sv: Float = 15.96 / 256
        v += [a, b, p, d]; uv += [[u, w + sv], [u + s, w + sv], [u + s, w], [u, w]]
        let bright = t.glows
        for j in 0..<4 { let x = bright ? 1 : k[j]; c.append([x, x, x, 1]) }
        idx += [i, i + 1, i + 2, i, i + 2, i + 3]
    }
    // The game's fixed face brightness: top 1, north/south 0.8, east/west 0.6, bottom 0.5.
    mutating func top(_ x: Float, _ y: Float, _ z: Float, _ t: Tile, _ k: SIMD4<Float> = .one) { quad([x, y, z + 1], [x + 1, y, z + 1], [x + 1, y, z], [x, y, z], t, k) }
    mutating func south(_ x: Float, _ y: Float, _ z: Float, _ t: Tile, _ k: Float = 1) { quad([x, y, z], [x + 1, y, z], [x + 1, y + 1, z], [x, y + 1, z], t, .init(repeating: 0.8 * k)) }
    mutating func west(_ x: Float, _ y: Float, _ z: Float, _ t: Tile, _ k: Float = 1) { quad([x, y, z], [x, y, z + 1], [x, y + 1, z + 1], [x, y + 1, z], t, .init(repeating: 0.6 * k)) }
    /// A cube without its far (east) side, which someone walking east never sees.
    mutating func block(_ x: Float, _ y: Float, _ z: Float, _ t: Tile, top tp: Tile? = nil, _ k: Float = 1) {
        top(x, y + 1, z, tp ?? t, .init(repeating: k)); south(x, y, z + 1, t, k); south(x, y, z, t, k); west(x, y, z, t, k)
        quad([x, y, z], [x + 1, y, z], [x + 1, y, z + 1], [x, y, z + 1], tp ?? t, .init(repeating: 0.5 * k))
    }
    mutating func plant(_ x: Float, _ y: Float, _ z: Float, _ t: Tile) {
        quad([x + 0.15, y, z + 0.15], [x + 0.85, y, z + 0.85], [x + 0.85, y + 1, z + 0.85], [x + 0.15, y + 1, z + 0.15], t, .one)
        quad([x + 0.15, y, z + 0.85], [x + 0.85, y, z + 0.15], [x + 0.85, y + 1, z + 0.15], [x + 0.15, y + 1, z + 0.85], t, .one)
    }
    func geometry(_ m: SCNMaterial) -> SCNGeometry {
        func src(_ d: Data, _ sem: SCNGeometrySource.Semantic, _ comps: Int, _ stride: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: d, semantic: sem, vectorCount: v.count, usesFloatComponents: true, componentsPerVector: comps, bytesPerComponent: 4, dataOffset: 0, dataStride: stride)
        }
        let g = SCNGeometry(sources: [src(v.withUnsafeBytes { Data($0) }, .vertex, 3, 16), src(uv.withUnsafeBytes { Data($0) }, .texcoord, 2, 8), src(c.withUnsafeBytes { Data($0) }, .color, 4, 16)],
                            elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        g.materials = [m]; return g
    }
}

infix operator %%: MultiplicationPrecedence
func %% (a: Int, b: Int) -> Int { ((a % b) + b) % b }

/// Draws the land. `stage` tells which place a column belongs to; `from`/`to` are the ends of this world in blocks.
struct Terrain {
    static let size = 16
    var stage: (Int) -> Stage, from: Int, to: Int, exit: Stage?, craters: [SIMD2<Int>] = []          // exit = the place this world leads to
    var half: Int { stage(from) == .stronghold ? 12 : 30 }

    var rivers: [(Int, Int)] = [], mood: (Int) -> Feel = { _ in Feel(0) }
    private func shoreIn(_ x: Int) -> Int { rivers.first { x >= $0.0 && x < $0.1 }.map { $0.0 + 1 } ?? Int.max }
    private func shoreOut(_ x: Int) -> Int { rivers.first { x >= $0.0 && x < $0.1 }.map { $0.1 - 1 } ?? Int.max }
    /// How deep an explosion has dug here.
    func dug(_ x: Int, _ z: Int) -> Int {
        for c in craters { let d = Double((x - c.x) * (x - c.x) + (z - c.y) * (z - c.y)).squareRoot() + hash(x, z, 77) * 0.8 - 0.3; if d < 3 { return d < 1.3 ? 3 : d < 2.2 ? 2 : 1 } }
        return 0
    }
    func height(_ x: Int, _ z: Int) -> Int { land(x, z) - dug(x, z) }
    func land(_ x: Int, _ z: Int) -> Int {
        let a = abs(z), st = stage(x), s = z < 0 ? 0 : 40
        switch st {
        case .plains, .desert, .snow, .nether, .river, .wild, .sail:
            if st == .river && a <= 7 { return x < shoreIn(x) || x >= shoreOut(x) ? 0 : a <= 6 ? -4 : -1 }           // a river with a landing at each end
            if a <= 7 { return 0 }                                         // open valley, so hills never cut into the words
            let d = min(1, Double(a - 7) / 14), n = noise(Double(x) / 15, Double(z) / 13, 2 + s) * 0.75 + noise(Double(x) / 6, Double(z) / 6, 3 + s) * 0.25
            let h = Int((n * [9.0, 7, 14, 17, 0, 0, 0, 0, 11, 9, 9][st.rawValue] - 1.8) * d)
            return st == .nether ? (n < 0.36 ? -1 : h) : max(0, h)          // hollows in the nether hold lava
        case .fortress:
            if a <= 6 { return exit == .stronghold && a <= 2 && x >= to - 2 ? -12 : 0 }      // the bridge, broken at its end
            return a < 21 ? -12 : -12 + Int(Double(a - 20) * 2.6 + noise(Double(x) / 7, Double(z) / 5, 7 + s) * 9)
        case .stronghold: return a <= 9 ? (pool(x, z) ? -1 : 0) : 9
        case .dragon:
            let n = noise(Double(x) / 26, Double(z) / 20, 21) * 0.7 + noise(Double(x) / 9, Double(z) / 9, 22) * 0.3
            return n > 0.44 ? -34 + Int(n * 9) : -200                        // islands in the void
        case .endCity:
            if pool(x, z) { return -1 }
            return a <= 9 ? 0 : noise(Double(x) / 14, Double(z) / 10, 23 + s) < 0.3 && a > 19 ? -200 : Int(noise(Double(x) / 12, Double(z) / 12, 24 + s) * 4 * min(1, Double(a - 9) / 8))
        }
    }
    /// The end portal he drops into.
    var gate: Int { to - 2 }
    func pool(_ x: Int, _ z: Int) -> Bool { exit != nil && stage(from).world != 1 && stage(from).world != 0 && abs(x - gate) <= 1 && abs(z) <= 1 }

    func chunk(_ i: Int) -> Mesh {
        var m = Mesh(); m.v.reserveCapacity(24000)
        let size = Terrain.size, half = half, x0 = i * size - 1, w = size + 2, z0 = -half - 1, l = half * 2 + 3
        var hs = [Int](repeating: 0, count: w * l)
        for x in 0..<w { for z in 0..<l { hs[x * l + z] = height(x0 + x, z0 + z) } }
        func H(_ x: Int, _ z: Int) -> Int { hs[(x - x0) * l + z - z0] }
        for x in i * size..<(i + 1) * size { for z in -half...half {
            let h = H(x, z), hole = dug(x, z), was = h + hole, b = stage(x), X = Float(x), Z = Float(z), Y = Float(h), a = abs(z), path = a <= 1, r = hash(x, z, 5), room = x %% size > 2 && x %% size < size - 3
            if h < -100 { continue }
            var top = Tile.grass, edge = Tile.grassSide, deep = Tile.dirt, low = Tile.stone
            func all(_ t: Tile) { top = t; edge = t; deep = t; low = t }
            switch b {
            case .plains, .wild, .sail: if path { top = .path; edge = .pathSide }
            case .river: if h < 0 { all(.sand) } else if a <= 9 { top = hash(x, z, 67) < 0.5 ? .sand : .grass; if top == .sand { edge = .sand } }
            case .desert: top = .sand; edge = .sand; deep = .sandstone; low = .sandstone
            case .snow: top = path ? (hash(x, z, 4) < 0.5 ? .ice : .snow) : .snow; edge = .snowSide; if h > 8 { edge = .stone; deep = .stone }
            case .nether: all(.rock); if was < 0 { top = .lava } else if a <= 7 && noise(Double(x) / 7, Double(z) / 5, 31) > 0.62 { top = .soulSand }
            case .fortress: if a <= 6 { all(.netherBrick); if path && x %% 6 == 0 { top = .redBrick } } else { all(.rock); if h == -12 { top = .lava } }
            case .stronghold: let q = hash(x, z, 61); all(q < 0.2 ? .mossyBrick : q < 0.36 ? .crackedBrick : .stoneBrick); if was < 0 { top = .starry }
            case .dragon: all(.endStone)
            case .endCity: all(.endStone); if was < 0 { top = .starry } else if path { top = .purpur } else if a == 2 { top = .endBrick }
            }
            if hole > 0 { top = deep; edge = deep }
            // Corners darken where taller blocks meet them, like the game's smooth lighting.
            func ao(_ dx: Int, _ dz: Int) -> Float {
                let a = H(x + dx, z) > h, c = H(x, z + dz) > h, d = H(x + dx, z + dz) > h
                return [1, 0.8, 0.65, 0.5][a && c ? 3 : (a ? 1 : 0) + (c ? 1 : 0) + (d ? 1 : 0)]
            }
            let feel = mood(x), joy = feel.happy, gloom = max(feel.sad, feel.angry), petal = 0.03 * (1 - gloom) + 0.13 * joy          // flowers follow the mood
            func flower() -> Tile { let q = hash(x, z, 69); return joy < 0.05 ? (r > 0.985 ? .poppy : .dandelion) : [.poppy, .dandelion, .daisy, .cornflower, .allium, .tulip][Int(q * 5.99)] }
            let lit: Float = b == .stronghold ? 0.55 + 0.45 * max(0, 1 - Float(min(x %% 8, 8 - x %% 8)) / 5) : 1          // torchlight comes in pools
            m.top(X, top == .starry ? -0.25 : Y, Z, top, SIMD4(ao(-1, 1), ao(1, 1), ao(1, -1), ao(-1, -1)) * lit)
            func wall(_ other: Int, _ draw: (Float, Tile) -> Void) { if other < h { for y in max(other, h - (b == .dragon || b == .endCity ? 5 : 60))..<h { draw(Float(y), y == h - 1 ? edge : y >= h - 4 ? deep : low) } } }
            if z < 0 { wall(H(x, z + 1)) { m.south(X, $0, Z + 1, $1, lit) } } else { wall(H(x, z - 1)) { m.south(X, $0, Z, $1, lit) } }
            wall(H(x - 1, z)) { m.west(X, $0, Z, $1, lit) }
            if b == .nether || b == .fortress {
                let c = Float((b == .nether ? 13 : 24) + Int(noise(Double(x) / 7, Double(z) / 7, 8) * 5)), t: Tile = hash(x / 2, z / 2, 9) < 0.03 ? .glow : .rock
                m.quad([X, c, Z], [X + 1, c, Z], [X + 1, c, Z + 1], [X, c, Z + 1], t, .init(repeating: 0.6)); m.west(X, c, Z, .rock)
            }
            if hole > 0 && b != .stronghold { continue }
            switch b {
            case .plains where a > 9 && room && r < 0.014, .river where a > 10 && room && r < 0.022:
                let t = 4 + Int(hash(x, z, 6) * 2)
                for y in 0..<t { m.block(X, Y + Float(y), Z, .log, top: .logTop) }
                for dy in 0..<4 { let w = dy < 2 ? 2 : 1; for dx in -w...w { for dz in -w...w where !(abs(dx) == w && abs(dz) == w && (dy == 3 || hash(x + dx, z + dz, dy) < 0.5)) && !(dx == 0 && dz == 0 && dy < 2) {
                    m.block(X + Float(dx), Y + Float(t - 2 + dy), Z + Float(dz), .leaves, 0.85) } } }
            case .river where h < 0 && a > 3 && r < 0.1: m.top(X, -0.09, Z, .lily)
            case .river where a > 8 && r > 0.74: m.plant(X, Y, Z, r > 1 - petal ? flower() : .tallGrass)
            case .plains where a > 1 && r > (a < 5 ? 0.9 : 0.72): m.plant(X, Y, Z, r > 1 - petal ? flower() : .tallGrass)
            case .desert where a > 7 && r < 0.012: for y in 0..<(1 + Int(hash(x, z, 6) * 3)) { m.block(X, Y + Float(y), Z, .cactus, top: .cactusTop) }
            case .desert where a > 2 && r > 0.985: m.plant(X, Y, Z, .deadBush)
            case .snow where a > 9 && room && r < 0.018:
                let t = 6 + Int(hash(x, z, 6) * 3)
                for y in 0..<t { m.block(X, Y + Float(y), Z, .pineLog, top: .logTop) }
                for y in 2...t { let w = y == t ? 0 : (t - y) % 2 == 0 ? min(2, (t - y) / 2 + 1) : 1; for dx in -w...w { for dz in -w...w where !(w > 0 && abs(dx) == w && abs(dz) == w) && !(dx == 0 && dz == 0 && y < t) {
                    m.block(X + Float(dx), Y + Float(y), Z + Float(dz), .pine, 0.9) } } }
            case .fortress where a == 6:
                m.block(X, 0, Z, .netherBrick); if x %% 3 == 0 { m.block(X, 1, Z, .netherBrick) }
                if x %% 20 < 2 { for y in 1..<9 { m.block(X, Float(y), Z, .netherBrick) }; for y in 1...12 { m.block(X, Float(-y), Z, .netherBrick) } }
            case .fortress where a < 6 && x %% 20 < 2: m.block(X, 8, Z, .netherBrick); m.block(X, -3, Z, .netherBrick)
            case .stronghold:
                let shaft = x < from + 9 && a <= 3
                if a <= 9 && !shaft { m.quad([X, 8, Z], [X + 1, 8, Z], [X + 1, 8, Z + 1], [X, 8, Z + 1], hash(x, z, 62) < 0.25 ? .mossyBrick : .stoneBrick, .init(repeating: 0.5 * lit)) }
                if a == 9 && x %% 8 == 0 { for y in 0..<8 { m.block(X, Float(y), Z, .stoneBrick, lit) }; m.plant(X, 3, Z > 0 ? Z - 1 : Z + 1, .torch) }
                if a == 9 && (2...6).contains(x %% 8) && hash(x / 8, z, 63) < 0.55 { for y in 0..<4 { m.block(X, Float(y), Z, .books, top: .stoneBrick, lit) } }
                let ring = exit != nil && ((abs(x - gate) == 2 && a <= 1) || (a == 2 && abs(x - gate) <= 1))
                if ring { m.top(X, 0.02, Z, .frameTop) }
            case .endCity:
                if exit != nil && ((abs(x - gate) == 2 && a <= 1) || (a == 2 && abs(x - gate) <= 1)) { m.top(X, 0.02, Z, .frameTop) }
                if a == 3 && x %% 7 == 0 { m.box(X + 0.4, 0, Z + 0.4, 0.2, 1.4, .rod) }
                if a > 11 && r < 0.02 && room {
                    var y = 0; while y < 3 + Int(hash(x, z, 6) * 5) { m.block(X, Y + Float(y), Z, .chorus); y += 1 }
                    for (dx, dz) in [(1, 0), (-1, 0), (0, 1)] where hash(x + dx, z + dz, 65) < 0.7 { m.block(X + Float(dx), Y + Float(y - 1), Z + Float(dz), .chorus); m.block(X + Float(dx), Y + Float(y), Z + Float(dz), .chorusFlower) }
                }
            default: break
            }
        } }
        // Big structures.
        let mid = i * size + 8
        if stage(mid) == .dragon { for k in 0..<2 {
            let z = (k == 0 ? -1 : 1) * (13 + Int(hash(i, k, 71) * 14)), x = i * size + 3 + Int(hash(i, k, 72) * 9), top = -10 + Int(hash(i, k, 73) * 15)
            if hash(i, k, 74) < 0.6 {
                for y in -36..<top { for dx in 0..<5 { for dz in 0..<5 where !((dx == 0 || dx == 4) && (dz == 0 || dz == 4)) && (dx == 0 || dz == 0 || dz == 4 || y == top - 1 || (dx == 1 && (dz == 0 || dz == 4))) { m.block(Float(x + dx), Float(y), Float(z + dz), hash(x + dx + y * 7, z + dz, 75) < 0.04 ? .crying : .obsidian) } } }
                m.box(Float(x) + 2, Float(top) + 0.4, Float(z) + 2, 1, 1, .crystal); m.box(Float(x) + 1.7, Float(top), Float(z) + 1.7, 1.6, 0.25, .obsidian)
            }
        } }
        if stage(mid) == .endCity { for side in [-1, 1] where hash(i, side, 81) < 0.62 {
            let cx = Float(i * size + 6), cz = Float(side * (14 + Int(hash(i, side, 82) * 7))), floors = 2 + Int(hash(i, side, 83) * 3), W = 7
            for f in 0..<floors { let grow = f == floors - 1 ? 1 : 0, y0 = Float(f * 6)
                for dx in -grow..<W + grow { for dz in -grow..<W + grow {
                    let rim = dx == -grow || dz == -grow || dx == W + grow - 1 || dz == W + grow - 1
                    for y in 0..<6 where rim || y == 5 {
                        let window = rim && (2...3).contains(y) && dx > 0 && dx < W - 1 && dz > 0 && dz < W - 1
                        if !(window || (rim && (2...3).contains(y) && (dx == 3 || dz == 3))) { m.block(cx + Float(dx), y0 + Float(y), cz + Float(dz), y == 5 || y == 0 ? .endBrick : (dx + dz) % 6 == 0 ? .purpurTop : .purpur) }
                    }
                } }
            }
            m.box(cx + 3.4, Float(floors * 6), cz + 3.4, 0.2, 2.2, .rod)
        } }
        return m
    }
}
extension Mesh {
    /// A small box of any size, seen from all sides.
    mutating func box(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ h: Float, _ t: Tile) {
        quad([x, y + h, z + w], [x + w, y + h, z + w], [x + w, y + h, z], [x, y + h, z], t, .one); quad([x, y, z], [x, y, z + w], [x, y + h, z + w], [x, y + h, z], t, .init(repeating: 0.6))
        quad([x, y, z + w], [x + w, y, z + w], [x + w, y + h, z + w], [x, y + h, z + w], t, .init(repeating: 0.8)); quad([x, y, z], [x + w, y, z], [x + w, y + h, z], [x, y + h, z], t, .init(repeating: 0.8))
    }
}

/// Minecraft's own letters where possible; other alphabets are drawn from system fonts at the same blocky size.
enum Letters {
    struct Glyph { var w: Int; var h: Int; var on: Set<Int>; func has(_ x: Int, _ y: Int) -> Bool { x >= 0 && x < w && on.contains(y * 4096 + x) } }     // y counts up from the baseline
    private static let sheet = GameFiles.read("font/ascii")
    static func glyph(_ raw: String) -> Glyph {
        let flat = (raw.applyingTransform(.stripDiacritics, reverse: false) ?? raw).replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "‘", with: "'").replacingOccurrences(of: "“", with: "\"").replacingOccurrences(of: "”", with: "\"").replacingOccurrences(of: "–", with: "-").replacingOccurrences(of: "—", with: "-")
        if let s = sheet, s.w == 128, flat.unicodeScalars.allSatisfy({ (32...126).contains($0.value) }) {
            var g = Glyph(w: 0, h: 8, on: [])
            for u in flat.unicodeScalars {
                let cx = Int(u.value) % 16 * 8, cy = Int(u.value) / 16 * 8; var last = u.value == 32 ? 2 : 0
                for y in 0..<8 { for x in 0..<8 where s[cx + x, cy + y].w > 100 { g.on.insert((7 - y) * 4096 + g.w + x); last = max(last, x) } }
                g.w += last + 2
            }
            return g
        }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: raw, attributes: [.font: NSFont(name: "Menlo-Bold", size: 14)!, .foregroundColor: NSColor.white]))
        let w = max(1, Int(CTLineGetTypographicBounds(line, nil, nil, nil)) + 3), h = 20
        var px = [UInt8](repeating: 0, count: w * h)
        let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
        c.setShouldAntialias(false); c.textPosition = CGPoint(x: 1, y: 5); CTLineDraw(line, c)
        var g = Glyph(w: w, h: h, on: [])
        for y in 0..<h { for x in 0..<w where px[(h - 1 - y) * w + x] > 95 { g.on.insert(y * 4096 + x) } }
        return g
    }
    static func unit(_ g: Glyph) -> Float { 0.72 / Float(g.h) }
    static func mesh(_ g: Glyph) -> Mesh {
        var m = Mesh(); let u = unit(g), d = Float(0.09)
        for k in g.on {
            let x = k % 4096, y = k / 4096, X = Float(x) * u, Y = Float(y) * u
            let first = m.uv.count; defer { for i in first..<m.uv.count { m.uv[i] = [Float(x), Float(y)] } }        // each little block carries its own place, for Breaking
            m.quad([X, Y, d], [X + u, Y, d], [X + u, Y + u, d], [X, Y + u, d], .white, .one)
            if !g.has(x, y + 1) { m.quad([X, Y + u, d], [X + u, Y + u, d], [X + u, Y + u, -d], [X, Y + u, -d], .white, .init(repeating: 0.75)) }
            if !g.has(x, y - 1) { m.quad([X, Y, d], [X + u, Y, d], [X + u, Y, -d], [X, Y, -d], .white, .init(repeating: 0.4)) }
            if !g.has(x - 1, y) { m.quad([X, Y, -d], [X, Y, d], [X, Y + u, d], [X, Y + u, -d], .white, .init(repeating: 0.55)) }
            if !g.has(x + 1, y) { m.quad([X + u, Y, d], [X + u, Y, -d], [X + u, Y + u, -d], [X + u, Y + u, d], .white, .init(repeating: 0.55)) }
        }
        return m
    }
    /// A dark slab one pixel larger than the letters, so sky and snow never show through them.
    static func backing(_ g: Glyph) -> Mesh {
        var m = Mesh(), cells = Set<Int>(); let u = unit(g), d = Float(-0.085)
        for k in g.on { for dx in 0...2 { for dy in 0...2 { cells.insert((k / 4096 + dy) * 4096 + k % 4096 + dx) } } }        // stored one step up and right
        func has(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && cells.contains(y * 4096 + x) }
        for k in cells {
            let x = k % 4096, y = k / 4096, X = Float(x - 1) * u, Y = Float(y - 1) * u, b = d - 0.1
            let first = m.uv.count; defer { for i in first..<m.uv.count { m.uv[i] = [Float(x - 1), Float(y - 1)] } }
            m.quad([X, Y, d], [X + u, Y, d], [X + u, Y + u, d], [X, Y + u, d], .white, .init(repeating: 0.16))
            if !has(x, y + 1) { m.quad([X, Y + u, d], [X + u, Y + u, d], [X + u, Y + u, b], [X, Y + u, b], .white, .init(repeating: 0.24)) }
            if !has(x - 1, y) { m.quad([X, Y, b], [X, Y, d], [X, Y + u, d], [X, Y + u, b], .white, .init(repeating: 0.1)) }
            if !has(x + 1, y) { m.quad([X + u, Y, d], [X + u, Y, b], [X + u, Y + u, b], [X + u, Y + u, d], .white, .init(repeating: 0.1)) }
        }
        return m
    }
    /// Flat text with the game's drop shadow, one image pixel per font pixel.
    static func image(_ parts: [(String, SIMD3<Double>)]) -> CGImage {
        let gs = parts.map { (glyph($0.0), $0.1) }, tall = gs.map { $0.0.h }.max() ?? 8
        var p = Pixels(w: max(1, gs.reduce(0) { $0 + $1.0.w }) + 1, h: tall + 1)
        for pass in 0..<2 { var ox = 0
            for (g, c) in gs {
                let k = pass == 0 ? 63.0 : 255, o = 1 - pass
                for e in g.on { p[ox + e % 4096 + o, tall - 1 - e / 4096 + o] = [UInt8(c.x * k), UInt8(c.y * k), UInt8(c.z * k), 255] }
                ox += g.w
            } }
        return p.image
    }
}

/// Builds body parts from a standard 64×64 player skin, using the same layout and sizes as the game.
enum Skin {
    static let sheet: Pixels = GameFiles.read("entity/player/wide/steve") ?? {
        var p = Pixels(w: 64, h: 64)
        for y in 0..<32 { for x in 0..<64 { p[x, y] = y >= 20 && y < 24 && x >= 40 ? [0, 160, 160, 255] : [185, 132, 105, 255] } }
        return p
    }()
    /// The same skin with the shirt sleeves rolled all the way up, for the arms he sees in front of him.
    static let bare: Pixels = {
        var p = sheet
        for (u, v) in [(40, 16), (32, 48)] { for y in v..<v + 16 { for x in u..<u + 16 where p[x, y].z > p[x, y].x || (y < v + 4 && x < u + 8) { let q = v + 10 + (x * 3 + y * 5) % 5; p[x, y] = sheet[x, q] } } }
        return p
    }()
    /// Origin (u, v) and size in skin pixels; 16 pixels make one block.
    static func part(_ u: Int, _ v: Int, _ w: Int, _ h: Int, _ d: Int, grow: CGFloat = 0, bare: Bool = false) -> SCNNode {
        let sheet = bare ? Skin.bare : Skin.sheet
        func face(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ light: CGFloat) -> SCNMaterial {
            let m = Atlas.material(sheet.image.cropping(to: CGRect(x: x, y: y, width: w, height: h))!); m.multiply.contents = NSColor(white: light, alpha: 1)
            if grow > 0 { m.shaderModifiers = [.fragment: "if (_surface.diffuse.a < 0.4) { discard_fragment(); }"] }
            return m
        }
        let b = SCNBox(width: CGFloat(w) / 16 + grow, height: CGFloat(h) / 16 + grow, length: CGFloat(d) / 16 + grow, chamferRadius: 0)
        b.materials = [face(u + d, v + d, w, h, 0.9), face(u + d + w, v + d, d, h, 0.65), face(u + 2 * d + w, v + d, w, h, 0.9), face(u, v + d, d, h, 0.75), face(u + d, v, w, d, 1), face(u + d + w, v, w, d, 0.6)]
        return SCNNode(geometry: b)
    }
}

/// Where he is looking. Every few seconds he picks something new: a tilt of 5-6 degrees to one side, a glance, or back to centre.
enum Head {
    struct Pose { var yaw = 0.0, pitch = 0.0, roll = 0.0 }           // radians
    static let every = 4.2
    private static func target(_ n: Int) -> Pose {
        let r = hash(n, 11), deg = Double.pi / 180, lr: Double = hash(n, 12) < 0.5 ? -1 : 1
        let roll = n %% 2 == 0 ? 0 : (n / 2 %% 2 == 0 ? 1.0 : -1) * (5 + hash(n, 13)) * deg       // alternate sides, with a level spell between
        return Pose(yaw: lr * (r < 0.55 ? 2 + r * 5 : 7) * deg, pitch: (hash(n, 14) * 5 - 2.2) * deg, roll: roll)
    }
    static func pose(_ t: Double) -> Pose {
        let n = Int(floor(t / every)), a = target(n - 1), b = target(n), x = min(1, (t / every - Double(n)) * every / 1.5), e = x * x * x * (x * (x * 6 - 15) + 10)      // starts and stops gently
        return Pose(yaw: a.yaw + (b.yaw - a.yaw) * e + sin(t * 0.7) * 0.004, pitch: a.pitch + (b.pitch - a.pitch) * e + sin(t * 0.9) * 0.003, roll: a.roll + (b.roll - a.roll) * e)
    }
}

/// One moment of walking. `n` counts steps; each whole number is a heel touching the ground, right foot on even ones.
struct Gait {
    var rise = 0.0, sway = 0.0, surge = 0.0, pitch = 0.0, roll = 0.0, yaw = 0.0, swing = 0.0, arms = 0.0, liftRight = 0.0, liftLeft = 0.0
    init(_ n: Double, stepTime T: Double) {
        let i = floor(n), u = n - i, foot: Double = Int(i) %% 2 == 0 ? 1 : -1, tau = 2 * Double.pi
        func v(_ k: Double) -> Double { 0.86 + 0.28 * hash(Int(k), 51) }                                   // no two steps are quite the same
        let vary = v(i) + (v(i + 1) - v(i)) * (u * u * (3 - 2 * u)), bob = -cos(tau * (u - 0.07)) - 0.18 * cos(2 * tau * (u - 0.05)), strike = exp(-u * T * 22) * sin(u * T * 75)
        rise = 0.032 * bob * vary - 0.012 * strike                    // lowest just after the heel lands, highest over the standing leg
        sway = foot * sin(.pi * u) * 0.03 * vary                        // weight moves over the foot he is standing on
        surge = -0.016 * sin(tau * u)                                   // each landing brakes him a little, each push speeds him up
        pitch = -0.011 * bob * vary - 0.004 * strike; roll = -foot * sin(.pi * u) * 0.007
        swing = foot * cos(.pi * u); yaw = -swing * 0.006
        arms = sin(.pi * (n - 0.08) + .pi / 2)                           // arms follow the legs a moment late, and never stop dead
        let through = max(0, sin(.pi * min(1, u * 1.15))); liftRight = foot < 0 ? through : 0; liftLeft = foot > 0 ? through : 0
    }
}

final class BlockWorld {
    struct Phrase { var words: [(word: Word, z: Float, y: Float, glyph: Letters.Glyph)]; var start: Double; var appear: Double; var gone: Double; var x: Double; var scale: Double; var width: Double; var ground = 0.0 }
    /// A stretch of places you can walk between without a portal.
    struct World { var first: Int; var last: Int }
    static let warm: Void = { _ = Atlas.texture; _ = Skin.sheet; _ = Letters.glyph("a"); _ = GameHUD.art; _ = Models.mobs; Cast.rehearse() }()
    let scene = SCNScene(), camera = SCNNode(), trip = Trip()
    /// The view chosen by pinching: 0 = through his eyes, 1 = from behind. nil = it changes by itself (only used in the checks).
    static var hold: Double?
    /// Lets a single-place preview use the generated Nether or End.
    static var trueOnly = false
    /// The stronghold and the dragon come in every second song. All screens showing the same song agree, and the turn is remembered.
    static var turn: (id: String, below: Bool)?
    static func goesBelow(_ id: String) -> Bool {
        if let t = turn, t.id == id { return t.below }
        let d = UserDefaults.standard, next = !(turn?.below ?? d.bool(forKey: "wentBelow")); turn = (id, next); if fixedSeed == nil { d.set(next, forKey: "wentBelow") }; return next
    }
    static var route: [(Stage, Double)]?
    static let below: [(Stage, Double)] = [(.fortress, 6), (.stronghold, 13), (.dragon, 16), (.endCity, 300)]
    private var held = 0.0, heldSet = false; private(set) var farNow = 0.0
    private let arm = SCNNode(), sun = SCNNode(), clouds = SCNNode(), dragon = Models.Dragon(), portal = Models.netherPortal(), mouth = Mouth()
    private(set) var phrases: [Phrase] = [], legs: [Leg] = [], places: [Leg] = [], worlds: [World] = []
    private var roots: [Int: SCNNode] = [:], chunks: [SIMD2<Int>: SCNNode] = [:], pending: Set<SIMD2<Int>> = [], mobs: [SIMD2<Int>: SCNNode] = [:], generation = 0
    private var broken: [SIMD2<Int>: (before: SCNGeometry, after: SCNGeometry, at: Double)] = [:], steps: [Double] = []
    private(set) var encounters: [Encounter] = [], endings: [Breaking] = []
    private let cast = Cast(), arm2 = SCNNode(), me = Rig(), boat = Boat(), water = SCNNode(), weather = Weather(), cloud = Atlas.material(NSColor(white: 1, alpha: 0.85))
    private(set) var mood = Mood()
    private var fronts: [Double] = [], runs = 0.0, manner = 0.0, seed = 0, songID = ""
    private(set) var flipping = false, leaping = false
    static var sideView: Double?, fixedStyle: Double?
    static var quickNight = false                                    // night falls within seconds, for the preview
    private var lit: [SCNMaterial] = []
    /// People, animals and the boat stand in the same light as the land. Each picture remembers its own brightness in its name.
    private func shade(_ l: SIMD3<Double>) {
        if lit.isEmpty {
            var seen: Set<ObjectIdentifier> = []
            for top in [me.root, arm, arm2, boat.root, cast.stage] + Models.mobs.values { top.enumerateHierarchy { n, _ in for m in n.geometry?.materials ?? [] where m.blendMode == .replace && seen.insert(ObjectIdentifier(m)).inserted {
                if m.name == nil { m.name = "\((m.multiply.contents as? NSColor)?.usingColorSpace(.genericGray)?.whiteComponent ?? 1)" }; lit.append(m) } } }
        }
        for m in lit { let k = Double(m.name ?? "") ?? 1; m.multiply.contents = NSColor(srgbRed: min(1, k * l.x), green: min(1, k * l.y), blue: min(1, k * l.z), alpha: 1) }
    }
    static var fixedSeed: Int?                                       // for the checks; otherwise every play is new
    private static let ripples: [CGImage] = {
        guard let t = GameFiles.read("block/water_still") else { return [] }
        return (0..<t.h / 16).map { f in var p = Pixels(w: 16, h: 16); for y in 0..<16 { for x in 0..<16 { let c = Double(t[x, f * 16 + y].x) / 255; p[x, y] = [UInt8(min(255, c * 63 * 1.25) * 0.86), UInt8(min(255, c * 118 * 1.25) * 0.86), UInt8(min(255, c * 228 * 1.25) * 0.86), 219] } }; return p.image }
    }()
    private var shown: [Int: SCNNode] = [:], leaving: [(node: SCNNode, kind: Breaking, since: Double, base: Double, line: Phrase)] = []
    private var key = "", lastPos: Double?, lastT = 0.0, stride = 0.0, drag = Head.Pose(), skyKey = -1, lastWorld = 0, gaze = 0.0
    private let plain = BlockWorld.ink(.white), hot = BlockWorld.ink(NSColor(srgbRed: 1, green: 0.85, blue: 0.2, alpha: 1)), q = DispatchQueue(label: "terrain", qos: .userInitiated)

    /// The End's speckled sky, as dim as the game draws it, on all six sides.
    static let endSky: Any? = GameFiles.read("environment/end_sky").map { t in
        var p = Pixels(w: t.w * 4, h: t.h * 4)
        for y in 0..<p.h { for x in 0..<p.w { let c = t[x % t.w, y % t.h]; p[x, y] = [UInt8(Double(c.x) * 0.3), UInt8(Double(c.y) * 0.3), UInt8(Double(c.z) * 0.3), 255] } }
        return Array(repeating: p.image, count: 6)
    }
    static func ink(_ c: NSColor) -> SCNMaterial { let m = Atlas.material(c); m.shaderModifiers = [.geometry: Breaking.shader]; Breaking.set(m, Breaking.still); return m }

    init() {
        _ = BlockWorld.warm
        let c = SCNCamera(); c.fieldOfView = 70; c.projectionDirection = .vertical; c.zFar = 220; c.zNear = 0.05; camera.camera = c
        ([camera, sun, clouds, portal.0, mouth.root] + (dragon.map { [$0.root] } ?? [])).forEach(scene.rootNode.addChildNode)
        portal.0.isHidden = true; dragon?.root.isHidden = true; dragon?.root.scale = SCNVector3(1.35, 1.35, 1.35)
        let s = SCNPlane(width: 34, height: 34), sm = Atlas.material(GameFiles.read("environment/celestial/sun")?.image ?? NSColor(red: 1, green: 0.97, blue: 0.75, alpha: 1) as Any)
        sm.fogOff(); sm.blendMode = .add; sm.writesToDepthBuffer = false; s.materials = [sm]; sun.geometry = s; sun.eulerAngles.y = -.pi / 2; sun.renderingOrder = -10
        let white = cloud; white.fogOff(); white.blendMode = .alpha; scene.rootNode.addChildNode(weather.root)
        for i in 0..<26 {
            let b = SCNBox(width: 8 + hash(i, 1) * 12, height: 2, length: 8 + hash(i, 2) * 14, chamferRadius: 0); b.materials = [white]
            let n = SCNNode(geometry: b); n.position = SCNVector3(hash(i, 3) * 160, 34 + CGFloat(i) * 0.11, hash(i, 4) * 170 - 85); clouds.addChildNode(n)
        }
        // Steve's right arm, held the way the game shows an empty hand.
        arm.addChildNode(Skin.part(40, 16, 4, 12, 4, bare: true))
        arm.enumerateHierarchy { n, _ in n.renderingOrder = 50 }
        arm2.addChildNode(Skin.part(32, 48, 4, 12, 4, bare: true)); arm2.enumerateHierarchy { n, _ in n.renderingOrder = 50 }
        camera.addChildNode(arm); camera.addChildNode(arm2)
        for k in Encounter.Kind.allCases { _ = cast.play(Encounter(kind: k, stage: .plains, x: 0, side: 1, leg: 0), -2.6, -11, 1, trip) }; _ = cast.play(nil, 0, 0, 0, trip)       // everyone is ready before the walk starts
        me.skin(Skin.sheet); scene.rootNode.addChildNode(me.root); scene.rootNode.addChildNode(boat.root); boat.root.isHidden = true        // his own body, seen when he looks down or from behind
        water.isHidden = true; scene.rootNode.addChildNode(water)
    }

    /// Plans the journey and splits the lines into short signs across the path, placed so he walks through each one as it finishes.
    func load(_ lines: [Line], id: String, only: Stage? = nil, run: Bool = false, third: Bool = false, tour: Bool = false) {
        let earth = only?.real == true || only == nil || BlockWorld.trueOnly ? RealWorld.ready : nil
        let k = "\(earth == nil ? 0 : 1)\(id)#\(lines.count)#\(lines.first?.start ?? 0)"; guard k != key else { return }
        key = k; clear()
        if songID != id || only != nil { songID = id; seed = BlockWorld.fixedSeed.map { f in id.unicodeScalars.reduce(f) { ($0 &* 31 &+ Int($1.value)) & 0xffffff } } ?? Int.random(in: 1..<0xffffff) }
        mood = Mood(lines)
        if let only { let g = Plan.gait(mood.feel(0), only); legs = [Leg(stage: only, t0: 0, t1: 900, x0: 0, run: run, third: third, gait: g)]; places = legs; if tour { legs[0].t1 = 7; legs.append(Leg(stage: only, t0: 7, t1: 900, x0: legs[0].x1, run: run, third: true, gait: g)) } } else { (places, legs) = Plan.make(lines, seed: seed, mood: mood, real: earth != nil, sea: earth?.boats.isEmpty == false, sand: earth?.has("desert") == true, deep: earth.map { e in Set([Stage.nether, .endCity].filter { e.has("", dim: $0 == .nether ? 1 : 2) }) } ?? [], below: id.isEmpty || earth == nil || BlockWorld.route != nil || BlockWorld.goesBelow(id)) }
        if only == nil, let r = BlockWorld.route {                         // a short trip through given places, for the preview
            places = []; legs = []; var t = 0.0, x = 0.0
            for (st, secs) in r { let l = Leg(stage: st, t0: t, t1: t + secs, x0: x); places.append(l); legs.append(l); t += secs; x = l.x1 }
        }
        real = earth; settle()
        worlds = []; for i in legs.indices { if let w = worlds.last, legs[w.last].stage.world == legs[i].stage.world, legs[w.last].site == legs[i].site { worlds[worlds.count - 1].last = i } else { worlds.append(World(first: i, last: i)) } }
        steps = [0]; for l in legs { steps.append(steps.last! + (l.x1 - l.x0) * l.cadence) }
        encounters = Encounter.plan(places, legs, seed: seed, mood: mood).compactMap { e in
            guard legs[e.leg].site >= 0, let real else { return e }; let s = sites[legs[e.leg].site], X = Int(e.x), here = real.foot(s, e.x); var e = e
            // Somewhere dry and level beside the path, on the other side if need be.
            for side in [e.side, -e.side] { let Z = Int((side * 5).rounded()); if let f = real.floor(s, X, Z), abs(Double(f) - here) <= 1.6, [-1, 0, 1].allSatisfy({ real.dry(s, X + $0, Z) || (real.floor(s, X + $0, Z) != nil && real.land.water[{ let p = s.at(X, Z); return real.land.i(p.0, p.1) }()] == Surface.none) }) { e.side = side; e.base = Double(f); if e.kind == .tree, s.hot && !s.biome.contains("savanna") || s.snowy { e.kind = .diamonds }; return e } }
            return nil
        }
        var groups: [[[Word]]] = []
        for l in lines {
            var rows: [[Word]] = [[]]
            for w in l.words {
                if !rows.last!.isEmpty && rows.last!.reduce(w.text.count, { $0 + $1.text.count + 1 }) > 15 { rows.append([]) }
                rows[rows.count - 1].append(w)
            }
            var i = 0
            while i < rows.count { let n = rows.count - i == 3 ? 1 : 2; groups.append(Array(rows[i..<min(rows.count, i + n)])); i += n }
        }
        groups = groups.filter { !$0[0].isEmpty }
        endings = groups.contains { mood.feel($0[0][0].start).top > 0.02 } ? Breaking.order(groups.map { mood.feel($0[0][0].start) }, seed: seed) : Breaking.order(max(1, groups.count), seed: seed)
        phrases = groups.enumerated().map { i, rows in
            let how = Breaking.force ?? endings[i], room0 = how == .portal ? (legs[self.leg(at: rows[0][0].start)].run ? 11.5 : 9) : [.fallingSand, .domino, .spin, .mined, .balloons, .hop, .rainfall, .fireworks].contains(how) ? 6 : 4.8                                        // how far off it still is when it goes
            let start = rows[0][0].start, end = max(start + 0.3, rows.last!.last!.end), leg = legs[self.leg(at: start)], pace = leg.pace, li = self.leg(at: start), lastHere = li + 1 < legs.count && (legs[li + 1].stage.world != leg.stage.world || legs[li + 1].site != leg.site)
            let next = i + 1 < groups.count ? groups[i + 1][0].first?.start ?? end : end + 9, ahead = max(9, pace * (min(end, next) - start) + room0 + 2)
            var out: [(word: Word, z: Float, y: Float, glyph: Letters.Glyph)] = [], widest: Float = 0
            for (r, row) in rows.enumerated() {
                let gs = row.map { Letters.glyph($0.text) }, gap: Float = 0.36, w = gs.reduce(-gap) { $0 + Float($1.w) * Letters.unit($1) + gap }; widest = max(widest, w)
                var z = -w / 2
                for (word, g) in zip(row, gs) { out.append((word, z, Float(rows.count - 1 - r) * 0.98, g)); z += Float(g.w) * Letters.unit(g) + gap }
            }
            // He reaches the sign at `reach`; if the next one starts sooner, or the place changes, it breaks early to clear the view.
            let reach = start + (ahead - room0) / pace, wide = Double(max(widest, 0.1)), fit = min(1.0, 6.6 / wide)          // breaks well before his face
            let room: Double = leg.stage == .fortress ? 9.6 : leg.stage == .stronghold ? 11 : 99                          // fits between the fortress arches
            let near: Double = max(1, min(2.4, ahead / 9)), scale: Double = min(room / wide, fit * near)
            let gone: Double = max(rows.last!.last!.start + 0.15, min(reach, next - 0.15, leg.t1 - (lastHere && (leg.stage == .stronghold || leg.stage == .endCity) ? 1.3 : 0.1)))
            return Phrase(words: out, start: start, appear: start - 0.45, gone: gone, x: walkerX(start) + ahead, scale: scale, width: wide)
        }
        if let real { for i in phrases.indices { let l = legs[leg(at: phrases[i].gone - 0.01)]; if l.site >= 0 { phrases[i].ground = l.stage.boat ? 63 : real.crest(sites[l.site], min(phrases[i].x, l.x1 + 6)) } } }
        for i in phrases.indices {                                         // only one sign at a time, and never before its place is reached
            if i > 0 { phrases[i].appear = min(phrases[i].start, max(phrases[i].appear, phrases[i - 1].gone)) }
            phrases[i].appear = min(phrases[i].start, max(phrases[i].appear, legs[leg(at: phrases[i].start)].t0))
        }
        // When nobody is singing for a while he looks down at his feet.
        let lulls = zip(phrases, phrases.dropFirst()).filter { $1.appear - $0.gone > 4 }.map { $0.0.gone + 1 }
        func fits(_ g: Double, _ need: Double) -> Leg? { let l = legs[leg(at: g)]; return g > l.t0 + 2 && g + need < l.t1 - 1 && l.stage != .dragon ? l : nil }
        fronts = lulls.filter { let l = fits($0, 3); return BlockWorld.hold != nil ? l != nil : l?.third ?? false }        // the view swings round to his face
    }
    func clear() {
        shown.values.forEach { $0.removeFromParentNode() }; leaving.forEach { $0.node.removeFromParentNode() }; roots.values.forEach { $0.removeFromParentNode() }
        shown = [:]; leaving = []; cast.stage.removeFromParentNode(); encounters = []; broken = [:]; roots = [:]; chunks = [:]; mobs = [:]; pending = []; generation += 1; phrases = []; lastPos = nil; skyKey = -1
    }
    func leg(at t: Double) -> Int { max(0, (legs.firstIndex { t < $0.t1 } ?? legs.count) == legs.count ? legs.count - 1 : legs.firstIndex { t < $0.t1 }!) }
    private func world(_ li: Int) -> Int { worlds.firstIndex { $0.first <= li && li <= $0.last }! }
    /// True when the ground under and just ahead of him is there.
    func grounded(_ t: Double) -> Bool { let w = world(leg(at: t)), c = Int(floor(scroll(w, walkerX(t)) / 16)); return (c...c + 2).allSatisfy { chunks[[w, $0]] != nil } }
    func walkerX(_ t: Double) -> Double { let l = legs[leg(at: t)]; return l.x0 + (t - l.t0) * l.pace }

    /// The dragon is fast, so the islands below pass quicker than the words do.
    private func scroll(_ w: Int, _ X: Double) -> Double { let l = legs[worlds[w].first]; return l.stage == .dragon ? l.x0 + (X - l.x0) * 3 : X }
    /// Gives every place that wants one a random piece of the saved world.
    private func settle() {
        sites = []; guard let real else { return }
        var used: [String] = []
        for (n, p) in places.enumerated() where p.stage.real || p.stage == .nether || p.stage == .endCity {
            let end = legs.last { $0.t0 < p.t1 - 0.01 }!.x1, all = Int(end - p.x0) + 8, need = all > 400 ? 100 : all, dim = p.stage == .nether ? 1 : p.stage == .endCity ? 2 : 0
            if var s = real.site(p.stage.boat, need: need, x0: Int(p.x0.rounded()), seed: seed, n, dim: dim, not: Set(used.suffix(6))) {
                used.append(s.biome)
                if dim == 2, all <= 400, n + 1 < places.count { let g = Int(end.rounded()) - 2; s.gate = g; s.level = real.floor(s, g - 7, 0) ?? 63; s.flat = g - 7...g + 8 }
                sites.append(s); for i in legs.indices where legs[i].t0 >= p.t0 - 0.01 && legs[i].t0 < p.t1 - 0.01 { legs[i].site = sites.count - 1 }; places[n].site = sites.count - 1 }
        }
    }
    private(set) var sites: [RealWorld.Site] = [], real: RealWorld?
    /// How high the ground is at a point of the way; 0 in the made-up places, which are flat.
    func rise(_ X: Double, _ leg: Leg) -> Double { guard leg.site >= 0, let real else { return 0 }; return leg.stage.boat ? 63 : real.foot(sites[leg.site], X) }
    private func terrain(_ w: Int) -> Terrain {
        let ls = Array(legs[worlds[w].first...worlds[w].last]), out = worlds[w].last + 1 < legs.count ? legs[worlds[w].last + 1].stage : nil
        return Terrain(stage: { x in ls.last { Double(x) >= $0.x0.rounded() }?.stage ?? ls[0].stage }, from: Int(ls[0].x0), to: Int(ls.last!.x1.rounded()), exit: out, rivers: ls.filter { $0.stage == .river }.reduce(into: [(Int, Int)]()) { o, l in if let e = o.last, e.1 == Int(l.x0.rounded()) { o[o.count - 1].1 = Int(l.x1.rounded()) } else { o.append((Int(l.x0.rounded()), Int(l.x1.rounded()))) } }, mood: { [mood] x in guard let l = ls.last(where: { Double(x) >= $0.x0 }) else { return mood.feel(ls[0].t0) }; return mood.feel(l.t0 + (Double(x) - l.x0) / l.pace) })
    }
    private func root(_ w: Int) -> SCNNode { roots[w] ?? { let n = SCNNode(); scene.rootNode.addChildNode(n); roots[w] = n; return n }() }
    private func need(_ w: Int, _ want: ClosedRange<Int>, now: (Int) -> Bool) {
        for i in want where chunks[[w, i]] == nil {
            let k = SIMD2(w, i), home = legs[worlds[w].first], hits = encounters.filter { e in e.boom != nil && worlds[w].first <= e.leg && e.leg <= worlds[w].last && Int(e.x) + 4 >= i * 16 && Int(e.x) - 4 < (i + 1) * 16 }
            if home.site >= 0, let real {
                let s = sites[home.site], room = encounters.filter { $0.leg >= worlds[w].first && $0.leg <= worlds[w].last && abs($0.x - Double(i * 16 + 8)) < 14 }.map { SIMD2(Int($0.x), Int($0.z.rounded())) }, pits = hits.map { SIMD2(Int($0.x), Int($0.z.rounded())) }
                func cut() -> (SCNGeometry, SCNGeometry?, SCNGeometry?) { let a = real.slice(s, i, clear: room); return (a.land.geometry(real.atlas.material), a.water.v.isEmpty ? nil : a.water.geometry(real.atlas.water), pits.isEmpty ? nil : real.slice(s, i, clear: room, craters: pits).land.geometry(real.atlas.material)) }
                func lay(_ g: (SCNGeometry, SCNGeometry?, SCNGeometry?)) {
                    let n = SCNNode(geometry: g.0); if let w = g.1 { let c = SCNNode(geometry: w); c.renderingOrder = 4; n.addChildNode(c) }; root(w).addChildNode(n); chunks[k] = n
                    if let b = g.2, let e = hits.first { broken[k] = (g.0, b, walkerX(e.at + e.boom!)) }
                }
                if now(i) { lay(cut()) } else if !pending.contains(k) { pending.insert(k); let g = generation; q.async { let m = cut(); DispatchQueue.main.async { guard g == self.generation else { return }; self.pending.remove(k); if self.chunks[k] == nil { lay(m) } } } }
                continue
            }
            let t = terrain(w)
            func make() -> (SCNGeometry, SCNGeometry?) {
                var hole = t; hole.craters = hits.map { SIMD2(Int($0.x), Int($0.z)) }
                return (t.chunk(i).geometry(Atlas.material), hits.isEmpty ? nil : hole.chunk(i).geometry(Atlas.material))
            }
            func place(_ g: (SCNGeometry, SCNGeometry?)) {
                let n = SCNNode(geometry: g.0); root(w).addChildNode(n); chunks[k] = n
                if let b = g.1, let e = hits.first { broken[k] = (g.0, b, walkerX(e.at + e.boom!)) }
            }
            if now(i) { place(make()) } else if !pending.contains(k) {
                pending.insert(k); let g = generation
                q.async { let m = make(); DispatchQueue.main.async { guard g == self.generation else { return }; self.pending.remove(k); if self.chunks[k] == nil { place(m) } } }
            }
        }
    }

    func update(pos: Double, clock: Double, palette: Palette, bass: Double, wait: Bool = false) {
        guard !legs.isEmpty else { return }
        SCNTransaction.begin(); SCNTransaction.disableActions = true; defer { SCNTransaction.commit() }
        let dt = min(0.1, max(0, clock - lastT)); lastT = clock
        let step = pos - (lastPos ?? pos), jumped = lastPos == nil || abs(step) > 1.5; lastPos = pos
        let li = leg(at: pos), L = legs[li], st = L.stage, X = walkerX(pos), wi = world(li), W = worlds[wi], XS = scroll(wi, X)

        // Land around him, plus the start of the next world so the change is instant.
        let c = Int(floor(XS / 16)); need(wi, c - 1...c + 6) { wait || jumped && abs($0 - c) < 2 }
        if wi + 1 < worlds.count, legs[W.last].t1 - pos < 7 { let n = Int(floor(legs[W.last].x1 / 16)); need(wi + 1, n - 1...n + 4) { _ in wait } }
        for (k, n) in chunks where k.x < wi || k.x > wi + 1 || (k.x == wi && (k.y < c - 1 || k.y > c + 6)) { n.removeFromParentNode(); chunks[k] = nil; broken[k] = nil }
        for (k, b) in broken { if let n = chunks[k] { let g = X >= b.at ? b.after : b.before; if n.geometry !== g { n.geometry = g } } }
        for (w, n) in roots { n.isHidden = w != wi; if w < wi || w > wi + 1 { n.removeFromParentNode(); roots[w] = nil } }
        if wi != lastWorld { lastWorld = wi; leaving.forEach { $0.node.removeFromParentNode() }; leaving = [] }
        let up = rise(X, L); root(wi).position = SCNVector3(X - XS, -up, -0.5)                         // half a block across, so he walks down the middle
        populate(wi, X, clock, st, mood.feel(pos).happy)
        signs(pos, clock, jumped, st, up)

        // Getting from one world to the next.
        let tin = pos - legs[W.first].t0, left = legs[W.last].t1 - pos, fresh = W.first > 0, leads = W.last + 1 < legs.count ? legs[W.last + 1].stage : nil, came = fresh ? legs[W.first - 1].stage : nil
        let open0 = st.world == 0; var y = 0.0, look = 0.0, shake = 0.0, wobble = 0.0; trip.purple = 0; trip.black = 0; trip.hearts = 10; trip.hurt = 0
        portal.0.isHidden = !(leads == .nether && left < 12)
        if leads == .nether {
            portal.0.position = SCNVector3(legs[W.last].x1 + 0.1, 1 + (L.site >= 0 ? rise(legs[W.last].x1 + 0.5, L) - up : 0), 0); y = ease((1.3 - left * L.pace) / 0.8)           // the frame stands on the ground, so he steps up into it
             let f = Int(clock * 16) % 32; portal.1.diffuse.contentsTransform = SCNMatrix4Translate(SCNMatrix4MakeScale(1, 1.0 / 32, 1), 0, CGFloat(f) / 32, 0)
            let k = max(0, 1 - left / 1.6); trip.purple = k * k * 0.8; wobble = k
        }
        if came?.world == 0, st.world == 1 { let k = max(0, 1 - tin / 1.5); trip.purple = k * 0.85; wobble = k }
        if came?.world == 1, st.world == 0 { trip.purple = max(0, 1 - tin / 1.2) * 0.85 }; if st.world == 1, leads?.world == 0 { trip.purple = max(0, 1 - left / 0.8) }          // and back up again
        if leads == .stronghold { let f = max(0, 0.6 - left); y = -11 * f * f; look = -min(0.7, f * 1.6); trip.black = max(0, (f - 0.38) / 0.2) }        // the floor gives way
        // Into the end portal: he stops at the rim, tips over stiff as a board with his feet as the hinge, and lands face down in it.
        var topple = 0.0, eyeX = X
        if (st == .stronghold && leads != nil) || (st == .endCity && leads != nil), left < 1.2 {
            let a = 1.2 - left, v = L.pace, f = min(1, max(0, (a - 0.3) / 0.82)); topple = .pi / 2 * pow(f, 2.5) * 0.985
            let gap = 1.2 * v - 3.7, slow = 2 * gap / v                                                          // from any speed he comes to rest right at the rim
            eyeX = legs[W.last].x1 - 3.7 - gap + (a < slow ? v * (a - a * a / (2 * slow)) : gap) + 1.63 * sin(topple); y = 1.63 * (cos(topple) - 1) - 0.1 * topple; look = -topple
            trip.black = max(0, (a - 1.12) / 0.06)
        }
        // Coming out the other side the same way: still face down, then he pushes himself up.
        func arrive(_ from: Double, _ fall: Double) {
            let f = min(1, tin / fall), up = ease((tin - fall - 0.25) / 0.95), a = 1.5 * (1 - up), hit = tin > fall ? exp(-(tin - fall) * 9) * cos((tin - fall) * 22) : 0
            topple = a; look = -a; eyeX = X + 0.9 * sin(a); y = from * (1 - f * f) + 1.63 * (cos(a) - 1) + 0.16 * sin(a) + 0.05 * hit; trip.black = max(0, 1 - tin / 0.3)
        }
        if fresh, st == .dragon { arrive(7, 0.75) }
        if came == .endCity { arrive(2.5, 0.45) }
        if fresh, st == .stronghold, tin < 4 {
            let f = min(1, tin / 0.8), after = max(0, tin - 0.8); y = 6.2 * (1 - f * f); look = -0.75 * (1 - ease(after / 0.7)); trip.black = max(0, 1 - tin / 0.35)
            if after > 0 { let hit = exp(-after * 7); y -= 0.55 * hit * cos(after * 9); shake = hit * 0.06 * sin(after * 38); trip.hurt = max(0, 1 - after / 0.45) * 0.45; trip.hearts = min(10, 6 + Int(after / 2.2)) }
        }
        if leads == .endCity { trip.purple = max(0, 1 - left / 0.5) }                                          // an ender pearl off the dragon's back
        if fresh, st == .endCity { trip.purple = max(0, 1 - tin / 0.7); y = 1.1 * max(0, 1 - tin / 0.35) }
        if fresh, came?.world == st.world { trip.purple = max(0, 1 - tin / 0.6) }; if leads?.world == st.world { trip.purple = max(trip.purple, 1 - left / 0.4) }          // an ender pearl to the next spot
        trip.toast = st; trip.toastAge = pos - (places.last { $0.t0 <= pos }?.t0 ?? 0) - 0.8

        // What is happening beside the path. The first of these within reach takes the stage.
        let near = st == .dragon ? nil : encounters.first { $0.leg >= W.first && $0.leg <= W.last && pos > $0.at - 8 && pos < $0.at + 1.6 }
        if near != nil, cast.stage.parent !== root(wi) { root(wi).addChildNode(cast.stage) }
        let jolt = cast.play(near, near.map { pos - $0.at } ?? 0, X, clock, trip); shake += jolt * 0.5; y += abs(jolt) * 0.4

        let feel = mood.feel(pos), gloom = feel.sad, joy = feel.happy, rage = feel.angry, rest = feel.calm, open = st.world == 0
        let dusk = BlockWorld.quickNight ? (pos - 5) / 5 : (pos - 25) / 55, dark = open ? rest * min(1, max(0, dusk)) : 0, flash = open ? Weather.flash(clock, rage) : 0
        shake += flash * 0.02 * sin(clock * 47)
        // A punch as a line is finished.
        var blow = 0.0
        if rage > 0.3, let p = phrases.last(where: { $0.gone - 0.16 <= pos }) { let u: Double = (pos - p.gone + 0.16) / 0.42; if u < 1 { blow = max(0, sin(Double.pi * max(0, u))) } }
        // The walk, from measurements of real heads: up and down once a step, side to side once every two steps, and the head tips
        // the opposite way to the body's rise and fall so the view stays on what he is looking at.
        let riding = st == .dragon, afloat = st.boat, moving = step > 0.0005 && !jumped && !riding && !afloat && abs(y) < 0.4 && topple < 0.02; stride += ((moving ? 1 : 0) - stride) * min(1, dt * 5)
        runs += ((L.run ? 1 : 0) - runs) * (wait ? 1 : min(1, dt * 4)); manner += ((BlockWorld.fixedStyle ?? (hash(li, seed % 997, 513) < 0.35 ? 1 : 0)) - manner) * (wait ? 1 : min(1, dt * 4))
        let pace = steps[li] + (X - L.x0) * L.cadence, g = Gait(pace, stepTime: 1 / max(0.1, L.cadence * L.pace)), k0 = stride * (1 + 0.55 * runs), breath = sin(clock * 1.5)
        let h = Head.pose(clock), soar = riding ? sin(clock * 1.7) * 0.16 : 0, bank = riding ? sin(clock * 0.45) * 0.07 : 0
        // Nobody walks a ruler line: he drifts a little from side to side and faces where he is drifting.
        let free = min(1, max(0, min(tin - 1, left - 2.5) / 2)) * (riding ? 0 : 1), roam = st == .wild ? 0.35 : 1, drift = roam * (sin(X * 0.13) * 0.24 + sin(X * 0.047 + 1) * 0.2) * free, lean = roam * (cos(X * 0.13) * 0.0312 + cos(X * 0.047 + 1) * 0.0094) * free
        camera.position = SCNVector3(eyeX + g.surge * k0, 1.63 + y + soar + g.rise * k0 + breath * 0.006, g.sway * k0 + h.roll * 0.35 + drift)        // tilting also leans the head sideways
        let calm = max(0, 1 - topple * 1.5), pitch = h.pitch * calm + look - (riding ? 0.1 : 0) + g.pitch * k0 + breath * 0.002 + (0.03 * rest - 0.05 * gloom) * calm, roll = h.roll * calm + bank + shake + g.roll * k0
        camera.simdOrientation = simd_quatf(angle: Float(-.pi / 2 + h.yaw * calm - 0.035 * gaze + g.yaw * k0 - lean), axis: [0, 1, 0]) * simd_quatf(angle: Float(pitch), axis: [1, 0, 0]) * simd_quatf(angle: Float(roll), axis: [0, 0, 1])
        let fov = 70 + (riding ? 7 : 9 * runs) + wobble * sin(clock * 5) * 7; camera.camera!.fieldOfView += (fov - camera.camera!.fieldOfView) * (wait ? 1 : min(1, dt * 5))
        // Arms belong to the body: they trail behind when the head turns, and each swings with the opposite leg.
        drag.yaw += (h.yaw - drag.yaw) * min(1, dt * 4); drag.pitch += (h.pitch - drag.pitch) * min(1, dt * 4); drag.roll += (h.roll - drag.roll) * min(1, dt * 4)
        let dy = h.yaw - drag.yaw, dp = h.pitch - drag.pitch
        for (n, s, base) in [(arm, 1.0, -0.6), (arm2, -1.0, -0.72)] {
            // Swinging from the shoulder: a hand comes up into view in front, a touch towards the middle, then drops out of sight behind.
            let f = -s * g.arms * k0, fwd = max(0, f)
            n.position = SCNVector3(s * (0.6 - 0.09 * fwd) + dy * 0.9, base + 0.11 * f + 0.05 * fwd * fwd + g.rise * k0 * 0.6 - dp * 0.8 + breath * 0.004 - 0.3 * min(1, topple), -0.62 - 0.17 * f)
            n.simdOrientation = simd_quatf(angle: Float(-(h.roll - drag.roll) + s * 0.05 * f), axis: [0, 0, 1]) * simd_quatf(angle: Float(0.3 * f), axis: [1, 0, 0])
                * simd_quatf(from: [0, 1, 0], to: simd_normalize([Float(s) * 0.32, -0.55, 0.78])) * simd_quatf(angle: Float(s) * 0.5, axis: [0, 1, 0])        // fist up and forward, shoulder behind you
        }
        if blow > 0 { arm.position.x -= CGFloat(0.42 * blow); arm.position.y += CGFloat(0.22 * blow); arm.position.z -= CGFloat(0.55 * blow) }
        // The boat, the river, and getting in and out.
        let trips = places.filter { $0.stage.boat && $0.t1 > pos - 3 && $0.t0 < pos + 9 && leg(at: $0.t0) >= W.first && leg(at: $0.t0) <= W.last }.first
        boat.root.isHidden = trips == nil; water.isHidden = trips == nil; var seat = 0.0, oar = 0.0
        if let r = trips {
            let sea = r.stage == .sail, a = r.x0.rounded() + (sea ? -40 : 1), b = walkerX(r.t1 - 0.01).rounded() + (sea ? 40 : -1), tr = pos - r.t0, tl = r.t1 - pos; water.isHidden = sea
            seat = sea ? 1 : afloat ? ease(tr / 0.7) * ease(tl / 0.7) : 0; oar = X * 1.05
            boat.row(oar, seat); let bx = min(max(X, a + 1.2), b - 1.2), sway = sin(clock * 1.1) * 0.03 + sin(oar) * 0.015
            boat.root.position = SCNVector3(bx + sin(oar + 0.6) * 0.09 * seat, -0.34 + sin(clock * 1.3) * 0.025, drift); boat.root.simdOrientation = simd_quatf(angle: Float(-lean), axis: [0, 1, 0]) * simd_quatf(angle: Float(sway), axis: [1, 0, 0]) * simd_quatf(angle: Float(-0.02 * cos(oar)), axis: [0, 0, 1])
            if water.name != "\(a) \(b)", !BlockWorld.ripples.isEmpty {
                water.name = "\(a) \(b)"; var m = Mesh(); m.quad([Float(a), -0.12, 7.5], [Float(b), -0.12, 7.5], [Float(b), -0.12, -7.5], [Float(a), -0.12, -7.5], .white, .one); let len = Float(b - a); m.uv = [[0, 15], [len, 15], [len, 0], [0, 0]]
                let w = Atlas.material(BlockWorld.ripples[0]); w.blendMode = .alpha; w.diffuse.wrapS = .repeat; w.diffuse.wrapT = .repeat; w.diffuse.mipFilter = .linear; w.writesToDepthBuffer = false; water.geometry = m.geometry(w); water.renderingOrder = 4
            }
            if !BlockWorld.ripples.isEmpty, !sea { water.geometry?.firstMaterial?.diffuse.contents = BlockWorld.ripples[Int(clock * 10) %% BlockWorld.ripples.count] }
        }
        if L.site >= 0, let w = real?.atlas.water, !BlockWorld.ripples.isEmpty { w.diffuse.contents = BlockWorld.ripples[Int(clock * 10) %% BlockWorld.ripples.count] }
        // From behind: the view slides out of his head, follows, and slides back in before anything that is best seen first hand.
        var far = L.third ? ease((pos - L.t0) / 0.9) : li > 0 && legs[li - 1].third ? 1 - ease((pos - L.t0) / 0.9) : 0
        if li > 0, L.third, legs[li - 1].third { far = 1 }
        if let to = BlockWorld.hold { held = wait || !heldSet ? to : held + max(-dt / 0.9, min(dt / 0.9, to - held)); heldSet = true; far = ease(held) }
        // Portals and falls are seen through his eyes for a moment; a pearl to the next spot keeps the chosen view.
        let stay = BlockWorld.hold != nil
        if W.first > 0, !(stay && came?.world == st.world) { far *= ease((tin - 2.6) / 0.9) }; if W.last + 1 < legs.count, !(stay && leads?.world == st.world) { far *= ease((left - 1.5) / 0.9) }
        farNow = far; let behind = BlockWorld.hold == nil ? L.third : held > 0.6
        let hop = seat > 0 && seat < 1 ? sin(seat * .pi) * 0.35 : 0, sit = seat * 0.62
        let round = fronts.last { $0 <= pos }.map { a in ease((pos - a) / 0.9) * (1 - ease((pos - a - 2.1) / 0.9)) } ?? 0
        let full = far > 0.12; me.root.isHidden = !full && seat < 0.3
        for n in [me.head, me.body, me.legR, me.legL] { n.isHidden = !full }; for n in [me.armR, me.armL] { n.isHidden = !full && seat < 0.3 }; for n in [arm, arm2] { n.isHidden = full || seat > 0.3 }
        me.rest(clock); me.root.position = SCNVector3(X + (full ? 0 : 0.1), y, drift + g.sway * k0 * 0.6); me.root.simdOrientation = simd_quatf(angle: Float(-.pi / 2 - lean), axis: [0, 1, 0])
        if seat > 0.3 { me.row(oar); me.root.position = SCNVector3(boat.root.position.x - 0.25, boat.root.position.y - 0.33 + CGFloat(hop), CGFloat(drift)) }
        else if riding { me.root.position.y = CGFloat(soar); me.legR.eulerAngles = SCNVector3(0.25, 0, 0.12); me.legL.eulerAngles = SCNVector3(-0.2, 0, -0.12); me.kneeR.eulerAngles.x = -0.35; me.kneeL.eulerAngles.x = -0.2; me.armR.eulerAngles.z = CGFloat(0.75 + bank * 3 + sin(clock * 1.7) * 0.12); me.armL.eulerAngles.z = CGFloat(-0.75 + bank * 3 - sin(clock * 1.9) * 0.12); me.upper.eulerAngles.x = -0.12 }        // arms out for balance
        else { me.move(pace, run: runs, amount: stride, turn: -lean * 0.8, style: manner); me.root.position.y += CGFloat(hop) }
        // How he carries himself: head down and arms heavy when sad, a swinging head and jumps for joy when happy.
        let turnKey = floor(pos / 2.6), leap = (pos - turnKey * 2.6) / 0.66
        if !riding { me.upper.eulerAngles.x -= CGFloat(0.1 * gloom); me.head.eulerAngles.x -= CGFloat(0.5 * gloom * (1 - round * 0.7)); me.head.eulerAngles.z += CGFloat(sin(.pi * pace) * 0.13 * joy) }
        if !riding, seat < 0.3 { for a in [me.armR, me.armL] { a.eulerAngles.x *= CGFloat(1 - 0.5 * gloom) } }
        if !riding { me.head.eulerAngles.x += CGFloat(0.16 * rest); me.upper.eulerAngles.x -= CGFloat(0.09 * rage) }
        if blow > 0, seat < 0.3 { let k = CGFloat(blow); me.armR.eulerAngles.x += (1.65 - me.armR.eulerAngles.x) * k; me.armR.eulerAngles.z *= 1 - k; me.elbowR.eulerAngles.x *= 1 - k; me.upper.eulerAngles.y += 0.45 * k }
        leaping = false; var bound = 0.0
        if !riding, !afloat, free >= 1, stride > 0.9, joy > 0.3, leap < 1, hash(Int(turnKey), seed % 997, 515) < 0.25 + 0.4 * joy, !(L.run && behind && pos - L.t0 > 2 && pos - L.t0 < 4.6) {
            leaping = true; let up = sin(.pi * leap), k = CGFloat(min(1, up * 1.6)); bound = 4 * leap * (1 - leap)
            me.root.position.y += CGFloat(bound * 1.0)
            for (a, e, s) in [(me.armR, me.elbowR, 1.0), (me.armL, me.elbowL, -1)] { a.eulerAngles.x += (2.75 - a.eulerAngles.x) * k; a.eulerAngles.z += (CGFloat(-s * 0.4) - a.eulerAngles.z) * k; e.eulerAngles.x += (0.15 - e.eulerAngles.x) * k }
        }
        // Now and then a running jump turns into a somersault.
        flipping = false
        if L.run, behind, L.t1 - L.t0 > 6.5, hash(li, seed % 997, 511) < 0.65 + 0.35 * joy - 0.6 * gloom {
            let u = (pos - L.t0 - 3.2) / 0.85
            if u > 0, u < 1, topple < 0.01 {
                flipping = true
                let turn = 2 * Double.pi * ease(u), tuck = sin(.pi * u), q = me.root.simdOrientation * simd_quatf(angle: Float(-turn), axis: [1, 0, 0]), c = SIMD3<Float>(0, 0.95, 0)
                for (l, k, a, e) in [(me.legR, me.kneeR, me.armR, me.elbowR), (me.legL, me.kneeL, me.armL, me.elbowL)] { l.eulerAngles.x += (1.5 - l.eulerAngles.x) * CGFloat(tuck); k.eulerAngles.x += (-1.9 - k.eulerAngles.x) * CGFloat(tuck); a.eulerAngles.x += (1.1 - a.eulerAngles.x) * CGFloat(tuck); e.eulerAngles.x += (1.3 - e.eulerAngles.x) * CGFloat(tuck) }
                me.root.simdPosition += c - q.act(c) + SIMD3(0, Float(4 * u * (1 - u) * 1.25), 0); me.root.simdOrientation = q
            }
        }
        // Sitting lowers his eyes; from behind, the view looks past him to the words.
        camera.position.y += CGFloat(bound * 0.55 + hop - sit + (seat > 0 ? sin(clock * 1.3) * 0.02 : 0)); camera.position.x += CGFloat(-0.25 * seat + sin(oar + 0.6) * 0.09 * seat)
        if far > 0.001 {
            let back = riding ? 8.0 : afloat ? 4.9 : 4.2, high = (riding ? 4.0 : 2.6) - sit * 0.4, side1 = hash(li, seed % 997, 512), side0 = li > W.first ? hash(li - 1, seed % 997, 512) : side1, orbit = (side0 + (side1 - side0) * ease((pos - L.t0) / 2.5) - 0.5) * 0.75 + sin(clock * 0.23) * 0.12 + .pi * round + (BlockWorld.sideView ?? 0)
            var p = SIMD3<Float>(Float(X - back * cos(orbit)), Float(y * 0.8 + soar * 0.6 + high - 0.7 * round + g.rise * k0 * 0.25), Float(drift + back * sin(orbit)))
            if L.site >= 0, let real {                                     // never inside a hill: it rises gently as a ledge comes near
                let px = Double(p.x), pz = Double(p.z) + 0.5, cx = Int(px.rounded(.down)), cz = Int(pz.rounded(.down)); var least = -99.0
                for a in cx - 3...cx + 3 { for b in cz - 3...cz + 3 { if let f = real.floor(sites[L.site], a, b) {
                    let u = max(0, Double(a) - px, px - Double(a + 1)), w = max(0, Double(b) - pz, pz - Double(b + 1)); least = max(least, Double(f) - up + 0.8 - 1.2 * (u * u + w * w).squareRoot()) } } }
                p.y = max(p.y, Float(min(least, 6)))
            }
            let ahead = BlockWorld.sideView != nil ? SIMD3<Float>(Float(X), 1, Float(drift)) : SIMD3<Float>(Float(X + 7), Float(1.75 + y * 0.8), 0), face = SIMD3<Float>(Float(X), Float(1.15 + soar), Float(drift)), d = ahead + (face - ahead) * Float(round) - p
            let q = simd_quatf(angle: atan2(-d.x, -d.z), axis: [0, 1, 0]) * simd_quatf(angle: atan2(d.y, simd_length(SIMD2(d.x, d.z))), axis: [1, 0, 0]) * simd_quatf(angle: Float(shake + bank * 0.5), axis: [0, 0, 1])
            camera.simdPosition += (p - camera.simdPosition) * Float(far); camera.simdOrientation = simd_slerp(camera.simdOrientation, q, Float(far))
        }
        dragon?.root.isHidden = !riding
        if riding, let r = dragon { r.fly(clock); r.root.position = SCNVector3(X + 3.3, soar, 0); r.root.eulerAngles = SCNVector3(0, -CGFloat.pi / 2, 0); r.root.simdOrientation = simd_quatf(angle: Float(bank), axis: [1, 0, 0]) * simd_quatf(angle: -Float.pi / 2, axis: [0, 1, 0]) }

        // Sky and fog; neighbouring lands fade into each other.
        let prev = li > W.first ? legs[li - 1].stage : st, mix = min(1, max(0, (pos - L.t0) / 3)), tone = joy - gloom, k = ((((li * 41 + Int(mix * 40)) * 81 + Int((tone + 1) * 40)) * 31 + Int(rage * 30)) * 31 + Int(rest * 30)) * 961 + Int(dark * 60) * 31 + Int(flash * 30)
        if k != skyKey {
            skyKey = k; var a = prev.sky + (st.sky - prev.sky) * mix, b = prev.fog + (st.fog - prev.fog) * mix
            // Overcast when sad, a deeper blue when happy, a black storm when angry, sunset and then night when calm; other worlds only lose a little of their light.
            let darkTop: SIMD3<Double> = open ? [0.24, 0.27, 0.33] : a * 0.6, darkLow: SIMD3<Double> = open ? [0.42, 0.46, 0.52] : b * 0.6
            a += (darkTop - a) * gloom * 0.92; b += (darkLow - b) * gloom * 0.92; if open { a += ([0.26, 0.56, 1] - a) * joy * 0.7; b += ([0.8, 0.92, 1] - b) * joy * 0.5 }
            func blend(_ t: SIMD3<Double>, _ l: SIMD3<Double>, _ k: Double) { a += (t - a) * k; b += (l - b) * k }
            if open { blend([0.075, 0.065, 0.1], [0.27, 0.2, 0.22], rage * 0.95); blend([0.27, 0.27, 0.52], [0.98, 0.56, 0.36], rest * 0.9); blend([0.012, 0.018, 0.065], [0.065, 0.09, 0.2], dark); blend([0.55, 0.57, 0.7], [0.72, 0.73, 0.84], flash * 0.7) }
            else if st.world == 1 { b *= 1 + 0.9 * rage }
            // What the light does to the land, and more gently to everyone in it.
            var l = SIMD3<Double>(repeating: 1); func light(_ t: SIMD3<Double>, _ k: Double) { l += (t - l) * k }
            light(open ? [0.62, 0.54, 0.6] : [1.12, 0.82, 0.76], rage); if open { light([1.02, 0.82, 0.68], rest); light([0.38, 0.46, 0.74], dark); light([1.15, 1.18, 1.3], flash * 0.7) }
            for (k, v) in [("lr", l.x), ("lg", l.y), ("lb", l.z)] { Atlas.set(v, k) }
            shade(l * (1 - 0.3 * gloom) + (SIMD3(repeating: 1) - l) * 0.12)
            for w in [water.geometry?.firstMaterial, real?.atlas.water] { w?.multiply.contents = NSColor(srgbRed: min(1, l.x) * (1 - 0.5 * gloom), green: min(1, l.y) * (1 - 0.42 * gloom), blue: min(1, l.z) * (1 - 0.5 * gloom), alpha: 1) }
            var p = Pixels(w: 2, h: 64)
            for y in 0..<64 { let c = a + (b - a) * min(1, max(0, Double(y - 8) / 22)); for x in 0..<2 { p[x, y] = [UInt8(c.x * 255), UInt8(c.y * 255), UInt8(c.z * 255), 255] } }
            scene.background.contents = st.world >= 3 ? BlockWorld.endSky ?? p.image as Any : p.image; scene.fogColor = NSColor(srgbRed: b.x, green: b.y, blue: b.z, alpha: 1)
            scene.fogStartDistance = CGFloat(prev.fogRange.0 + (st.fogRange.0 - prev.fogRange.0) * mix); scene.fogEndDistance = CGFloat(prev.fogRange.1 + (st.fogRange.1 - prev.fogRange.1) * mix)
        }
        sun.isHidden = st.world != 0; clouds.isHidden = st.world != 0
        cloud.setValue(NSNumber(value: Float((1 - 0.62 * gloom) * (1 - 0.78 * rage) * (1 - 0.2 * rest) * (1 - 0.96 * dark) + flash * 0.3)), forKey: "tint"); sun.geometry!.firstMaterial!.setValue(NSNumber(value: Float((1 - gloom) * (1 - rage) * (1 - dark))), forKey: "dim"); let size = 1 + 0.35 * joy; sun.scale = SCNVector3(size, size, size)
        Atlas.set(tone, "mood")
        // Rain on grass and water, snow in the snow, nothing in the desert or under a roof.
        func sky(_ s: Stage) -> Int { s == .plains || s.boat ? 1 : s == .snow ? 2 : s == .wild ? (L.site >= 0 && sites[L.site].snowy ? 2 : L.site >= 0 && sites[L.site].hot ? 0 : 1) : 0 }
        let was = sky(prev), will = sky(st), type = mix < 0.5 ? was : will, much = type == 0 ? 0 : was == will ? 1 : abs(2 * mix - 1), lucky = hash(places.lastIndex { $0.t0 <= pos } ?? 0, seed % 997, 516) < 0.6
        weather.update(X: X, clock: clock, fall: open ? max(gloom, rage) * much : 0, snow: type == 2, joy: st.world == 0 && st != .desert ? joy : 0, arch: st.world == 0 && lucky ? joy : 0, notes: riding ? 0 : joy)
        weather.air(X: X, clock: clock, rage: rage, storm: open, calm: open ? rest : 0, dark: dark)
        sun.position = SCNVector3(X + 150, 72 - 50 * rest - 30 * dark, -30); clouds.position = SCNVector3(X + 5 - (clock * 0.6).truncatingRemainder(dividingBy: 40), 0, 0)
    }

    /// Animals and monsters beside the path. They sway, and turn to watch him go by.
    private func populate(_ wi: Int, _ X: Double, _ clock: Double, _ st: Stage, _ joy: Double) {
        let slot = 9.0, near = Int(X / slot); var keep: Set<SIMD2<Int>> = []
        if st != .dragon { for i in near - 1...near + 5 {
            let k = SIMD2(wi, i), x = (Double(i) + 0.5) * slot, w = worlds[wi], r = hash(i, wi, 91)
            guard x > legs[w.first].x0 + 5, x < legs[w.last].x1 - 5, let place = legs[w.first...w.last].last(where: { x >= $0.x0 })?.stage else { continue }
            var kind: Models.Mob? = { switch place {
            case .plains: return r < 0.25 ? .cow : r < 0.45 ? .pig : r < 0.65 ? .sheep : r < 0.8 ? .creeper : nil
            case .desert: return r < 0.3 ? .creeper : nil
            case .snow: return r < 0.5 ? .sheep : nil
            case .nether: return r < 0.3 ? .ghast : r < 0.45 ? .enderman : nil
            case .fortress: return r < 0.4 ? .ghast : nil
            case .stronghold: return r < 0.35 ? .creeper : nil
            case .endCity: return r < 0.6 ? .enderman : nil
            case .wild: return r < 0.22 ? .cow : r < 0.4 ? .pig : r < 0.62 ? .sheep : r < 0.72 ? .creeper : nil
            case .dragon, .river, .sail: return nil } }()
            guard !encounters.contains(where: { abs($0.x - x) < 11 }) else { continue }
            if mood.overall.sad > 0.4, r > 0.35 { continue }                      // hardly anyone about
            if kind == .creeper, max(mood.overall.happy, mood.overall.calm) > 0.3 { let tame: [Models.Mob] = [.pig, .sheep, .cow]; kind = tame[i %% 3] }
            if place == .wild, legs[w.first].site >= 0 { let s = sites[legs[w.first].site]; if s.biome == "desert" || s.biome == "badlands" { kind = r < 0.3 ? .creeper : nil } else if s.snowy { kind = r < 0.4 ? .sheep : nil } }
            guard let kind, let model = Models.mobs[kind] else { continue }
            let mine = legs[w.first].site, side0: Double = hash(i, wi, 92) < 0.5 ? -1 : 1; var ground = 0.0
            if mine >= 0, kind == .ghast, let real { ground = real.foot(sites[mine], x).rounded(); guard [-3, 0, 3].allSatisfy({ a in [13, 17, 21].allSatisfy { real.airy(sites[mine], Int(x) + a, Int(side0) * $0, from: Int(ground) + 4, to: Int(ground) + 11) } }) else { continue } }
            else if mine >= 0, let real {                                     // only where an animal could really stand
                let Z = Int((side0 * (4.6 + hash(i, wi, 93) * 2)).rounded()), s = sites[mine]; guard let f = real.floor(s, Int(x), Z), [-1, 0, 1].allSatisfy({ real.dry(s, Int(x) + $0, Z) && real.floor(s, Int(x) + $0, Z) == f }), abs(Double(f) - real.foot(s, x)) < 4 else { continue }; ground = Double(f)
            }
            keep.insert(k); let far = kind == .ghast, side: Double = hash(i, wi, 92) < 0.5 ? -1 : 1, z = side * (far ? 17 : 4.6 + hash(i, wi, 93) * 2)
            let n = mobs[k] ?? { let n = model.clone(); root(wi).addChildNode(n); mobs[k] = n; return n }()
            let t = clock + Double(i) * 1.7, wander = far ? 0 : sin(t * 0.25) * (mine >= 0 ? 0.7 : 1.2), dx = X - x - wander, notice = abs(dx) < 13
            let glad: Double = kind == .enderman ? 0 : abs(sin(t * 5)) * 0.4 * joy, high: Double = far ? 6 + sin(t * 0.8) * 0.8 : glad
            n.position = SCNVector3(x + wander, ground + high, z)
            let face = notice || far ? atan2(-dx, z) : (cos(t * 0.25) > 0 ? -Double.pi / 2 : Double.pi / 2)      // models face -z
            n.eulerAngles.y = CGFloat(face); var j = 0.0
            for c in n.childNodes { if c.name == "leg" { c.eulerAngles.x = CGFloat(far ? 0.2 * sin(t * 1.8 + j) + 0.25 : notice ? 0 : sin(t * 4 + (j == 1 || j == 2 ? .pi : 0)) * 0.35 * abs(cos(t * 0.25))); j += 1 } else if c.name == "head" { c.eulerAngles.x = CGFloat(sin(t * 0.9) * 0.08) } }
        } }
        for (k, n) in mobs where !keep.contains(k) { n.removeFromParentNode(); mobs[k] = nil }
    }

    /// Signs pop up in the air, their words turn gold as they are sung, and each one leaves in a different way as he walks through.
    private func signs(_ pos: Double, _ clock: Double, _ jumped: Bool, _ st: Stage, _ up: Double) {
        func hill(_ p: Phrase) -> Double { let l = legs[leg(at: p.gone - 0.01)]; return l.site >= 0 && l.site == legs[leg(at: pos)].site ? p.ground - up : 0 }          // words stand on the ground they are over
        for (i, p) in phrases.enumerated() {
            if pos >= p.appear && pos < p.gone && !(i + 1 < phrases.count && pos >= phrases[i + 1].appear) {
                let n = shown[i] ?? {
                    let g = SCNNode(); g.eulerAngles.y = -.pi / 2
                    for w in p.words { let c = SCNNode(geometry: Letters.mesh(w.glyph).geometry(plain)); c.position = SCNVector3(w.z, w.y, 0); c.addChildNode(SCNNode(geometry: Letters.backing(w.glyph).geometry(plain))); g.addChildNode(c) }
                    scene.rootNode.addChildNode(g); shown[i] = g; return g
                }()
                let grown = max(0.02, ease((pos - p.appear) / 0.22)), k = p.scale * grown, rows = p.words[0].y > 0.5 ? 2.0 : 1.0, tall = (rows == 2 ? 1.7 : 0.72) * p.scale
                n.scale = SCNVector3(k, k, k); let base = max(1.2, 1.85 - tall / 2) + tall * (1 - grown) / 2, off = hill(p); n.position = SCNVector3(p.x, base + off, 0)
                for (node, w) in zip(n.childNodes, p.words) {
                    let sung = pos >= w.word.start, m = sung ? hot : plain
                    if node.geometry!.firstMaterial !== m { node.geometry!.materials = [m] }
                }
            } else if let n = shown.removeValue(forKey: i) {
                if !jumped && pos >= p.appear {
                    let kind = Breaking.force ?? endings[i], off = hill(p), low = st == .dragon ? -40 : -(Double(n.position.y) - off) / p.scale
                    let set: [String: Double] = ["leaving": 0, "kind": Double(kind.rawValue), "halfWidth": p.width / 2 + 0.1, "flip": hash(i, 311) < 0.5 ? -1 : 1, "holeY": (Mouth.height + off - Double(n.position.y)) / p.scale, "sweep": -99]
                    for (node, w) in zip(n.childNodes, p.words) { for (g, base) in [(node.geometry!, hot), (node.childNodes[0].geometry!, plain)] {
                        let m = base.copy() as! SCNMaterial; Breaking.set(m, set)
                        Breaking.set(m, ["unitSize": Double(Letters.unit(w.glyph)), "wordX": Double(w.z), "wordY": Double(w.y), "ground": low - Double(w.y)]); g.materials = [m]
                    } }
                    leaving.append((n, kind, clock, Double(n.position.y) - off, p))
                    if kind == .portal { mouth.x = p.x; mouth.half = p.width / 2 + 0.1; mouth.scale = p.scale; mouth.lift = off }
                } else { n.removeFromParentNode() }
            }
        }
        mouth.root.isHidden = true; gaze = 0
        leaving.removeAll { e in
            let age = clock - e.since; if age > e.kind.lasts || age < 0 || jumped { e.node.removeFromParentNode(); return true }
            for w in e.node.childNodes { for g in [w.geometry!, w.childNodes[0].geometry!] { g.firstMaterial!.setValue(NSNumber(value: Float(age)), forKey: "leaving") } }
            e.node.position.y = CGFloat(e.base + hill(e.line)); if e.kind == .portal { mouth.lift = hill(e.line)
                mouth.update(age, clock); let s = mouth.sweep(age); gaze = s * mouth.scale * ease(age / 0.4) * (1 - ease((age - 1.25) / 0.4))        // his eyes follow it
                for w in e.node.childNodes { for g in [w.geometry!, w.childNodes[0].geometry!] { g.firstMaterial!.setValue(NSNumber(value: Float(s)), forKey: "sweep") } }
            }
            return false
        }
    }
}

extension SCNMaterial {
    /// Keeps distant sky objects from vanishing into the fog.
    func fogOff() { shaderModifiers = [.fragment: "#pragma arguments\nfloat dim;\nfloat tint;\n#pragma body\n_output.color.rgb = _surface.diffuse.rgb * _surface.diffuse.a * dim * tint; _output.color.a = _surface.diffuse.a * dim;"]; for k in ["dim", "tint"] { setValue(NSNumber(value: Float(1)), forKey: k) }; writesToDepthBuffer = true }
}

final class BlockView: SCNView {
    let world = BlockWorld(); var tick: ((BlockWorld) -> Double)?; private var link: CADisplayLink?
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow(); link?.invalidate(); link = nil
        guard window != nil else { return }
        link = displayLink(target: self, selector: #selector(step)); link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60); link?.add(to: .main, forMode: .common)
    }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    @objc func step() {
        let reveal = tick?(world) ?? 0
        // Fades the lower part away so the password field shows through.
        if reveal > 0.001 {
            let g = layer?.mask as? CAGradientLayer ?? CAGradientLayer()
            CATransaction.begin(); CATransaction.setDisableActions(true)
            g.frame = bounds; g.startPoint = CGPoint(x: 0.5, y: 1); g.endPoint = CGPoint(x: 0.5, y: 0); g.locations = [0, 0.62, 0.76, 1]
            let low = NSColor(white: 0, alpha: 1 - reveal).cgColor; g.colors = [NSColor.black.cgColor, NSColor.black.cgColor, low, low]
            layer?.mask = g; CATransaction.commit()
        } else if layer?.mask != nil { layer?.mask = nil }
    }
}
struct BlockScene: NSViewRepresentable {
    let tick: (BlockWorld) -> Double
    func makeNSView(context: Context) -> BlockView {
        let v = BlockView(); v.wantsLayer = true; v.scene = v.world.scene; v.pointOfView = v.world.camera; v.antialiasingMode = .multisampling2X
        v.preferredFramesPerSecond = 60; v.isPlaying = true; v.tick = tick; return v
    }
    func updateNSView(_ v: BlockView, context: Context) { v.tick = tick }
    static func dismantleNSView(_ v: BlockView, coordinator: ()) { v.isPlaying = false; v.tick = nil; v.scene = nil }
}

/// The game's screen layer: clock, current line, hearts, hotbar, advancements and portal effects.
struct BlockCaption: View {
    var lines: [Line]; var title: String; var artist: String; var pos: Double; var locked: Bool; var reveal: Double; var H: CGFloat; var date: Date; var trip: Trip
    var body: some View {
        let u = max(1, (H / 330).rounded(.down))                     // whole-number scaling keeps the pixels square
        ZStack {
            Color(red: 0.42, green: 0.1, blue: 0.75).opacity(trip.purple); Color.black.opacity(trip.black); Color.red.opacity(trip.hurt)
            if let c = GameHUD.art["hud/crosshair"] { Image(decorative: c, scale: 1).interpolation(.none).resizable().frame(width: 15 * u, height: 15 * u).opacity(0.55) }
            VStack(spacing: u * 3) {
                if locked {
                    txt([(date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()), .one)], u * 1.5)
                    txt([(date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()), .one)], u * 5)
                }
                Spacer()
                if let l = lines.last(where: { $0.start - 0.2 <= pos }), pos < l.end + 1 {
                    txt(l.words.enumerated().map { ($1.text + ($0 + 1 < l.words.count ? " " : ""), pos >= $1.start ? [1, 1, 0.33] : .one) }, u * 1.5)
                }
                txt([("\(title) - \(artist)", [0.8, 0.8, 0.8])], u).padding(.bottom, u * 4)
                GameHUD(trip: trip, u: u).opacity(1 - reveal)
            }.padding(.top, H * 0.07).frame(maxWidth: .infinity)
            // The people whose animations he moves with.
            VStack { Spacer(); HStack { Spacer(); txt([("Animations by Malfu and McVader", [0.85, 0.85, 0.85])], max(1, u * 0.75)).opacity(0.7 * (1 - reveal)) } }.padding(u * 4)
            if let c = trip.chat {
                VStack { Spacer(); HStack { txt([(c, .one)], u).padding(.horizontal, u * 3).padding(.vertical, u).background(Color.black.opacity(0.5)); Spacer() } }.padding(.bottom, u * 62).padding(.leading, u * 3).opacity(trip.chatFade)
            }
            if let s = trip.toast, trip.toastAge > 0, trip.toastAge < 5 { Toast(stage: s, age: trip.toastAge, u: u).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing) }
        }
    }
    func txt(_ p: [(String, SIMD3<Double>)], _ k: CGFloat) -> some View {
        let i = Letters.image(p), s = min(k, H * 1.35 / CGFloat(i.width))
        return Image(decorative: i, scale: 1).interpolation(.none).resizable().frame(width: CGFloat(i.width) * s, height: CGFloat(i.height) * s)
    }
}
