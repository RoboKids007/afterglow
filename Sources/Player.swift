import AppKit
import SwiftUI

struct Palette { var a = Color(red: 1, green: 0.27, blue: 0.4), b = Color(red: 0.75, green: 0.2, blue: 0.9) }

final class Player: ObservableObject {
    @Published var track: Track?
    @Published var lines: [Line] = []
    @Published var palette = Palette()
    @Published var playing = false
    @Published var status = "Waiting for Spotify"
    var offset: Double { UserDefaults.standard.double(forKey: "offset") }
    private var basePos = 0.0, baseAt = ProcessInfo.processInfo.systemUptime
    private let q = DispatchQueue(label: "spotify")
    private var timer: Timer?
    private lazy var script = NSAppleScript(source: """
    tell application id "com.spotify.client"
      set d to character id 31
      set s to (player state as string)
      try
        set t to current track
        return s & d & (id of t) & d & (name of t) & d & (artist of t) & d & (album of t) & d & (duration of t) & d & (player position as string) & d & (artwork url of t)
      on error
        return "stopped"
      end try
    end tell
    """)

    var position: Double {
        basePos + (playing ? ProcessInfo.processInfo.systemUptime - baseAt : 0) + offset
    }

    private var watching: NSObjectProtocol?

    func start() {
        guard timer == nil else { return }
        // Spotify announces play, pause and skip, so lyrics switch immediately; the timer corrects drift.
        watching = DistributedNotificationCenter.default().addObserver(forName: .init("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main) { [weak self] n in
            // "Stopped" is also sent while Spotify quits; asking it anything then could reopen it.
            if n.userInfo?["Player State"] as? String != "Stopped" { self?.poll() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.poll() }
        poll()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        if let w = watching { DistributedNotificationCenter.default().removeObserver(w) }
        watching = nil
        playing = false; track = nil; lines = []; status = "Waiting for Spotify"
    }

    func poll() {
        // Never talk to Spotify when it is closed: AppleScript would launch it.
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty else {
            if playing { playing = false }
            if status != "Spotify is closed" { status = "Spotify is closed" }
            return
        }
        q.async { [self] in
            guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty else { return }
            var err: NSDictionary?
            let t0 = ProcessInfo.processInfo.systemUptime
            let out = script?.executeAndReturnError(&err).stringValue
            let at = (t0 + ProcessInfo.processInfo.systemUptime) / 2
            DispatchQueue.main.async { if self.timer != nil { self.apply(out, at, err) } }   // ignore answers that arrive after stop()
        }
    }

    func apply(_ out: String?, _ at: Double, _ err: NSDictionary?) {
        let p = (out ?? "").components(separatedBy: "\u{1f}")
        guard p.count >= 8 else {
            if playing { playing = false }
            let s = err == nil ? "Nothing playing" : "Can't read Spotify (allow it in Privacy & Security > Automation)"
            if status != s { status = s }
            return
        }
        let now = p[0] == "playing"
        let pos = Double(p[6].replacingOccurrences(of: ",", with: ".")) ?? 0
        let predicted = basePos + (playing ? at - baseAt : 0)
        // Ignore tiny jitter so the animation stays smooth.
        if abs(predicted - pos) > 0.08 || now != playing || track?.uri != p[1] { basePos = pos; baseAt = at }
        if now != playing { playing = now }
        guard track?.uri != p[1] else { return }
        let t = Track(uri: p[1], title: p[2], artist: p[3], album: p[4], duration: (Double(p[5]) ?? 0) / 1000, art: p[7])
        track = t; lines = []; status = "\(t.title) – \(t.artist)"
        Task { await loadLyrics(t) }
        Task { await loadArt(t) }
    }

    @MainActor private func loadLyrics(_ t: Track) async {
        for wait in [2, 5, 15, 30, 0] {
            let got = await LyricsAPI.fetch(t)
            guard track?.uri == t.uri else { return }     // skipped meanwhile
            if let got {
                lines = got.lines
                status = "\(t.title) – " + (got.lines.isEmpty ? "no synced lyrics" : got.exact ? "exact word timings (\(got.source))" : "line timings, words estimated")
                return
            }
            try? await Task.sleep(nanoseconds: UInt64(wait) * 1_000_000_000)
            guard track?.uri == t.uri else { return }
        }
        status = "\(t.title) – lyrics service unreachable"
    }

    @MainActor private func loadArt(_ t: Track) async {
        guard let u = URL(string: t.art), u.scheme == "https", let (d, _) = try? await URLSession.shared.data(from: u),
              let p = Player.colours(d), track?.uri == t.uri else { return }
        withAnimation(.easeInOut(duration: 1)) { palette = p }
    }

    /// Finds the two strongest vivid hues in the cover.
    static func colours(_ d: Data) -> Palette? {
        guard let img = NSImage(data: d)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let n = 40
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let c = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.draw(img, in: CGRect(x: 0, y: 0, width: n, height: n))
        var bins = [Double](repeating: 0, count: 24), sat = bins
        for i in stride(from: 0, to: px.count, by: 4) {
            let col = NSColor(srgbRed: CGFloat(px[i]) / 255, green: CGFloat(px[i + 1]) / 255, blue: CGFloat(px[i + 2]) / 255, alpha: 1)
            let s = Double(col.saturationComponent), w = s * s * Double(col.brightnessComponent)
            let b = min(23, Int(col.hueComponent * 24)); bins[b] += w; sat[b] += w * s
        }
        let first = bins.indices.max { bins[$0] < bins[$1] }!
        guard bins[first] > 8 else { return Palette(a: .white, b: Color(white: 0.6)) }   // black-and-white cover
        func dist(_ x: Int) -> Int { min(abs(x - first), 24 - abs(x - first)) }
        let second = bins.indices.filter { dist($0) >= 2 }.max { bins[$0] < bins[$1] }!
        func col(_ b: Int) -> Color { Color(hue: (Double(b) + 0.5) / 24, saturation: min(0.9, max(0.55, sat[b] / max(bins[b], 0.001))), brightness: 1) }
        return Palette(a: col(first), b: bins[second] > bins[first] * 0.08 ? col(second) : col(first))
    }
}
