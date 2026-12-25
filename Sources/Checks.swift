import Carbon.HIToolbox
import AppKit
import SceneKit
import SwiftUI

/// `Afterglow --check <folder>`: tests the parser, the lock-screen calls and Spotify, and saves a picture of each style.
@MainActor func runChecks(_ args: [String]) {
    var bad = 0; Mood.fixed = 0                                    // most checks are about an ordinary song
    func ok(_ c: Bool, _ s: String) { print(c ? "PASS" : "FAIL", s); if !c { bad += 1 } }
    let demo = "[00:01.00]Neon rain on the window tonight\n[00:04.00]You keep the lights on for me\n[00:07.50]Drive until the morning finds us\n[00:11.00]\n[00:30.00]Last line here"
    let l = LRC.parse(demo)
    ok(l.count == 4, "blank lines dropped"); ok(l[2].end == 11, "blank stamp ends the previous line")
    ok(l.allSatisfy { x in x.words.allSatisfy { $0.start >= x.start && $0.end <= x.end + 0.001 } }, "words stay inside their line")
    let e = LRC.parse("[00:01.00]<00:01.00>one <00:01.50>two <00:02.25>three")
    ok(e.first?.words.map(\.start) == [1, 1.5, 2.25], "real word stamps used")
    ok(LRC.parse("[00:05.00][00:01.00]again").map(\.start) == [1, 5], "repeated stamps"); ok(LRC.parse("[ar:Someone]\njunk").isEmpty, "metadata ignored")
    let x = TTML.parse("<tt xmlns:ttm='m'><body dur='1:05.5'><div><p begin='1.0' end='3.0'><span begin='1.0' end='1.4'>Hel</span><span begin='1.4' end='1.8'>lo</span> <span begin='2.0' end='2.9'>you</span><span ttm:role='x-bg'><span begin='2.5' end='2.8'>ooh</span></span></p><p begin='1:02.5' end='1:04'><span begin='1:02.5' end='1:03'>End</span></p></div></body></tt>")
    ok(x.exact && x.duration == 65.5 && x.lines.map { $0.words.map(\.text) } == [["Hello", "you"], ["End"]], "word timing file: syllables joined, backing vocals left out")
    ok(x.lines.first?.words.map(\.start) == [1, 2] && x.lines.last?.start == 62.5, "word timing file: times read")
    let y = LyricsAPI.wordFile("lines:\n- text: it's on\n  start_ms: 900\n  end_ms: 2000\n  words:\n  - text: 'it''s '\n    start_ms: 1000\n  - text: \"on\"\n    start_ms: 1500")
    ok(y.first?.words.map(\.text) == ["it's", "on"] && y.first?.words.map(\.start) == [1, 1.5], "LRCLIB word file read")
    ok(LyricsAPI.clean("Song (feat. X)") == "Song" && LyricsAPI.clean("Song - 2011 Remaster") == "Song", "title cleanup")

    if let i = args.firstIndex(of: "--check"), args.count > i + 1, !args.contains(where: { $0.hasPrefix("part") }) || args.contains("part1") {          // once is enough
        for s in Style.allCases {
            let f = Frame(lines: l, title: "Demo", artist: "Nobody", palette: Palette(), pos: 5.45, clock: 3, bass: 0.5, loud: 0.6, style: s, glow: true, locked: true, reveal: 0, size: CGSize(width: 1280, height: 832))
            let r = ImageRenderer(content: f)
            guard let cg = r.cgImage, let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { ok(false, "draw \(s)"); continue }
            try? png.write(to: URL(fileURLWithPath: args[i + 1]).appendingPathComponent("\(s).png")); ok(true, "draw \(s)")
        }
    }
    if let i = args.firstIndex(of: "--check"), args.count > i + 1, !args.contains(where: { $0.hasPrefix("part") }) || args.contains("part1") {          // once is enough
        for n in 0..<3 {     // the border at three moments, to see it move
            let g = ZStack { Color.black; GlowView(palette: Palette(), t: Double(n) * 1.5, bass: 0.15, loud: 0.4) }.frame(width: 1280, height: 832)
            if let cg = ImageRenderer(content: g).cgImage { try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: args[i + 1]).appendingPathComponent("glow\(n).png")) }
        }
    }
    if !args.contains("rest") {          // `pictures` and `rest` split the checks so both halves can run together
    BlockWorld.fixedSeed = 7
    let bw = BlockWorld(); bw.load(l, id: "demo")
    ok(bw.phrases.flatMap(\.words).count == l.flatMap(\.words).count, "every word is on a sign")
    ok(bw.phrases.allSatisfy { p in p.gone > p.words.last!.word.start && bw.walkerX(p.gone) < p.x }, "signs last until their final word and break before he passes")
    ok(zip(bw.phrases, bw.phrases.dropFirst()).allSatisfy { $1.appear >= min($0.gone, $1.start) }, "one sign at a time")
    let tilt = (0..<6000).map { Head.pose(Double($0) / 60).roll * 180 / .pi }
    ok(tilt.max()! >= 5 && tilt.max()! <= 6 && tilt.min()! <= -5 && tilt.min()! >= -6, String(format: "head tilts %.1f to %.1f degrees", tilt.min()!, tilt.max()!))
    ok(zip(tilt, tilt.dropFirst()).allSatisfy { abs($0 - $1) < 0.2 }, "tilting is smooth")
    print("INFO Minecraft files:", GameFiles.jar.map { ($0 as NSString).lastPathComponent } ?? "not found, using painted blocks")
    if let i = args.firstIndex(of: "--check"), args.count > i + 1 {
        let r = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil), dir = URL(fileURLWithPath: args[i + 1])
        func shot(_ w: BlockWorld, _ t: Double, _ name: String) {
            r.scene = w.scene; r.pointOfView = w.camera
            if let d = r.snapshot(atTime: t, with: CGSize(width: 1000, height: 625), antialiasingMode: .multisampling4X).tiffRepresentation { try? NSBitmapImageRep(data: d)?.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name + ".png")) }
        }
        func hud(_ w: BlockWorld, _ name: String, _ lines: [Line], _ pos: Double, locked: Bool, reveal: Double = 0) {
            r.scene = w.scene; r.pointOfView = w.camera; w.trip.progress = 0.4; w.trip.line = 7
            let v = ZStack { Image(nsImage: r.snapshot(atTime: 1, with: CGSize(width: 1280, height: 832), antialiasingMode: .multisampling4X)).resizable(); BlockCaption(lines: lines, title: "Demo", artist: "Nobody", pos: pos, locked: locked, reveal: reveal, H: 832, date: Date(), trip: w.trip) }.frame(width: 1280, height: 832).clipped()
            if let cg = ImageRenderer(content: v).cgImage { try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name + ".png")); ok(true, "draw \(name)") } else { ok(false, "draw \(name)") }
        }
        if !args.contains("part10") && !args.contains("part11") && !args.contains("part2") && !args.contains("part3") && !args.contains("part4") && !args.contains("part5") && !args.contains("part6") && !args.contains("part7") && !args.contains("part8") && !args.contains("part9") {
        for (n, st) in [Stage.dragon, .endCity].enumerated() {
            let w = BlockWorld(); w.load(l, id: "h\(st)", only: st)
            for q in [2.7, 2.75] { w.update(pos: q, clock: 41 + q, palette: Palette(), bass: 0, wait: true) }
            hud(w, "hud\(n)", l, 2.75, locked: n == 0)
        }
        ok(Stage.allCases.allSatisfy { GameFiles.jar == nil || GameHUD.art[$0.toast.1] != nil }, "every place has its advancement picture")
        for b in Stage.allCases {
            let w = BlockWorld(); w.load(l, id: "s\(b)", only: b); w.update(pos: 5.9, clock: 41, palette: Palette(), bass: 0, wait: true); w.update(pos: 6.0, clock: 41.1, palette: Palette(), bass: 0, wait: true); shot(w, 1, "stage\(b.rawValue)")
        }
        // Each way of breaking, at three points.
        for k in Breaking.allCases {
            Breaking.force = k; let w = BlockWorld(); w.load(l, id: "b", only: .plains); let g = w.phrases[0].gone
            w.update(pos: g - 0.05, clock: 10, palette: Palette(), bass: 0, wait: true); shot(w, 0, "x")
            for j in 1...24 { let a = Double(j) * 0.05; w.update(pos: g + a, clock: 10 + a, palette: Palette(), bass: 0, wait: true); if [6, 12, 19].contains(j) || (k == .portal && j % 3 == 0) { shot(w, 1, "break\(k.rawValue)_\(j)") } }
        }
        Breaking.force = nil
        for s in 0..<5 { let o = Breaking.order(90, seed: s * 7919 + 3); ok(zip(o, o.dropFirst()).allSatisfy { $0 != $1 } && Set(o.prefix(Breaking.allCases.count)).count == Breaking.allCases.count, "all \(Breaking.allCases.count) endings play before any repeats (\(s))") }
        }
        if args.contains("part1") { exit(bad == 0 ? 0 : 1) }
        // The moments of changing world.
        var many: [Line] = []
        for n in 0..<60 { let t = Double(n) * 4 + 1; many.append(Line(start: t, end: t + 3, words: [Word(text: "Line", start: t, end: t + 1, icon: nil), Word(text: "\(n)", start: t + 1, end: t + 2, icon: nil)])) }
        if args.contains("part4") || args.contains("part5") || args.contains("part6") {
            // The same places in both moods, then the endings that belong to them.
            for (m, v, hot, mild) in [("sad", -0.9, 0.0, 0.0), ("happy", 0.9, 0, 0), ("angry", 0, 1, 0), ("dusk", 0, 0, 1), ("night", 0, 0, 1)] where args.contains("part4") {
                Mood.fixed = v; Mood.fixedAnger = hot; Mood.fixedCalm = mild; BlockWorld.quickNight = m == "night"
                let when = m == "night" ? 14.0 : 6, tick = m == "angry" ? (0..<4000).map { Double($0) * 0.05 + 40 }.first { Weather.flash($0, 1) > 0.75 }! : 46
                for (st, third, run) in [(Stage.plains, false, false), (.plains, true, v > 0), (.river, true, false), (.snow, true, false), (.desert, false, false), (.nether, true, false)] {
                    let w = BlockWorld(); w.load(Array(many[0..<6]), id: "m\(m)\(st)", only: st, run: run, third: third)
                    for q in [when - 0.5, when - 0.2, when - 0.1, when] { w.update(pos: q, clock: tick + q - when, palette: Palette(), bass: 0, wait: true) }; shot(w, 1, "mood-\(m)-\(st)\(third ? 3 : 1)")
                }
                if v > 0 { let w = BlockWorld(); w.load([many[0], many[9]], id: "leap", only: .plains, third: true); var got = 0, q = 5.0
                    while q < 60, got < 4 { w.update(pos: q, clock: q, palette: Palette(), bass: 0, wait: true); if w.leaping { got += 1; shot(w, 1, "leap_\(got - 1)"); q += 0.09 }; q += 0.05 }
                    ok(got == 4, "he jumps for joy") }
            }
            Mood.fixedAnger = 0; Mood.fixedCalm = 0; BlockWorld.quickNight = false
            if args.contains("part4") { exit(bad == 0 ? 0 : 1) }
            if args.contains("part5") {
            // A song that starts sad and ends happy: smooth all the way, no sudden change of weather.
            Mood.fixed = nil
            func says(_ t: [String]) -> [Line] { t.enumerated().map { i, s in let a = Double(i) * 4 + 1; return Line(start: a, end: a + 3.5, words: LRC.estimated(s, start: a, next: a + 3.5)) } }
            let low = says(Array(repeating: "I cry alone in the dark since you left", count: 20)), high = says(Array(repeating: "We dance and smile in the sunshine", count: 20)), plain = says(Array(repeating: "The table stands beside the window", count: 20))
            let a = Mood(low), b = Mood(high), c = Mood(plain); ok(a.whole < -0.4 && b.whole > 0.4 && abs(c.whole) < 0.24, String(format: "moods read: sad %.2f, happy %.2f, plain %.2f", a.whole, b.whole, c.whole))
            ok(Mood.words("don't cry".split(separator: " ").map(String.init)).sum > 0 && Mood.words(["not", "happy"]).sum < 0, "\"don't cry\" and \"not happy\" are turned round")
            let turn = Mood(says(Array(repeating: "I cry alone in the dark", count: 12) + Array(repeating: "We dance and smile in the sunshine", count: 12))), track = (0..<1000).map { turn.at(Double($0) * 0.1) }
            ok(turn.at(5) < -0.2 && turn.at(90) > 0.2 && zip(track, track.dropFirst()).allSatisfy { abs($0 - $1) < 0.03 }, String(format: "a song that cheers up: %.2f at the start, %.2f at the end, changing slowly", turn.at(5), turn.at(90)))
            let hot = says(Array(repeating: "I hate you get out and fight me you liar", count: 20)), mild = says(Array(repeating: "Moonlight on the ocean hold me", count: 20)), four = [low, high, hot, mild].map { Mood($0).name }
            ok(four == ["sad", "happy", "angry", "calm"], "four moods told apart: \(four.joined(separator: ", "))")
            BlockWorld.fixedSeed = nil; var hell = 0.0, race = 0.0, stroll = 0.0, ha = 0.0, ca = 0.0, off = 0
            for _ in 0..<25 { for (n, l) in [hot, mild].enumerated() { let w = BlockWorld(); w.load(l, id: "f\(n)"); off += zip(w.phrases, w.endings).filter { Breaking.fit(w.mood.feel($0.start)).1.contains($1) }.count
                for g in w.legs where g.t0 < 80 { let d = g.t1 - g.t0; if n == 0 { ha += d; if g.stage.world == 1 { hell += d }; if g.run { race += d } } else { ca += d; if g.run { stroll += d } } } } }
            ok(hell / ha > 0.35 && race / ha > 0.4 && stroll / ca < 0.15 && off == 0, String(format: "angry: %.0f%% in the Nether, running %.0f%%; calm: running %.0f%%; endings suit", 100 * hell / ha, 100 * race / ha, 100 * stroll / ca))
            let bright = (0..<60000).map { Weather.flash(Double($0) / 60, 1) }, starts = zip(bright, bright.dropFirst()).enumerated().filter { $1.0 == 0 && $1.1 > 0 }.map(\.offset)
            ok(starts.count > 60 && zip(starts, starts.dropFirst()).allSatisfy { $1 - $0 > 100 }, "lightning: \(starts.count) strikes in 1000 s, never two within 1.7 s")
            ok(Mood([]).at(3) == 0, "no lyrics, no mood")
            var ran = [0.0, 0.0], all = [0.0, 0.0], sky = [0.0, 0.0], kinds: [Set<Breaking>] = [[], []], wrong = 0, trips: Set<String> = [], x0 = true, twice = 0
            BlockWorld.fixedSeed = nil
            for (n, l) in [low, high].enumerated() { for _ in 0..<25 { let w = BlockWorld(); w.load(l, id: "\(n)")
                for g in w.legs where g.t0 < 80 { let d = g.t1 - g.t0; all[n] += d; if g.run { ran[n] += d }; if g.stage.world == 0 { sky[n] += d } }
                trips.insert("\(n)" + w.legs.prefix(8).map { "\($0.stage)\($0.run)\($0.third)" }.joined()); kinds[n].formUnion(w.endings); wrong += w.endings.filter { (n == 0 ? Breaking.happy : Breaking.sad).contains($0) }.count
                twice += zip(w.endings, w.endings.dropFirst()).filter { $0 == $1 }.count; x0 = x0 && zip(w.places, w.places.dropFirst()).allSatisfy { $0.stage != $1.stage && ($0.stage != .river || [.plains, .desert, .snow].contains($1.stage)) && ($1.stage != .river || [.plains, .desert, .snow].contains($0.stage)) && ($1.stage != .nether || $0.stage.world == 0) } } }
            ok(ran[0] / all[0] < 0.15 && ran[1] / all[1] > 0.4, String(format: "he runs %.0f%% of a sad song and %.0f%% of a happy one", 100 * ran[0] / all[0], 100 * ran[1] / all[1]))
            ok(sky[0] / all[0] > 0.6 && sky[1] / all[1] > 0.6, String(format: "under the open sky %.0f%% and %.0f%% of the time", 100 * sky[0] / all[0], 100 * sky[1] / all[1]))
            ok(wrong == 0 && kinds[0].count >= 8 && kinds[1].count >= 8, "endings suit the mood: \(kinds[0].count) kinds when sad, \(kinds[1].count) when happy"); ok(trips.count >= 48, "still random: \(trips.count) different trips in 50 plays"); ok(twice == 0, "no ending twice running (\(twice))"); ok(x0, "no place twice running, a boat always between lands")
            exit(bad == 0 ? 0 : 1) }
            BlockWorld.fixedSeed = 7
            for (m, v, hot, mild) in [("sad", -0.9, 0.0, 0.0), ("happy", 0.9, 0, 0), ("angry", 0, 1, 0), ("calm", 0, 0, 1)] { Mood.fixed = v; Mood.fixedAnger = hot; Mood.fixedCalm = mild; let w = BlockWorld(); w.load(many, id: "journey"); var worst = 0.0, total = 0.0, holes = 0, frames = 0, q = 0.0
                while q < 40 { let a = ProcessInfo.processInfo.systemUptime; w.update(pos: q, clock: q, palette: Palette(), bass: 0); let ms = (ProcessInfo.processInfo.systemUptime - a) * 1000
                    if frames > 30 { worst = max(worst, ms); if !w.grounded(q) { holes += 1 } }; total += ms; frames += 1; q += 1.0 / 30; RunLoop.main.run(until: Date().addingTimeInterval(0.002)) }
                ok(holes == 0 && worst < 33, String(format: "\(m): no stutter, average %.2f ms, worst %.1f ms, \(holes) frames without ground", total / Double(frames), worst)) }
            exit(bad == 0 ? 0 : 1)
        }
        if args.contains("part10") {
            // Pinching.
            let p = Pinch.shared; var got: [Bool] = []; p.act = { got.append($0) }
            func two(_ a: Double, _ b: Double) { for i in 0...20 { let d = a + (b - a) * Double(i) / 20; p.feed([[0.8 - d / 2, 0.5], [0.8 + d / 2, 0.5]]) }; p.feed([]) }
            two(0.2, 0.5); two(0.6, 0.2); ok(got.first == true && got.contains(false) && got.last == false, "fingers apart = his eyes, together = from behind"); got = []
            for i in 0..<50 { let y = Double(i) / 60; p.feed([[0.5, y], [0.8, y + 0.02 * sin(Double(i))]]) }; p.feed([]); p.feed([[0.1, 0.1]]); p.feed([[0.1, 0.1], [0.9, 0.9], [0.4, 0.4]]); ok(got.isEmpty, "scrolling, one finger and three fingers do nothing")
            p.run(true); print("INFO trackpads listening:", p.devices); ok(p.devices > 0, "the trackpad can be read"); p.run(false)
            RealWorld.wake(wait: true); RunLoop.main.run(until: Date().addingTimeInterval(0.1)); BlockWorld.fixedSeed = 7
            for (name, to) in [("eyes", 0.0), ("behind", 1)] {
                BlockWorld.hold = to; let w = BlockWorld(); w.load(many, id: name); var wrong = 0, n = 0, jump = 0.0, last: SIMD3<Float>?, q = 0.0
                while q < 100 { w.update(pos: q, clock: q, palette: Palette(), bass: 0); n += 1
                    let i = w.leg(at: q), l = w.legs[i], near = w.places.contains { abs($0.t0 - q) < 4 && $0.t0 > 0 }
                    if to == 0 ? w.farNow > 0 : (!near && w.farNow < 0.99) { wrong += 1 }
                    let c = w.camera.simdPosition - SIMD3(Float(w.walkerX(q)), 0, 0); if let last, !near, l.t0 >= 0 { jump = max(jump, Double(simd_length(c - last))) }; last = c; q += 1.0 / 30; RunLoop.main.run(until: Date().addingTimeInterval(0.002)) }
                ok(wrong == 0, "\(name): the view stays as chosen (\(wrong) of \(n) frames)"); ok(jump < 0.45, String(format: "%@: the view never jumps, %.2f blocks at most", name, jump))
                if to == 1 { for (k, p) in w.places.prefix(5).enumerated() where k > 0 { for (m, o) in [("a", 0.4), ("b", 2.0)] { for q in [p.t0 + o - 0.05, p.t0 + o] { w.update(pos: q, clock: q, palette: Palette(), bass: 0, wait: true) }; shot(w, 1, "zoom\(k)\(m)") } } }
            }
            let w = BlockWorld(); BlockWorld.hold = 0; w.load(many, id: "swing"); var worst = 0.0, last = 0.0, q = 8.0
            while q < 11 { if q > 9 { BlockWorld.hold = 1 }; w.update(pos: q, clock: q, palette: Palette(), bass: 0); worst = max(worst, abs(w.farNow - last)); last = w.farNow; q += 1.0 / 60 }
            ok(last == 1 && worst < 0.06, String(format: "pinching glides from one view to the other (%.3f a frame)", worst)); BlockWorld.hold = nil; exit(bad == 0 ? 0 : 1)
        }
        if ["part7", "part8", "part9", "part11"].contains(where: args.contains) {
            func used() -> Int { var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }; return Int(i.phys_footprint) / 1_048_576 }
            let before = used(); var most = 0, going = true; Thread { while going { most = max(most, used()); usleep(20000) } }.start()
            var t0 = Date(); RealWorld.wake(wait: true); going = false; ok(most - before < 900, "reading the worlds: memory from \(before) to \(used()) MB, at most \(most)")
            guard let real = RealWorld.shared else { print("INFO no saved world with room to walk"); exit(0) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            print(String(format: "INFO world looked through in %.1f s: %d walks, longest %d, %d boat trips, %d kinds of block", -t0.timeIntervalSinceNow, real.walks.count, real.walks.map(\.length).max()!, real.boats.count, real.atlas.looks.count))
            print("INFO walks by land:", Dictionary(grouping: real.walks, by: { real.land.biomes[$0.biome] }).mapValues(\.count).sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
            if args.contains("part11") {
                BlockWorld.trueOnly = true; BlockWorld.hold = 0
                for d in 0...2 { let r = real.walks.filter { real.land.dims[$0.biome] == d }; print("INFO", ["overworld", "nether", "end"][d], r.count, "walks, over 120:", r.filter { $0.length > 120 }.count, "longest", r.map(\.length).max() ?? 0, Dictionary(grouping: r.filter { $0.length > 120 }, by: { real.land.biomes[$0.biome] }).mapValues(\.count)) }
                // Every song reaches the stronghold and rides the dragon before it ends, whatever its length and mood.
                for (len, m, v, h, k) in [(130.0, "short", 0.0, 0.0, 0.0), (180, "sad", -0.9, 0, 0), (200, "happy", 0.9, 0, 0), (220, "angry", 0, 1, 0), (200, "calm", 0, 0, 1), (210, "plain", 0, 0, 0), (300, "long", 0, 0, 0)] {
                    Mood.fixed = v; Mood.fixedAnger = h; Mood.fixedCalm = k; let song = LRC.parse((0..<Int(len / 5)).map { String(format: "[%02d:%02d.00]Line %d here", $0 * 5 / 60, $0 * 5 % 60, $0) }.joined(separator: "\n")); let tone = Mood(song); var s0 = 999.0, d0 = 999.0, starts: Set<Stage> = [], ways: Set<String> = []
                    for n in 0..<120 { let p = Plan.make(song, seed: n * 83 + 5, mood: tone, real: true, sea: true, sand: true, deep: [.nether, .endCity]).places
                        func time(_ st: Stage) -> Double { p.filter { $0.stage == st }.map { max(0, min($0.t1, len) - $0.t0) }.reduce(0, +) }
                        s0 = min(s0, time(.stronghold)); d0 = min(d0, time(.dragon)); starts.insert(p[0].stage); ways.insert(p.prefix(7).map { "\($0.stage)" }.joined()) }
                    ok(s0 > 12 && d0 > 15, String(format: "%@ song, %.0f s: at least %.0f s of stronghold and %.0f s of dragon in every one of 120 plays, %d routes", m, len, s0, d0, ways.count)) }
                for (m, h) in [("ordinary", 0.0), ("angry", 1)] { Mood.fixed = 0; Mood.fixedAnger = h; Mood.fixedCalm = 0; let song = LRC.parse((0..<50).map { String(format: "[%02d:%02d.00]Line %d here", $0 * 5 / 60, $0 * 5 % 60, $0) }.joined(separator: "\n")), tone = Mood(song); var deep = 0, twice = 0, ways: Set<String> = []
                    for n in 0..<120 { let p = Plan.make(song, seed: n * 83 + 5, mood: tone, real: true, sea: true, sand: true, deep: [.nether, .endCity], below: false).places; if p.contains(where: { [.fortress, .stronghold, .dragon, .endCity].contains($0.stage) }) { deep += 1 }; twice += zip(p, p.dropFirst()).filter { $0.stage == .sail && $1.stage == .sail }.count; ways.insert(p.prefix(6).map { "\($0.stage)\(Int($0.t1))" }.joined()) }
                    ok(deep == 0 && twice == 0 && ways.count > 100, "\(m) song between: no stronghold or dragon in 120 plays, \(ways.count) different trips") }
                Mood.fixed = 0; Mood.fixedAnger = 0; Mood.fixedCalm = 0
                do { BlockWorld.fixedSeed = 7; BlockWorld.turn = nil; var got: [Bool] = [], agree = true; for n in 0..<8 { let two = [BlockWorld(), BlockWorld()]; for w in two { w.load(many, id: "song\(n)") }; let g = two.map { w in w.places.contains { $0.stage == .dragon && $0.t0 < 250 } }; agree = agree && g[0] == g[1]; got.append(g[0]) }
                    ok(agree && zip(got, got.dropFirst()).allSatisfy { $0 != $1 }, "stronghold and dragon in every second song: \(got.map { $0 ? "yes" : "no" }.joined(separator: " "))"); BlockWorld.turn = nil }
                BlockWorld.route = BlockWorld.below; for (h, name) in [(0.0, "a"), (1, "b")] { BlockWorld.hold = h; let w = BlockWorld(); w.load(LRC.parse("[00:01.00]Mind the floor\n[00:07.50]Down in the stronghold\n[00:11.50]Books on every wall\n[00:15.00]Into the portal\n[00:21.50]Hold on tight\n[00:25.50]Riding the dragon\n[00:30.00]High above the End\n[00:36.50]Back on solid ground\n[00:42.00]end"), id: "below\(name)")
                    for (i, t) in [4.0, 6.5, 12, 18.2, 19.6, 27, 31, 38].enumerated() { for q in [t - 0.1, t - 0.05, t] { w.update(pos: q, clock: q, palette: Palette(), bass: 0, wait: true) }; shot(w, 1, "below\(name)\(i)") } }; BlockWorld.route = nil
                // Nothing of the land may stand in his way: every face of the finished picture is looked at.
                for d in 0...2 { var hits = 0, faces = 0, step = 0, walks = 0, t = 0.0, n2 = 0
                    for n in 0..<24 { guard let s = real.site(false, need: 110, x0: 0, seed: n * 41 + 3, n % 5, dim: d) else { continue }; walks += 1
                        for X in 0..<109 { if let a = real.floor(s, X, 0), let b = real.floor(s, X + 1, 0), abs(a - b) <= 1 {} else { step += 1 } }
                        for i in [0, 3, 6] { let c = Date(); let m = real.slice(s, i).land; t -= c.timeIntervalSinceNow; n2 += 1; faces += m.v.count / 4
                            for f in stride(from: 0, to: m.v.count, by: 4) { let c = (m.v[f] + m.v[f + 2]) / 2; guard c.x >= Float(i * 16), c.x < Float(i * 16 + 13), abs(c.z - 0.5) < 1.4 else { continue }
                                let X = Int(c.x.rounded(.down)), f = Double([X - 1, X, X + 1].compactMap { real.floor(s, $0, 0) }.max() ?? 0); if Double(c.y) > f + 1.05, Double(c.y) < f + 3 { hits += 1; if hits < 5 { let p = s.at(X, Int((c.z).rounded(.down))); print("INFO in the way", d, s.biome, c, f, "ground", real.land.ground[real.land.i(p.0, p.1)], "trunk", real.land.trunk[real.land.i(p.0, p.1)]) } } } } }
                    print(String(format: "INFO dim %d: a slice takes %.0f ms, %d faces", d, t * 1000 / Double(max(1, n2)), faces / max(1, n2)))
                    ok(walks == 24 && hits == 0 && step == 0, "\(["overworld", "Nether", "End"][d]): \(walks) walks, \(hits) things in the way, \(step) steps too high") }
                for (k, st) in [Stage.nether, .endCity].enumerated() { for n in 0..<6 { let w = BlockWorld(); BlockWorld.hold = n % 2 == 1 ? 1 : 0; w.load(Array(many[0..<6]), id: "deep\(n)", only: st); for q in [5.5, 5.8, 5.9, 6.0] { w.update(pos: q, clock: 40 + q, palette: Palette(), bass: 0, wait: true) }; shot(w, 1, "deep\(k)\(n)"); print("INFO deep\(k)\(n)", w.sites.first?.biome ?? "none") } }
                for (n, b) in ["desert", "savanna", "cherry_grove", "jungle", "badlands", "snowy_plains", "ice_spikes", "swamp", "plains", "flower_forest", "meadow", "sunflower"].enumerated() where real.has(b) {
                    BlockWorld.hold = n % 2 == 1 ? 1 : 0; RealWorld.pick = b; autoreleasepool { let w = BlockWorld(); w.load(Array(many[0..<6]), id: "kind\(n)", only: .wild); for q in [5.5, 5.8, 5.9, 6.0] { w.update(pos: q, clock: 40 + q, palette: Palette(), bass: 0, wait: true) }; shot(w, 1, "land\(n)"); print("INFO land\(n)", w.sites.first?.biome ?? "none") }; RealWorld.pick = nil }
                print("INFO see-through blocks:", real.atlas.sheer.sorted().joined(separator: " "))
                // No tree may float: every trunk is as tall as in the saved world, and nothing hangs in the air that did not before.
                do { let kinds = real.atlas.looks.map(\.kind); var short = 0, wood = 0, loose = 0, green = 0
                    RealWorld.inspect = { v, old, W, L, H, edge in
                        let was = real.standing(old, W: W, L: L, H: H, from: 0, to: L - 1), now = real.standing(v, W: W, L: L, H: H, from: 0, to: L - 1)
                        for x in edge..<W - edge { for z in 1..<L - 1 { let k = (x * L + z) * H; for y in 0..<H { let q = kinds[Int(v[k + y])]; guard q == 2 || q == 3 else { continue }; green += 1; if z < 10 || z >= L - 10 ? !now[k + y] : was[k + y] && !now[k + y] { loose += 1 } } } } }
                    for n in 0..<40 { guard let s = real.site(false, need: 100, x0: 0, seed: n * 29 + 11, n % 7, dim: n % 8 == 7 ? 1 : 0) else { continue }
                        for i in [1, 3, 5] { let m = real.slice(s, i, clear: [[i * 16 + 5, 5]]).land; guard s.dim == 0 else { continue }
                            // Straight from the save: the highest log of each column well beside the path must have faces drawn at its top.
                            var tops: [SIMD2<Int>: Float] = [:]; for f in stride(from: 0, to: m.v.count, by: 4) { let c = (m.v[f] + m.v[f + 2]) / 2, hi = max(m.v[f].y, m.v[f + 2].y); let key = SIMD2(Int(c.x.rounded(.down)), Int(c.z.rounded(.down))); tops[key] = max(tops[key] ?? -99, hi) }
                            for X in i * 16..<i * 16 + 16 { for Z in 12...36 where real.tree(s, X, Z) { let (a, b) = s.at(X, Z); wood += 1; let need = Float(real.land.leaf[real.land.i(a, b)]); if (tops[SIMD2(X, Z)] ?? -99) < need { short += 1 } } } } }
                    RealWorld.inspect = nil; ok(wood > 300 && short == 0, "\(wood) trunks at full height, \(short) cut short"); ok(green > 50000 && loose == 0, "\(green) blocks of trees, \(loose) left floating") }
                // Alex's tree falls over instead of hanging in the air.
                hunt: for t in 0..<60 { BlockWorld.fixedSeed = t; BlockWorld.hold = 0; BlockWorld.turn = nil; let w = BlockWorld(); w.load(many, id: "alex"); for e in w.encounters where e.kind == .tree && e.at > 12 { for (n, o) in [-4.0, -3.4, -2.95, -2.6, -2.35, -1.6].enumerated() { for q in [0.1, 0.05, 0] { w.update(pos: e.at + o - q, clock: e.at + o - q, palette: Palette(), bass: 0, wait: true) }; shot(w, 1, "alex\(n)") }; print("INFO alex found"); break hunt } }
                for (n, b) in ["taiga", "ice_spikes", "meadow", "savanna"].enumerated() { RealWorld.pick = b; BlockWorld.hold = 1; for k in 0..<2 { let w = BlockWorld(); BlockWorld.fixedSeed = 20 + k; w.load(Array(many[0..<6]), id: "tree\(n)\(k)", only: .wild); for q in [5.5, 5.8, 5.9, 6.0] { w.update(pos: q, clock: 40 + q, palette: Palette(), bass: 0, wait: true) }; shot(w, 1, "tree\(n)\(k)") } }; RealWorld.pick = nil; BlockWorld.fixedSeed = 7
                // Down into the portal at the end of a walk in the End.
                BlockWorld.fixedSeed = 7; BlockWorld.hold = 0; let w = BlockWorld(); w.load(many, id: "ownjourney"); print("INFO deep places:", w.places.filter { $0.stage.world > 0 }.prefix(10).map { "\($0.stage) \($0.site)" })
                if let e = w.places.enumerated().first(where: { $0.element.stage == .endCity && $0.element.site >= 0 && $0.offset + 1 < w.places.count })?.element { for (m, o) in [("a", 2.5), ("b", 0.9), ("c", 0.35)] { for q in [e.t1 - o - 0.05, e.t1 - o] { w.update(pos: q, clock: q, palette: Palette(), bass: 0, wait: true) }; shot(w, 1, "fall\(m)") } }
                exit(bad == 0 ? 0 : 1)
            }
            if args.contains("part7") {
                for n in 0..<10 { let sea = n >= 8, w = BlockWorld(); w.load(Array(many[0..<6]), id: "own\(n)", only: sea ? .sail : .wild, run: n % 4 == 3, third: n % 2 == 1)
                    for q in [5.5, 5.8, 5.9, 6.0] { w.update(pos: q, clock: 40 + q, palette: Palette(), bass: 0, wait: true) }; shot(w, 1, "own\(n)"); print("INFO own\(n)", w.sites[0].biome, w.sites[0].turn) }
                // Every step of many random walks, looked at again from the blocks themselves.
                var bad2 = 0, steps = 0, spots: Set<String> = []
                for n in 0..<300 { guard let s = real.site(false, need: 150, x0: 0, seed: n * 31 + 5, n % 7) else { continue }; spots.insert("\(s.x) \(s.z) \(s.turn)")
                    for X in 0..<150 { steps += 1; if let a = real.floor(s, X, 0), let b = real.floor(s, X + 1, 0), abs(a - b) <= 1, (-1...1).allSatisfy({ (real.floor(s, X, $0) ?? 999) <= a + 1 }) {} else { bad2 += 1 } } }
                ok(bad2 == 0, "walkable: \(steps) steps of 300 random walks, \(bad2) blocked"); ok(spots.count > 150, "\(spots.count) different starting points in 300")
                var wet = 0; for n in 0..<100 { if let s = real.site(true, need: 150, x0: 0, seed: n * 37 + 3, n % 7) { for X in 0..<150 where real.dry(s, X, 0) || real.floor(s, X, 0) != 63 { wet += 1 } } }; ok(wet == 0, "the boat always has water under it")
                // Seen from above, every column of the land must have something to stand on or float on.
                var gaps = 0, columns = 0, edge = 0
                for n in 0..<40 { guard let s = real.site(n % 4 == 0, need: 130, x0: 0, seed: n * 53 + 9, n % 7) else { continue }
                    for X in stride(from: -60, to: 190, by: 5) { for Z in stride(from: -38, through: 38, by: 4) where real.floor(s, X, Z) == nil { edge += 1 } }
                    for i in [0, 4, 8] { let m = real.slice(s, i); var top = Set<SIMD2<Int>>()
                        for q in [m.land, m.water] { for f in stride(from: 0, to: q.v.count, by: 4) { let a = q.v[f], c = q.v[f + 2], d = q.v[f + 3]; if a.y == c.y, a.z > d.z, abs(c.x - a.x - 1) < 0.01, abs(a.y - a.y.rounded(.down) - 0.03) > 0.005 { top.insert(SIMD2(Int(a.x), Int(d.z))) } } }
                        for x in i * 16..<i * 16 + 16 { for z in -38...38 { columns += 1; if !top.contains(SIMD2(x, z)) { gaps += 1; if gaps < 9 { let p = s.at(x, z), j = real.land.i(p.0, p.1); print("INFO own gap", p, "ground", real.land.ground[j], "water", real.land.water[j], "leaf", real.land.leaf[j], s.boat) } } } } } }
                ok(columns > 100000 && gaps == 0, "no holes in the land: \(gaps) of \(columns) columns"); ok(edge == 0, "the edge of the explored land stays out of sight (\(edge))")
                let s = real.site(false, need: 150, x0: 0, seed: 11, 1)!; t0 = Date(); var quads = 0; for i in 0..<9 { quads += real.slice(s, i).land.v.count / 4 }; print(String(format: "INFO a slice takes %.0f ms, %d faces", -t0.timeIntervalSinceNow * 1000 / 9, quads / 9))
                var foot = 0.0; for i in 0..<14000 { let a = Double(i) * 0.01; foot = max(foot, abs(real.foot(s, a + 0.01) - real.foot(s, a))) }; ok(foot < 0.02, "he climbs smoothly")
                exit(bad == 0 ? 0 : 1)
            }
            if args.contains("part9") {
                BlockWorld.fixedSeed = 7; let w = BlockWorld(); w.load(many, id: "ownjourney")
                for n in 1..<6 { let p = w.places[n]; for (m, o) in [("a", -0.2), ("b", 0.25), ("c", 3.5)] { for q in [p.t0 + o - 0.05, p.t0 + o] { w.update(pos: q, clock: q, palette: Palette(), bass: 0, wait: true) }; hud(w, "hop\(n)\(m)", many, p.t0 + o, locked: false) } }
                for (m, v, hot, mild) in [("sad", -0.9, 0.0, 0.0), ("happy", 0.9, 0, 0), ("angry", 0, 1, 0), ("dusk", 0, 0, 1), ("night", 0, 0, 1)] {
                    Mood.fixed = v; Mood.fixedAnger = hot; Mood.fixedCalm = mild; BlockWorld.quickNight = m == "night"; let when = m == "night" ? 14.0 : 6
                    for (k, st) in [Stage.wild, .wild, .sail].enumerated() { let w = BlockWorld(); w.load(Array(many[0..<6]), id: "feel\(k)", only: st, third: k > 0); for q in [when - 0.5, when - 0.2, when - 0.1, when] { w.update(pos: q, clock: 46 + q - when, palette: Palette(), bass: 0, wait: true) }; shot(w, 1, "ownmood-\(m)\(k)") }
                }
                // Words must be readable: from his eyes, nothing of the land may stand in front of them.
                Mood.fixed = 0; Mood.fixedAnger = 0; Mood.fixedCalm = 0; BlockWorld.quickNight = false; var seen = 0, hidden = 0
                for n in 0..<12 { let w = BlockWorld(); w.load(many, id: "see\(n)"); for p in w.phrases.prefix(16) { let l = w.legs[w.leg(at: p.start)]; guard l.stage == .wild else { continue }
                    let s = w.sites[l.site], X = w.walkerX(p.gone - 0.6), eye = SIMD3(X, real.foot(s, X) + 1.62, 0.0); guard p.gone - 0.6 > l.t0 else { continue }
                    for z in [-0.8, 0, 0.8] { let to = SIMD3(p.x, p.ground + 1.7, z * p.width / 2 * p.scale); var clear = true; for u in stride(from: 0.05, to: 0.97, by: 0.02) { let q = eye + (to - eye) * u; if let f = real.floor(s, Int(q.x.rounded(.down)), Int((q.z + 0.5).rounded(.down))), Double(f) > q.y { clear = false } }; seen += 1; if !clear { hidden += 1 } } } }
                ok(seen > 100 && Double(hidden) < Double(seen) * 0.01, "words in plain sight: \(hidden) of \(seen) points hidden by the land"); exit(bad == 0 ? 0 : 1)
            }
            BlockWorld.fixedSeed = 7; let w = BlockWorld(); w.load(many, id: "ownjourney"); var worst = 0.0, total = 0.0, holes = 0, frames = 0, q = 0.0, late = 0
            print("INFO", w.places.prefix(12).map { "\($0.stage)" }.joined(separator: " "))
            ok(w.places.filter { $0.stage.real && $0.site < 0 }.isEmpty && w.places.prefix(8).filter { $0.stage.real }.count >= 3, "the trip goes through your own world")
            while q < 110 { let a = ProcessInfo.processInfo.systemUptime; w.update(pos: q, clock: q, palette: Palette(), bass: 0); let ms = (ProcessInfo.processInfo.systemUptime - a) * 1000
                if frames > 30 { worst = max(worst, ms); if ms > 16 { late += 1 }; if !w.grounded(q) { holes += 1 } }; total += ms; frames += 1; q += 1.0 / 30; RunLoop.main.run(until: Date().addingTimeInterval(0.004)) }
            ok(holes == 0, "your own world: ground always there (\(holes) of \(frames) frames missing)"); ok(worst < 33, String(format: "your own world: no stutter, average %.2f ms, worst %.1f ms, %d late", total / Double(frames), worst, late))
            var plans: Set<String> = []; BlockWorld.fixedSeed = nil; for _ in 0..<30 { let w = BlockWorld(); w.load(many, id: "own"); plans.insert(w.sites.prefix(4).map { "\($0.x),\($0.z),\($0.turn)" }.joined(separator: " ")) }; ok(plans.count >= 29, "30 plays, \(plans.count) different sets of places")
            exit(bad == 0 ? 0 : 1)
        }
        if args.contains("part3") {
        // Ways of getting along, seen from behind.
        for (name, st, run) in [("walk3", Stage.plains, false), ("run3", .desert, true), ("boat3", .river, false), ("boat1", .river, false), ("fly3", .dragon, false)] {
            let w = BlockWorld(); w.load([many[0], many[9]], id: "w\(name)", only: st, run: run, third: name.hasSuffix("3"))
            for n in 0..<8 { let q = 12 + Double(n) * (st == .river ? 0.16 : st == .dragon ? 0.3 : run ? 0.097 : 0.123)
                for b in [0.8, 0.5, 0.3, 0.2, 0.1, 0.05, 0] { w.update(pos: q - b, clock: q - b, palette: Palette(), bass: 0, wait: true) }; shot(w, 1, "\(name)_\(n)") }
        }
        for (name, run, style) in [("sidewalk", false, 0.0), ("siderun", true, 0), ("sidewalkB", false, 1), ("siderunB", true, 1)] {
            BlockWorld.fixedStyle = style; BlockWorld.sideView = 1.35; let w = BlockWorld(); w.load([many[0], many[9]], id: name, only: .desert, run: run, third: true)
            for n in 0..<8 { let q = 12 + Double(n) * (run ? 0.097 : 0.123); for b in [0.8, 0.5, 0.3, 0.2, 0.1, 0.05, 0] { w.update(pos: q - b, clock: q - b, palette: Palette(), bass: 0, wait: true) }; shot(w, 1, "\(name)_\(n)") }
        }
        BlockWorld.sideView = nil; BlockWorld.fixedStyle = nil
        let fl = BlockWorld(); for i in 0..<40 { fl.load([many[0], many[9]], id: "flip\(i)", only: .plains, run: true, third: true); fl.update(pos: 3.6, clock: 3.6, palette: Palette(), bass: 0, wait: true); if fl.flipping { break } }
        for n in 0..<8 { let q = 3.15 + Double(n) * 0.13; fl.update(pos: q - 0.05, clock: q - 0.05, palette: Palette(), bass: 0, wait: true); fl.update(pos: q, clock: q, palette: Palette(), bass: 0, wait: true); shot(fl, 1, "flip_\(n)") }
        // Truly random: with no fixed seed, the same song gives a different trip each time, with all the ways of moving in the mix.
        BlockWorld.fixedSeed = nil; var trips: Set<String> = [], ways = [0, 0, 0, 0, 0]
        for _ in 0..<30 { let w = BlockWorld(); w.load(many, id: "same"); trips.insert(w.legs.prefix(8).map { "\($0.stage)\($0.run)\($0.third)" }.joined()); for g in w.legs where g.t0 < 200 { ways[g.stage == .river ? 4 : g.stage == .dragon ? 4 : (g.run ? 2 : 0) + (g.third ? 1 : 0)] += 1 } }
        ok(trips.count >= 29, "30 plays of one song gave \(trips.count) different trips"); ok(ways.min()! > 40, "a fair mix: walk \(ways[0]) + \(ways[1]) from behind, run \(ways[2]) + \(ways[3]) from behind, boat or dragon \(ways[4])")
        BlockWorld.fixedSeed = 7
        exit(bad == 0 ? 0 : 1)
        }
        let j = BlockWorld(); j.load(many, id: "journey")
        if let g = j.places.first(where: { g in g.stage == .nether && g.t0 > 5 }) { for (n, o) in [-2.6, -1.4, -0.6, -0.12].enumerated() { for q in [g.t0 + o - 0.05, g.t0 + o] { j.update(pos: q, clock: q, palette: Palette(), bass: 0, wait: true) }; shot(j, 1, "gate\(n)") } }
        ok(Set(j.places.prefix(12).map(\.stage)).count >= 8, "the journey visits \(Set(j.places.prefix(12).map(\.stage)).count) kinds of place in 12 stops, \(Int(j.places[11].t1)) s")
        ok(j.places.dropFirst().prefix(8).allSatisfy { g in !many.contains { $0.words[0].start < g.t0 && $0.words.last!.end > g.t0 } }, "places change between lines, not during them")
        ok((1..<2000).allSatisfy { let a = j.walkerX(Double($0) * 0.1), b = j.walkerX(Double($0) * 0.1 - 0.1); return a >= b && a - b < 0.7 }, "he never jumps or walks backwards")
        // Moments beside the path, each at three points.
        var shown: Set<String> = []
        for seed in 0..<40 { let w = BlockWorld(); w.load(many, id: "e\(seed)")
            let ev = w.encounters.filter { $0.x < w.walkerX(200) }, eggs = ev.filter(\.kind.isPlayer).count
            if seed < 12 { ok(eggs >= 1 && eggs <= 4 && zip(ev, ev.dropFirst()).allSatisfy { $1.at - $0.at > 6.5 } && !ev.contains { $0.stage == .dragon }, "song \(seed): \(ev.count) moments, \(eggs) with a player, never two together") }
            for e in ev where shown.count < 18 { let name = "\(e.kind)-\(e.stage)"; if !shown.insert(name).inserted || (shown.filter { $0.hasPrefix("\(e.kind)-") }.count > 2) { continue }
                let times: [Double] = e.kind.isPlayer ? [-4.4, -2.2, -1.3] : e.kind == .skeleton ? [-3.9, -3.3, -1.9] : [-2.6, -1.8, -1.2]
                for i in 0..<3 { let t = times[i]
                    let pos = e.at + t
                    for q in [pos - 0.04, pos] { w.update(pos: q, clock: q, palette: Palette(), bass: 0, wait: true) }
                    if i == 1 && e.kind.isPlayer && e.stage != .stronghold { hud(w, "ev-\(name)-\(i)", many, pos, locked: false) } else { shot(w, 1, "ev-\(name)-\(i)") }
                } }
        }
        ok(Set(shown.map { $0.split(separator: "-")[0] }).count == Encounter.Kind.allCases.count, "every kind of moment turns up")
        let gs = (0..<4000).map { Gait(Double($0) / 200, stepTime: 0.49) }, up = gs.map(\.rise)
        ok(zip(gs, gs.dropFirst()).allSatisfy { abs($0.rise - $1.rise) < 0.004 && abs($0.sway - $1.sway) < 0.002 && abs($0.swing - $1.swing) < 0.03 }, "the walk has no jumps")
        ok(up.max()! - up.min()! > 0.05 && up.max()! - up.min()! < 0.11, String(format: "head bobs %.1f cm at %.1f steps a second", (up.max()! - up.min()!) * 100, 0.47 * Stage.plains.pace))
        // One full stride, eight moments.
        let st8 = BlockWorld(); st8.load([many[0]], id: "stride", only: .plains)
        for n in 0..<8 { let q = 20 + Double(n) * 2 / 8 / (0.47 * Stage.plains.pace); for b in (0...30).reversed() { let k = q - Double(b) * 0.04; st8.update(pos: k, clock: 41 + k, palette: Palette(), bass: 0, wait: true) }; shot(st8, 1, "stride\(n)") }
        let lull = BlockWorld(); lull.load([many[0], many[5]], id: "lull", only: .plains)
        if let g = lull.phrases.first?.gone { for i in 0..<2 { let q = g + 2.3 + Double(i) * 0.25
            for n in 0...20 { let k = q - 1 + Double(n) * 0.05; lull.update(pos: k, clock: k, palette: Palette(), bass: 0, wait: true) }; shot(lull, 1, "arms\(i)") } }
        ok(Clip.ready, "Malfu's and McVader's walks and runs are loaded")
        let him = Rig(); him.skin(Skin.sheet); var blue = 0
        for n in [him.elbowR, him.elbowL] { n.enumerateHierarchy { c, _ in for m in c.geometry?.materials ?? [] { let b = NSBitmapImageRep(cgImage: m.diffuse.contents as! CGImage); for y in 0..<b.pixelsHigh { for x in 0..<b.pixelsWide { if let q = b.colorAt(x: x, y: y), q.alphaComponent > 0.5, q.blueComponent > q.redComponent { blue += 1 } } } } } }
        ok(blue == 0, "no blue below his elbows (\(blue) dots)")
        ok((16..<32).allSatisfy { y in (40..<56).allSatisfy { x in Skin.bare[x, y].z <= Skin.bare[x, y].x && Skin.bare[x - 8, y + 32].z <= Skin.bare[x - 8, y + 32].x } }, "no blue left on the arms he sees")
        for g in j.places.dropFirst().prefix(8) where g.stage == .dragon || (g.stage.world == 0 && j.places.first { $0.t1 == g.t0 }?.stage == .endCity) { for (n, o) in [-0.75, -0.4, -0.22, -0.12, 0.35, 0.9, 1.4, 1.9].enumerated() {
            for q in [g.t0 + o - 0.04, g.t0 + o] { j.update(pos: q, clock: q, palette: Palette(), bass: 0, wait: true) }; shot(j, 1, "fall\(g.stage == .dragon ? 6 : 0)_\(n)") } }
        // The whole trip at several times normal speed, watching for slow frames and missing ground.
        let sim = BlockWorld(); sim.load(many, id: "journey"); var worst = 0.0, total = 0.0, holes = 0, frames = 0, q = 0.0
        while q < 175 {
            let a = ProcessInfo.processInfo.systemUptime; sim.update(pos: q, clock: q, palette: Palette(), bass: 0); let ms = (ProcessInfo.processInfo.systemUptime - a) * 1000
            if frames > 30 { worst = max(worst, ms); if !sim.grounded(q) { holes += 1 } }; total += ms; frames += 1; q += 1.0 / 30; RunLoop.main.run(until: Date().addingTimeInterval(0.002))
        }
        ok(holes == 0, "ground is always there (\(holes) of \(frames) frames missing)"); ok(worst < 33, String(format: "no stutter: average %.2f ms, worst %.1f ms a frame", total / Double(frames), worst))
        for g in j.places.dropFirst().prefix(8) { for (n, o) in [("a", -1.2), ("b", 0.45)] {
            j.update(pos: g.t0 + o - 0.05, clock: g.t0 + o, palette: Palette(), bass: 0, wait: true); j.update(pos: g.t0 + o, clock: g.t0 + o + 0.05, palette: Palette(), bass: 0, wait: true); shot(j, 1, "go\(g.stage.rawValue)\(n)") } }
    }
    if args.contains("pictures") { exit(bad == 0 ? 0 : 1) }
    }
    let old = UserDefaults.standard.integer(forKey: "mode"), v = Viewer(NSScreen.main!, Color.black); var closed = false; v.onClose = { closed = true }
    func press(_ c: String) { v.keyDown(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: c, charactersIgnoringModifiers: c, isARepeat: false, keyCode: 0)!) }
    press("2"); ok(UserDefaults.standard.integer(forKey: "mode") == 2, "key 2 picks the block world"); press("1"); ok(UserDefaults.standard.integer(forKey: "mode") == 1, "key 1 goes back")
    press("\u{1b}"); ok(closed, "Esc closes full screen"); UserDefaults.standard.set(max(1, old), forKey: "mode")
    // The full-screen view can always be left again.
    let full = App(); full.hotKeys()
    func beat(_ s: Double) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
    func hot(_ n: UInt32) { var e: EventRef?; CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &e); var id = EventHotKeyID(signature: 0x4146_4757, id: n); SetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &id); SendEventToEventTarget(e, GetApplicationEventTarget()) }
    hot(3); beat(0.25); ok(full.viewer?.isVisible == true && full.escapeReady, "the shortcut opens full screen, and Esc is ready"); ok(full.viewer?.isKeyWindow == true, "it has the keyboard without its app being in front")
    ok(full.viewer?.collectionBehavior.contains(.canJoinAllSpaces) == false, "it stays on one desktop")
    hot(4); beat(0.05); ok(full.viewer == nil && !full.escapeReady, "Esc closes it and is given back")
    hot(3); beat(0.05); hot(3); ok(full.viewer == nil, "the shortcut closes it too")
    hot(3); beat(0.05); if let v = full.viewer, let e = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 50, y: 50), modifierFlags: [], timestamp: 0, windowNumber: v.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { v.sendEvent(e) }; ok(full.viewer == nil, "a click closes it")
    hot(3); beat(0.05); NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil); beat(0.05); ok(full.viewer == nil, "going to another desktop closes it")
    ok(Viewer.under < .mainMenu && Viewer.over > .mainMenu, "at the top edge the menu bar comes over it")
    let sp = LockSpace(); ok(sp != nil, "lock screen calls available")
    if let sp {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 2, height: 2), styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.orderFrontRegardless(); sp.put(w); RunLoop.main.run(until: Date().addingTimeInterval(0.2)); ok(sp.holds(w), "window is really in the lock screen space")
        let w2 = Overlay(NSScreen.main!, Color.clear); w2.orderFrontRegardless(); ok(!sp.holds(w2), "ordinary window is not"); sp.put(w2); RunLoop.main.run(until: Date().addingTimeInterval(0.2)); ok(sp.holds(w2), "real overlay is too"); w2.close(); w.close()
    }
    // Skip from one song to another before the first one's lyrics have arrived.
    let k = Player(), sep = "\u{1f}"
    func song(_ id: String, _ t: String, _ a: String, _ al: String, _ ms: Int, _ pos: String) {
        k.apply(["playing", id, t, a, al, "\(ms)", pos, ""].joined(separator: sep), ProcessInfo.processInfo.systemUptime, nil)
    }
    func settle(_ s: Double, _ done: () -> Bool) { let u = Date().addingTimeInterval(s); while Date() < u && !done() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) } }
    song("a", "Blinding Lights", "The Weeknd", "After Hours", 200040, "50,5")
    ok(abs(k.position - k.offset - 50.5) < 0.2, "position read, comma decimals too")
    song("b", "Never Gonna Give You Up", "Rick Astley", "Whenever You Need Somebody", 213573, "0.0")
    ok(k.lines.isEmpty && k.track?.uri == "b" && k.position - k.offset < 0.2, "skip clears old lyrics and restarts the clock")
    settle(20) { !k.lines.isEmpty }; settle(3) { false }
    let direct = k.lines.flatMap(\.words).map { $0.text.lowercased() }
    ok(direct.contains { $0.hasPrefix("gonna") }, "next song's lyrics loaded after a skip (\(k.lines.count) lines)")
    song("a", "Blinding Lights", "The Weeknd", "After Hours", 200040, "0"); settle(20) { !k.lines.isEmpty }
    ok(!k.lines.isEmpty && !k.lines.flatMap(\.words).contains { $0.text.lowercased().hasPrefix("gonna") }, "and back again")

    for (n, a, al, dur, id) in [("As It Was", "Harry Styles", "Harry's House", 167.3, "4Dvkj6JhhA12EX05fT7y2e"), ("Smooth Operator", "Sade", "Diamond Life", 298.8, "x"), ("Dancin - Krono Remix", "Aaron Smith", "Dancin", 198.0, "x"),
                                ("Earrings", "Malcolm Todd", "", 152.0, "x"), ("Blinding Lights", "The Weeknd", "After Hours", 200.04, "0VjIjW4GlUZAMYd2vXMi3b"), ("Starboy", "The Weeknd", "Starboy", 230.45, "x"), ("Way down We Go", "KALEO", "A/B", 213.7, "0y1QJc3SJVPKJ1OvFmFqe6"), ("Kesariya", "Arijit Singh", "Brahmastra", 268.0, "x")] {
        var r: Song?, done = false, t0 = Date()
        Task { r = await LyricsAPI.fetch(Track(uri: "spotify:track:" + id, title: n, artist: a, album: al, duration: dur, art: "")); done = true }
        settle(20) { done }
        print("INFO \(n): first lines \((r?.lines.prefix(4).map { String(format: "%.2f", $0.start) } ?? []).joined(separator: " ")) | \(r?.lines.count ?? -1) lines, \(r?.exact == true ? "EXACT" : "estimated") \(r?.source ?? "-") \(String(format: "%.1fs", -t0.timeIntervalSinceNow))"); t0 = Date()
    }
    let p = Player(); p.start()
    let until = Date().addingTimeInterval(15)
    while Date() < until && p.lines.isEmpty { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
    print("INFO Spotify: playing=\(p.playing) track=\(p.status) lines=\(p.lines.count) position=\(String(format: "%.1f", p.position))")
    exit(bad == 0 ? 0 : 1)
}
