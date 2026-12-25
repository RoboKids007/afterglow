import Foundation

struct Word { var text: String; var start: Double; var end: Double; var icon: String? }
struct Line { var start: Double; var end: Double; var words: [Word] }
struct Song { var lines: [Line]; var exact: Bool; var source: String }   // exact = real per-word timings, not estimates

enum LRC {
    static func seconds(_ s: Substring) -> Double? {
        let p = s.split(separator: ":")
        guard p.count == 2, let m = Double(p[0]), let sec = Double(p[1]) else { return nil }
        return m * 60 + sec
    }

    /// Parses LRC text. Uses real per-word stamps (<mm:ss.xx>) when present, otherwise estimates them.
    static func parse(_ text: String) -> [Line] {
        var raw: [(Double, String)] = []
        for l in text.split(whereSeparator: \.isNewline) {
            var rest = l[...], stamps: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                guard let t = seconds(rest[rest.index(after: rest.startIndex)..<close]) else { break }
                stamps.append(t)
                rest = rest[rest.index(after: close)...]
            }
            let body = rest.trimmingCharacters(in: .whitespaces)
            for t in stamps { raw.append((t, body)) }
        }
        raw.sort { $0.0 < $1.0 }
        var out: [Line] = []
        for (i, r) in raw.enumerated() where !r.1.isEmpty {
            let next = i + 1 < raw.count ? raw[i + 1].0 : r.0 + 5
            let words = r.1.contains("<") ? stamped(r.1, start: r.0, next: next) : estimated(r.1, start: r.0, next: next)
            if !words.isEmpty { out.append(Line(start: r.0, end: max(next, r.0 + 0.2), words: words)) }
        }
        return out
    }

    static func estimated(_ s: String, start: Double, next: Double) -> [Word] {
        let parts = s.split(separator: " ").map(String.init)
        let weights = parts.map { Double($0.filter(\.isLetter).count) + 2 }
        let total = max(weights.reduce(0, +), 1)
        // Long gaps after a line are usually instrumental, so don't stretch the words across them.
        let span = max(0.2, min((next - start) * 0.9, max(1.0, total * 0.11)))
        var t = start
        return zip(parts, weights).map { p, w in
            let d = span * w / total
            defer { t += d }
            return Word(text: p, start: t, end: t + d, icon: Icons.lookup(p))
        }
    }

    private static func stamped(_ s: String, start: Double, next: Double) -> [Word] {
        var out: [Word] = [], t = start
        for piece in s.split(separator: "<") {
            var txt = piece
            if let c = piece.firstIndex(of: ">"), let v = seconds(piece[..<c]) {
                t = v; txt = piece[piece.index(after: c)...]
            }
            for w in txt.split(separator: " ") { out.append(Word(text: String(w), start: t, end: t, icon: Icons.lookup(String(w)))) }
        }
        for i in out.indices { out[i].end = max(out[i].start + 0.05, i + 1 < out.count ? out[i + 1].start : next) }
        return out
    }
}

enum Icons {
    static let map: [String: String] = [
        "you": "person.fill", "me": "person.fill", "we": "person.2.fill", "us": "person.2.fill",
        "love": "heart.fill", "heart": "heart.fill", "baby": "heart.fill", "broken": "heart.slash.fill",
        "night": "moon.stars.fill", "tonight": "moon.stars.fill", "moon": "moon.fill", "star": "star.fill", "stars": "sparkles",
        "sun": "sun.max.fill", "day": "sun.max.fill", "morning": "sunrise.fill", "rain": "cloud.rain.fill", "storm": "cloud.bolt.fill",
        "fire": "flame.fill", "burn": "flame.fill", "hot": "flame.fill", "cold": "snowflake", "snow": "snowflake",
        "light": "lightbulb.fill", "lights": "lightbulb.fill", "dark": "moon.fill", "water": "drop.fill", "tears": "drop.fill", "cry": "drop.fill",
        "car": "car.fill", "drive": "car.fill", "road": "road.lanes", "fly": "airplane", "plane": "airplane", "run": "figure.run", "walk": "figure.walk",
        "dance": "figure.dance", "home": "house.fill", "house": "house.fill", "door": "door.left.hand.open", "phone": "phone.fill", "call": "phone.fill",
        "money": "dollarsign.circle.fill", "gold": "crown.fill", "king": "crown.fill", "queen": "crown.fill", "music": "music.note", "song": "music.note",
        "sing": "music.mic", "eyes": "eye.fill", "see": "eye.fill", "look": "eye.fill", "hear": "ear.fill", "time": "clock.fill", "wait": "hourglass",
        "world": "globe", "city": "building.2.fill", "flowers": "camera.macro", "tree": "tree.fill", "hand": "hand.raised.fill", "hands": "hand.raised.fill",
        "mind": "brain.head.profile", "sleep": "bed.double.fill", "bed": "bed.double.fill", "dream": "cloud.fill", "dreams": "cloud.fill",
        "kill": "xmark", "stop": "octagon.fill", "gone": "wind", "wind": "wind", "drink": "wineglass.fill", "game": "gamecontroller.fill", "smile": "face.smiling.fill"]
    static func lookup(_ w: String) -> String? {
        map[w.lowercased().trimmingCharacters(in: .punctuationCharacters)]
    }
}

struct Track: Equatable { var uri, title, artist, album: String; var duration: Double; var art: String }

/// Reads TTML lyrics, where every sung syllable carries its own start and end time.
final class TTML: NSObject, XMLParserDelegate {
    private var lines: [Line] = [], words: [Word] = [], stack: [Bool] = []     // stack: is this span being skipped?
    private var inP = false, glued = false, stamp: (Double, Double)?, pTime = (0.0, 0.0), plain = ""
    private(set) var duration = 0.0, exact = false

    static func time(_ s: String?) -> Double? {
        guard let s else { return nil }
        let parts = s.replacingOccurrences(of: "s", with: "").split(separator: ":").map { Double($0) }
        guard !parts.isEmpty, !parts.contains(where: { $0 == nil }) else { return nil }
        return parts.reduce(0) { $0 * 60 + $1! }
    }
    static func parse(_ xml: String) -> (lines: [Line], duration: Double, exact: Bool) {
        let t = TTML(), p = XMLParser(data: Data(xml.utf8)); p.delegate = t
        guard p.parse() else { return ([], 0, false) }
        var l = t.lines.sorted { $0.start < $1.start }
        for i in l.indices { l[i].end = max(l[i].start + 0.2, min(l[i].end + 1.2, i + 1 < l.count ? l[i + 1].start : .infinity)) }
        return (l, t.duration, t.exact)
    }
    func parser(_ p: XMLParser, didStartElement n: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
        switch n {
        case "body": duration = TTML.time(a["dur"]) ?? 0
        case "p": inP = true; words = []; plain = ""; glued = false; pTime = (TTML.time(a["begin"]) ?? 0, TTML.time(a["end"]) ?? 0)
        case "span" where inP:
            // Backing vocals, translations and romanisation are nested spans with a role; leave them out.
            let skip = stack.last == true || a["ttm:role"] != nil
            stack.append(skip)
            if !skip, let b = TTML.time(a["begin"]), let e = TTML.time(a["end"]) { stamp = (b, e) }
        default: break
        }
    }
    func parser(_ p: XMLParser, foundCharacters s: String) {
        guard inP, stack.last != true else { return }
        plain += s
        guard let (b, e) = stamp else { if s.contains(where: \.isWhitespace) { glued = false }; return }
        for (i, piece) in s.split(separator: " ", omittingEmptySubsequences: false).enumerated() {
            if i > 0 { glued = false }
            if piece.isEmpty { continue }
            if glued, !words.isEmpty { words[words.count - 1].text += piece; words[words.count - 1].end = e }   // next syllable of the same word
            else { words.append(Word(text: String(piece), start: b, end: e, icon: nil)) }
            glued = true
        }
    }
    func parser(_ p: XMLParser, didEndElement n: String, namespaceURI: String?, qualifiedName: String?) {
        if n == "span", inP { if !stack.isEmpty { stack.removeLast() }; stamp = nil }
        guard n == "p" else { return }
        inP = false; stack = []
        if !words.isEmpty {
            exact = true
            for i in words.indices { words[i].icon = Icons.lookup(words[i].text) }
            lines.append(Line(start: words[0].start, end: max(pTime.1, words.last!.end), words: words))
        } else {
            let t = plain.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { lines.append(Line(start: pTime.0, end: pTime.1, words: LRC.estimated(t, start: pTime.0, next: pTime.1))) }
        }
    }
}

enum LyricsAPI {
    struct Hit: Decodable { var duration: Double?; var syncedLyrics: String?; var hasWordSync: Bool?; var lyricsfile: String? }

    /// nil = network trouble (worth retrying); no lines = no synced lyrics exist.
    /// Asks every source at once and prefers real word timings made for this exact recording.
    static func fetch(_ t: Track) async -> Song? {
        async let a = amll(t), b = wordTTML(t), c = lrclib(t)
        if let s = await a { return s }
        if let s = await b { return s }
        return await c
    }

    /// Community word timings filed under the Spotify track number.
    private static func amll(_ t: Track) async -> Song? {
        guard let id = t.uri.split(separator: ":").last, id.count == 22, id.allSatisfy({ $0.isASCII && $0.isLetter || $0.isNumber }) else { return nil }
        guard let d = await get("https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main/spotify-lyrics/\(id).ttml", [:]) else { return nil }
        return song(String(decoding: d, as: UTF8.self), t, "AMLL")
    }
    private static func wordTTML(_ t: Track) async -> Song? {
        struct R: Decodable { var ttml: String? }
        guard let d = await get("https://lyrics-api.boidu.dev/getLyrics", ["s": t.title, "a": t.artist, "al": t.album, "d": "\(Int(t.duration.rounded()))"]),
              let x = (try? JSONDecoder().decode(R.self, from: d))?.ttml else { return nil }
        return song(x, t, "Better Lyrics")
    }
    static func song(_ xml: String, _ t: Track, _ source: String) -> Song? {
        let r = TTML.parse(xml)
        // A different length means a different recording, so its timings would be wrong.
        guard r.exact, r.lines.count > 3, r.duration == 0 || abs(r.duration - t.duration) <= 2, r.lines.last!.start < t.duration + 1 else { return nil }
        return Song(lines: r.lines, exact: true, source: source)
    }

    private static func lrclib(_ t: Track) async -> Song? {
        let base = "https://lrclib.net/api/"
        async let g = get(base + "get", ["track_name": t.title, "artist_name": t.artist, "album_name": t.album, "duration": "\(Int(t.duration.rounded()))"])
        async let s = get(base + "search", ["track_name": clean(t.title), "artist_name": t.artist])
        let one = (await g).flatMap { try? JSONDecoder().decode(Hit.self, from: $0) }
        let found = (await s).flatMap { try? JSONDecoder().decode([Hit].self, from: $0) }
        // Only accept the same-length recording, otherwise the words drift.
        let near = (found ?? []).filter { abs(($0.duration ?? 0) - t.duration) <= 3 }.sorted { abs($0.duration! - t.duration) < abs($1.duration! - t.duration) }
        let hits = (one.map { [$0] } ?? []) + near
        // Uploads of one song can disagree by most of a second. Trust the version the others agree with most.
        let versions = hits.prefix(12).compactMap { $0.syncedLyrics.map(LRC.parse) }.filter { $0.count > 3 }
        let lines = versions.min { a, b in versions.reduce(0) { $0 + gap(a, $1) } < versions.reduce(0) { $0 + gap(b, $1) } } ?? []
        for h in hits where h.hasWordSync == true && abs((h.duration ?? 0) - t.duration) <= 1.5 {
            if let f = h.lyricsfile, case let w = wordFile(f), versions.contains(where: { plausible(w, against: $0) }) { return Song(lines: w, exact: true, source: "LRCLIB") }
        }
        if lines.isEmpty && one == nil && found == nil { return nil }
        return Song(lines: lines, exact: false, source: "LRCLIB")
    }

    /// LRCLIB's word file: a small YAML list of lines, each with a list of words and start times.
    static func wordFile(_ f: String) -> [Line] {
        var out: [Line] = [], lineEnd: [Double] = [], text = "", inWord = false
        for raw in f.split(separator: "\n") {
            let indent = raw.prefix { $0 == " " }.count, s = raw.trimmingCharacters(in: .whitespaces)
            func ms(_ k: String) -> Double? { s.hasPrefix(k) ? Double(s.dropFirst(k.count).trimmingCharacters(in: .whitespaces)).map { $0 / 1000 } : nil }
            if s.hasPrefix("- text:") {
                inWord = indent > 0; text = unquote(s.dropFirst(7).trimmingCharacters(in: .whitespaces))
                if !inWord { out.append(Line(start: 0, end: 0, words: [])); lineEnd.append(0) }
            } else if let v = ms("start_ms:"), !out.isEmpty {
                let i = out.count - 1
                if inWord { let w = text.trimmingCharacters(in: .whitespaces); if !w.isEmpty { out[i].words.append(Word(text: w, start: v, end: v, icon: Icons.lookup(w))) } } else { out[i].start = v }
            } else if let v = ms("end_ms:"), !out.isEmpty, !inWord { lineEnd[out.count - 1] = v }
        }
        for i in out.indices {
            for k in out[i].words.indices { out[i].words[k].end = max(out[i].words[k].start + 0.05, k + 1 < out[i].words.count ? out[i].words[k + 1].start : lineEnd[i]) }
            out[i].start = out[i].words.first?.start ?? out[i].start
            out[i].end = max(out[i].start + 0.2, min(max(lineEnd[i], out[i].words.last?.end ?? 0) + 1.2, i + 1 < out.count ? (out[i + 1].words.first?.start ?? out[i + 1].start) : .infinity))
        }
        return out.filter { !$0.words.isEmpty }
    }
    private static func unquote(_ s: String) -> String {
        if s.hasPrefix("\""), let v = try? JSONDecoder().decode(String.self, from: Data(s.utf8)) { return v }
        if s.count > 1, s.hasPrefix("'"), s.hasSuffix("'") { return String(s.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'") }
        return s
    }
    /// Typical distance in seconds between the line starts of two versions.
    static func gap(_ a: [Line], _ b: [Line]) -> Double {
        let d = a.map { x in b.map { abs($0.start - x.start) }.min() ?? 9 }.sorted(); return d.isEmpty ? 9 : d[d.count / 2]
    }
    /// Some of these files are machine-made and badly wrong, so they must be singable and agree with the line times.
    static func plausible(_ w: [Line], against l: [Line]) -> Bool {
        guard w.count > 3, l.count > 3 else { return false }
        let spans = w.flatMap(\.words).map { $0.end - $0.start }.sorted()
        let off = w.map { x in l.map { abs($0.start - x.start) }.min()! }.sorted()
        return spans[spans.count / 2] >= 0.1 && off[off.count / 2] < 0.35 && off[off.count * 9 / 10] < 1.2
    }

    static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s*[\(\[](feat|ft|with)\b.*?[\)\]]|\s+-\s+.*(remaster|version|edit|mix|live).*$"#, with: "", options: [.regularExpression, .caseInsensitive])
    }
    /// The body on success, otherwise nil ("{}" when LRCLIB says the song is unknown).
    private static func get(_ url: String, _ q: [String: String]) async -> Data? {
        var c = URLComponents(string: url)!
        if !q.isEmpty {
            c.queryItems = q.map { URLQueryItem(name: $0.key, value: $0.value) }
            c.percentEncodedQuery = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        var r = URLRequest(url: c.url!, timeoutInterval: 8)
        r.setValue("lyrics-client/1.0", forHTTPHeaderField: "User-Agent")
        guard let (d, resp) = try? await URLSession.shared.data(for: r), let code = (resp as? HTTPURLResponse)?.statusCode else { return nil }
        return code == 200 ? d : code == 404 && url.contains("lrclib") ? Data("{}".utf8) : nil
    }
}
