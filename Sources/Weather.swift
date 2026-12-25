import SceneKit

/// What the mood does to the air: rain or snow, splashes, a rainbow, petals and music notes. All of it follows the clock, nothing is stored.
final class Weather {
    let root = SCNNode()
    private let curtain = SCNNode(), bow = SCNNode(), wet: SCNMaterial, white: SCNMaterial; private var rainbow: [SCNMaterial] = []
    private var drops: [SCNNode] = [], petals: [SCNNode] = [], notes: [SCNNode] = [], bolts: [SCNNode] = [], embers: [SCNNode] = [], flies: [SCNNode] = []
    private let night = SCNNode(), lamp: SCNMaterial, starlight: SCNMaterial
    private static let period = 8                                      // the pattern repeats every so many blocks, so it can move along unseen

    init() {
        func air(_ f: String, _ c: NSColor) -> SCNMaterial {
            let m = Atlas.material(GameFiles.read("environment/" + f)?.image ?? c as Any); m.blendMode = .alpha; m.writesToDepthBuffer = false; m.diffuse.wrapS = .repeat; m.diffuse.wrapT = .repeat; return m
        }
        wet = air("rain", NSColor(srgbRed: 0.4, green: 0.5, blue: 0.9, alpha: 0.15)); white = air("snow", NSColor(white: 1, alpha: 0.15))
        lamp = Atlas.material(GameFiles.read("environment/celestial/moon/full_moon")?.image ?? NSColor(white: 0.9, alpha: 1) as Any); starlight = Atlas.material(NSColor(srgbRed: 0.9, green: 0.94, blue: 1, alpha: 1))
        // Sheets of falling water standing in the world, one block wide each, some facing him and some sideways.
        var m = Mesh(); let p = Weather.period
        func sheet(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ r: Double) {
            let i = m.uv.count, up = SIMD3<Float>(0, 13, 0), v = Float(r); m.quad(a, b, b + up, a + up, .white, .one)
            m.uv.replaceSubrange(i..<i + 4, with: [[0, v + 3.25], [1, v + 3.25], [1, v], [0, v]])
        }
        for x in -p..<p * 3 { for z in -11...10 {
            let k = x %% p, r = hash(k, z, 601), X = Float(x) + Float(hash(k, z, 602)), Z = Float(z)
            if hash(k, z, 603) < 0.6 { sheet([X, -0.3, Z], [X, -0.3, Z + 1], r) }
            if abs(z) > 2, hash(k, z, 604) < 0.3 { sheet([Float(x), -0.3, Z + 0.5], [Float(x) + 1, -0.3, Z + 0.5], r + 0.4) }
        } }
        curtain.geometry = m.geometry(wet); curtain.renderingOrder = 12; curtain.isHidden = true; root.addChildNode(curtain)
        let blue = Atlas.material(NSColor(srgbRed: 0.62, green: 0.74, blue: 0.98, alpha: 1)), dot = SCNBox(width: 0.055, height: 0.055, length: 0.055, chamferRadius: 0); dot.materials = [blue]
        drops = (0..<70).map { _ in let n = SCNNode(geometry: dot); root.addChildNode(n); return n }
        // The rainbow, in blocks like everything else.
        let colours: [NSColor] = [(1, 0.15, 0.15), (1, 0.55, 0.1), (1, 0.93, 0.2), (0.25, 0.88, 0.3), (0.2, 0.75, 1), (0.25, 0.35, 0.95), (0.62, 0.2, 0.88)].map { NSColor(srgbRed: $0.0, green: $0.1, blue: $0.2, alpha: 0.6) }
        for (k, c) in colours.enumerated() {
            var b = Mesh()
            for z in -48...48 { for y in 0...48 { let d = (Double(z * z + y * y)).squareRoot(); if d <= 47, Int(floor((47 - d) / 1.35)) == k { b.quad([0, Float(y), Float(z)], [0, Float(y), Float(z) + 1], [0, Float(y) + 1, Float(z) + 1], [0, Float(y) + 1, Float(z)], .white, .one) } } }
            let m = Atlas.material(c); m.fogOff(); m.blendMode = .alpha; m.writesToDepthBuffer = false; rainbow.append(m)
            let n = SCNNode(geometry: b.geometry(m)); n.renderingOrder = -8; bow.addChildNode(n)
        }
        bow.scale = SCNVector3(1.35, 1.35, 1.35); root.addChildNode(bow)
        let pinks: [SCNGeometry] = (0..<4).map { i in let g = SCNPlane(width: 0.13, height: 0.13), a = Atlas.material(GameFiles.read("particle/cherry_\(i * 3)")?.image ?? NSColor(srgbRed: 1, green: 0.7, blue: 0.85, alpha: 1) as Any); a.shaderModifiers = [.fragment: "if (_surface.diffuse.a < 0.3) { discard_fragment(); }"]; g.materials = [a]; return g }
        petals = (0..<56).map { i in let n = SCNNode(geometry: pinks[i % 4]); root.addChildNode(n); return n }
        let hues: [SCNGeometry] = (0..<8).map { i in
            let g = SCNPlane(width: 0.3, height: 0.3), a = Atlas.material(GameFiles.read("particle/note")?.image ?? NSColor.clear as Any); a.multiply.contents = NSColor(hue: CGFloat(i) / 8, saturation: 0.85, brightness: 1, alpha: 1)
            a.shaderModifiers = [.fragment: "if (_surface.diffuse.a < 0.3) { discard_fragment(); }"]; g.materials = [a]; return g }
        notes = (0..<8).map { i in let n = SCNNode(geometry: hues[i]); n.constraints = [SCNBillboardConstraint()]; root.addChildNode(n); return n }
        // Lightning: a few crooked shapes, made of long blocks the way the game draws it.
        let glare = Atlas.material(NSColor(srgbRed: 0.82, green: 0.86, blue: 1, alpha: 1)); glare.fogOff()
        bolts = (0..<4).map { k in
            let n = SCNNode(); var at = SIMD2(0.0, 0.0), y = 0.0
            func bar(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ w: CGFloat) { let d = b - a, l = simd_length(d), g = SCNBox(width: w, height: CGFloat(l) + w * 0.6, length: w, chamferRadius: 0); g.materials = [glare]; let c = SCNNode(geometry: g); c.position = SCNVector3((a + b) / 2); c.simdOrientation = simd_quatf(from: [0, 1, 0], to: simd_normalize(SIMD3<Float>(d))); n.addChildNode(c) }
            for s in 0..<9 {
                let to = SIMD2(at.x + (hash(s, k, 641) - 0.5) * 7, at.y + (hash(s, k, 642) - 0.5) * 7), top = y + 6.5; bar([at.x, y, at.y], [to.x, top, to.y], 0.42)
                if s > 1, hash(s, k, 643) < 0.5 { bar([to.x, top, to.y], [to.x + (hash(s, k, 644) - 0.5) * 9, top - 5, to.y + (hash(s, k, 645) - 0.5) * 9], 0.2) }
                at = to; y = top
            }
            n.isHidden = true; root.addChildNode(n); return n
        }
        func dots(_ n: Int, _ size: CGFloat, _ cs: [NSColor]) -> [SCNNode] { let gs: [SCNGeometry] = cs.map { let b = SCNBox(width: size, height: size, length: size, chamferRadius: 0); b.materials = [Atlas.material($0)]; return b }; return (0..<n).map { i in let n = SCNNode(geometry: gs[i % gs.count]); n.isHidden = true; root.addChildNode(n); return n } }
        embers = dots(48, 0.07, [NSColor(srgbRed: 1, green: 0.55, blue: 0.1, alpha: 1), NSColor(srgbRed: 1, green: 0.3, blue: 0.05, alpha: 1), NSColor(srgbRed: 1, green: 0.8, blue: 0.3, alpha: 1)])
        flies = dots(44, 0.075, [NSColor(srgbRed: 0.85, green: 1, blue: 0.35, alpha: 1), NSColor(srgbRed: 1, green: 0.95, blue: 0.45, alpha: 1)])
        // Moon and stars.
        for m in [lamp, starlight] { m.fogOff(); m.blendMode = .add; m.writesToDepthBuffer = false }
        var st = Mesh()
        for i in 0..<420 {
            let a = (hash(i, 651) - 0.5) * 3.3, h = asin(0.03 + 0.95 * hash(i, 652)), r = 170.0, s = Float(0.35 + 0.5 * pow(hash(i, 653), 3)), c = SIMD3<Float>(Float(r * cos(h) * cos(a)), Float(r * sin(h)), Float(r * cos(h) * sin(a)))
            let f = simd_normalize(c), side = simd_normalize(simd_cross(f, [0, 1, 0])) * s, up = simd_normalize(simd_cross(side, f)) * s; st.quad(c - side - up, c + side - up, c + side + up, c - side + up, .white, .one)
        }
        let sn = SCNNode(geometry: st.geometry(starlight)), mp = SCNPlane(width: 30, height: 30); sn.renderingOrder = -12; mp.materials = [lamp]
        let mn = SCNNode(geometry: mp); mn.position = SCNVector3(150, 40, 46); mn.eulerAngles.y = -.pi / 2; mn.renderingOrder = -11; night.addChildNode(sn); night.addChildNode(mn); night.isHidden = true; root.addChildNode(night)
    }

    /// Lightning strikes at uneven times, never close together. Returns how brightly the sky lights up right now.
    static func flash(_ clock: Double, _ rage: Double) -> Double {
        let every = 4.2, k = floor(clock / every), u = clock - k * every - hash(Int(k) % 5000, 661) * 2.2; guard rage > 0.25, u > 0, u < 0.55, hash(Int(k) % 5000, 662) < 0.4 + 0.5 * rage else { return 0 }
        return (1 - u / 0.55) * min(1, u / 0.05)
    }
    /// The angry and the calm air. `dark` = how far night has fallen.
    func air(X: Double, clock: Double, rage: Double, storm: Bool, calm: Double, dark: Double) {
        let f = storm ? Weather.flash(clock, rage) : 0, k = Int(floor(clock / 4.2)) % 5000
        for (i, n) in bolts.enumerated() {
            n.isHidden = f < 0.35 || i != Int(hash(k, 663) * 3.99); if n.isHidden { continue }
            let side: Double = hash(k, 664) < 0.5 ? -1 : 1; n.position = SCNVector3((floor(X / 40) + 1) * 40 + 8 + hash(k, 665) * 24, 0, side * (12 + hash(k, 666) * 22))
        }
        let sparks = storm ? 0 : rage
        for (i, n) in embers.enumerated() {
            n.isHidden = Double(i) / 48 > sparks * 1.1 - 0.1; if n.isHidden { continue }
            let v = 0.12 + 0.16 * hash(i, 671), u = (clock * v + hash(i, 672)).truncatingRemainder(dividingBy: 1), x = hash(i, 673) * 26, q = (x - X + 3) / 26, z = min(1, u * 8) * (1 - u)
            n.position = SCNVector3(X - 3 + (q - floor(q)) * 26, u * 7, (hash(i, 674) - 0.5) * 15 + sin(clock * 1.7 + Double(i)) * 0.4); n.scale = SCNVector3(z, z, z)
        }
        for (i, n) in flies.enumerated() {
            n.isHidden = Double(i) / 44 > calm * (0.25 + 0.85 * dark); if n.isHidden { continue }
            let p = hash(i, 681) * 6.28, x = hash(i, 682) * 28 + sin(clock * 0.31 + p) * 1.6, q = (x - X + 2) / 28, side: Double = i % 2 == 0 ? -1 : 1, z = max(0, sin(clock * (0.8 + 0.7 * hash(i, 683)) + p)) + 0.05
            n.position = SCNVector3(X - 2 + (q - floor(q)) * 28, 1.2 + 0.9 * hash(i, 684) + sin(clock * 0.53 + p * 2) * 0.6, side * (1.6 + 6.5 * hash(i, 685)) + cos(clock * 0.41 + p) * 0.8); n.scale = SCNVector3(z, z, z)
        }
        night.isHidden = dark < 0.02; night.position = SCNVector3(X, 0, 0)
        lamp.setValue(NSNumber(value: Float(dark)), forKey: "dim"); starlight.setValue(NSNumber(value: Float(max(0, dark * 1.3 - 0.3))), forKey: "dim")
    }

    /// `fall` = how hard it rains (or snows), `joy` = how happy it is here, `arch` = how clearly the rainbow shows.
    func update(X: Double, clock: Double, fall: Double, snow: Bool, joy: Double, arch: Double, notes loud: Double) {
        curtain.isHidden = fall < 0.02
        if fall >= 0.02 {
            let m = snow ? white : wet; if curtain.geometry!.firstMaterial !== m { curtain.geometry!.materials = [m] }
            m.transparency = CGFloat(min(1, fall) * (snow ? 0.9 : 0.75)); curtain.position = SCNVector3(floor(X / Double(Weather.period)) * Double(Weather.period), 0, 0)
            let s = clock * (snow ? 0.22 : 2.6); m.diffuse.contentsTransform = SCNMatrix4MakeTranslation(snow ? CGFloat(sin(clock * 0.4) * 0.12) : 0, CGFloat(-(s - floor(s))), 0)
        }
        for (i, n) in drops.enumerated() {
            let t = clock / 0.32 + hash(i, 611), k = Int(floor(t)) % 5000, u = t - floor(t); n.isHidden = snow || Double(i) / 70 > fall * 1.2 - 0.1
            if n.isHidden { continue }
            let x = floor(X / 24) * 24 + hash(i, k, 612) * 24, near = x < X - 6 ? x + 24 : x                                       // stays where it landed
            n.position = SCNVector3(near + (hash(i, k, 614) - 0.5) * 0.3 * u, 0.03 + 1.1 * u * (1 - u), (hash(i, k, 613) - 0.5) * 13)
        }
        bow.isHidden = arch < 0.02; rainbow.forEach { $0.setValue(NSNumber(value: Float(arch)), forKey: "dim") }; bow.position = SCNVector3(X + 125, -6, 14)
        for (i, n) in petals.enumerated() {
            n.isHidden = Double(i) / 56 > joy * 1.1 - 0.1; if n.isHidden { continue }
            let a = hash(i, 621), v = 0.55 + 0.5 * hash(i, 622), y = 6.5 * (1 - (clock * v / 6.5 + a).truncatingRemainder(dividingBy: 1)), spin = clock * (1 + 2 * hash(i, 624)) + a * 6, x = hash(i, 623) * 26 - clock * 0.5, k = (x - X + 3) / 26
            n.position = SCNVector3(X - 3 + (k - floor(k)) * 26, y, (hash(i, 625) - 0.5) * 15 + sin(clock * 0.9 + a * 9) * 0.5); n.eulerAngles = SCNVector3(spin, spin * 0.7, a * 6)
        }
        for (i, n) in notes.enumerated() {
            let t = clock / 1.7 + Double(i) / 8, u = t - floor(t), k = Int(floor(t)) % 5000; n.isHidden = loud < 0.15 || hash(i, k, 631) > loud * 0.8; if n.isHidden { continue }
            let side: Double = hash(i, k, 632) < 0.5 ? -1 : 1; n.position = SCNVector3(X + 0.2 + hash(i, k, 634) * 1.4, 1.2 + u * 1.5, side * (0.7 + 0.7 * hash(i, k, 633)) + sin(u * 7 + Double(i)) * 0.1); let z = min(1, u * 6) * min(1, (1 - u) * 4); n.scale = SCNVector3(z, z, z)
        }
    }
}
