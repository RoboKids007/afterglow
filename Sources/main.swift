import AppKit
import Carbon.HIToolbox
import IOKit.pwr_mgt
import SwiftUI

/// Private macOS calls that place a window above the lock screen. Every one is optional: if an update removes them, nothing is drawn.
final class LockSpace {
    private typealias Conn = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias Show = @convention(c) (Int32, CFArray) -> Int32
    private typealias Add = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32
    private let cid: Int32, add: Add
    let space: Int32
    init?() {
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
              let c = dlsym(h, "SLSMainConnectionID"), let m = dlsym(h, "SLSSpaceCreate"), let l = dlsym(h, "SLSSpaceSetAbsoluteLevel"),
              let s = dlsym(h, "SLSShowSpaces"), let a = dlsym(h, "SLSSpaceAddWindowsAndRemoveFromSpaces") else { return nil }
        cid = unsafeBitCast(c, to: Conn.self)()
        space = unsafeBitCast(m, to: Create.self)(cid, 1, 0)
        add = unsafeBitCast(a, to: Add.self)
        guard space != 0 else { return nil }
        _ = unsafeBitCast(l, to: Create.self)(cid, space, 400)
        _ = unsafeBitCast(s, to: Show.self)(cid, [space] as CFArray)
    }
    /// Asks macOS which spaces a window is really in.
    func holds(_ w: NSWindow) -> Bool {
        typealias Copy = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW), let f = dlsym(h, "SLSCopySpacesForWindows") else { return false }
        return (unsafeBitCast(f, to: Copy.self)(cid, 15, [w.windowNumber] as CFArray)?.takeRetainedValue() as? [Int] ?? []).contains(Int(space))
    }
    func put(_ w: NSWindow) { _ = add(cid, space, [w.windowNumber] as CFArray, 7) }
}

/// Set when the app was opened only to show the boat ride.
let belowTour = CommandLine.arguments.contains("--below"), boatTour = CommandLine.arguments.contains("--boat"), portalTour = CommandLine.arguments.contains("--portal"), moodTour = CommandLine.arguments.contains("--sad") ? -0.9 : CommandLine.arguments.contains("--happy") ? 0.9 : 0, hotTour = CommandLine.arguments.contains("--angry"), calmTour = CommandLine.arguments.contains("--calm"), worldTour = CommandLine.arguments.contains("--world") ? Stage.wild : CommandLine.arguments.contains("--sea") ? .sail : CommandLine.arguments.contains("--nether") ? .nether : CommandLine.arguments.contains("--end") ? .endCity : nil, feelTour = moodTour != 0 || hotTour || calmTour

struct Live: View {
    @ObservedObject var player: Player
    let beat: Beat, locked: Bool, shownAt = ProcessInfo.processInfo.systemUptime
    @AppStorage("style") var style = Style.kinetic.rawValue
    @AppStorage("glow") var glow = true
    @AppStorage("mode") var mode = 1
    final class Link { var trip = Trip() }
    @State private var link = Link()
    var body: some View {
        GeometryReader { geo in
            if mode == 2 {
                ZStack {
                    BlockScene { w in
                        let t = ProcessInfo.processInfo.systemUptime
                        Mood.off = UserDefaults.standard.object(forKey: "mood") as? Bool == false
                        RealWorld.off = UserDefaults.standard.object(forKey: "ownWorld") as? Bool == false
                        w.load(player.lines, id: player.track?.uri ?? "", only: worldTour ?? (boatTour ? .river : calmTour ? .river : feelTour ? .plains : nil), run: moodTour > 0 || hotTour, tour: boatTour || feelTour || worldTour != nil)
                        w.update(pos: player.position, clock: t, palette: player.palette, bass: 0); link.trip = w.trip
                        w.trip.progress = player.position / max(1, player.track?.duration ?? 1); w.trip.line = player.lines.lastIndex { $0.start <= player.position }.map { $0 + 1 } ?? 0
                        return locked ? reveal(t) : 0
                    }
                    TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
                        BlockCaption(lines: player.lines, title: player.track?.title ?? "Play a song in Spotify", artist: player.track?.artist ?? "", pos: player.position, locked: locked,
                                     reveal: locked ? reveal(ProcessInfo.processInfo.systemUptime) : 0, H: geo.size.height, date: ctx.date, trip: link.trip)
                    }
                }
            } else {
                TimelineView(.animation(minimumInterval: 1 / 60)) { ctx in
                    let t = ProcessInfo.processInfo.systemUptime, l = beat.levels(t)
                    Frame(lines: player.lines, title: player.track?.title ?? "", artist: player.track?.artist ?? "", palette: player.palette,
                          pos: player.position, clock: t, bass: l.bass, loud: l.loud, style: Style(rawValue: style) ?? .kinetic,
                          glow: glow, locked: locked, reveal: locked ? reveal(t) : 0, size: geo.size, date: ctx.date)
                }
            }
        }.ignoresSafeArea()
    }
    /// Uncovers the password area right after locking and whenever the keyboard, mouse or trackpad is used.
    func reveal(_ t: Double) -> Double {
        let idle = [CGEventType.keyDown, .mouseMoved, .leftMouseDown].map { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) }.min() ?? 99
        return 1 - ease((min(idle, t - shownAt) - 5) / 1)
    }
}

final class Overlay: NSWindow {
    init(_ screen: NSScreen, _ view: some View) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false; isOpaque = false; backgroundColor = .clear; hasShadow = false
        ignoresMouseEvents = true                         // clicks always reach the real lock screen
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        contentView = NSHostingView(rootView: view)
        setFrame(screen.frame, display: true)
    }
    override var canBecomeKey: Bool { false }             // typing always reaches the password field
    override var canBecomeMain: Bool { false }
}

/// Full-screen view for while the Mac is unlocked: 1 and 2 switch the look. Esc, a click, or going to another app or desktop closes it.
final class Viewer: NSPanel {
    var onClose: (() -> Void)?
    private var watch: Timer?, seen: [NSObjectProtocol] = []
    init(_ screen: NSScreen, _ view: some View) {
        // A panel gets the keyboard without its app having to be in front, which macOS often refuses after a shortcut.
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false; backgroundColor = .black; hidesOnDeactivate = false; level = Viewer.over; collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        contentView = NSHostingView(rootView: ZStack { view; Hint() }); setFrame(screen.frame, display: true)
        seen = [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification].map { n in
            NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main) { [weak self] e in
                if (e.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier != getpid() { self?.onClose?() }
            }
        }
        // Moving the mouse to the top edge uncovers the menu bar, so its options can be used.
        watch = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }; let down = screen.frame.maxY - NSEvent.mouseLocation.y
            if down < 3 { self.level = Viewer.under } else if down > 60, RunLoop.main.currentMode != .eventTracking { self.level = Viewer.over }
        }
        RunLoop.main.add(watch!, forMode: .common)
    }
    static let over = NSWindow.Level.mainMenu + 1, under = NSWindow.Level.floating
    override func close() { watch?.invalidate(); watch = nil; seen.forEach(NSWorkspace.shared.notificationCenter.removeObserver); seen = []; super.close() }
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ e: NSEvent) { if e.type == .leftMouseDown || e.type == .rightMouseDown { onClose?() } else { super.sendEvent(e) } }
    override func cancelOperation(_ s: Any?) { onClose?() }
    override func keyDown(with e: NSEvent) {
        switch e.charactersIgnoringModifiers {
        case "1": UserDefaults.standard.set(1, forKey: "mode")
        case "2": UserDefaults.standard.set(2, forKey: "mode")
        case "\u{1b}": onClose?()
        default: break
        }
    }
    struct Hint: View {
        @State private var on = true
        var body: some View {
            VStack { Text("Press Esc or click to close. Move the mouse to the top for the menu.").font(.system(size: 15, weight: .medium)).foregroundStyle(.white).padding(.horizontal, 18).padding(.vertical, 10).background(.black.opacity(0.65), in: Capsule()).padding(.top, 48); Spacer() }
                .opacity(on ? 1 : 0).task { try? await Task.sleep(for: .seconds(4)); withAnimation(.easeOut(duration: 0.8)) { on = false } }.allowsHitTesting(false)
        }
    }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let player = Player(), beat = Beat(), space = LockSpace()
    var item: NSStatusItem!, lockWins: [Overlay] = [], deskWins: [Overlay] = []
    var locked = false, preview = false, awake = IOPMAssertionID(0), pausedAt: Double?, timer: Timer?
    let d = UserDefaults.standard

    func applicationDidFinishLaunching(_ n: Notification) {
        d.register(defaults: ["style": Style.kinetic.rawValue, "glow": true, "lock": true, "desktop": false, "listen": false, "mode": 1, "offset": 0.0, "mood": true, "ownWorld": true, "behind": false])
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "music.note.tv", accessibilityDescription: "Afterglow")
        let m = NSMenu(); m.delegate = self; item.menu = m
        let c = DistributedNotificationCenter.default()
        c.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = true; self?.preview = false; self?.closeViewer(); self?.update() }
        c.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = false; self?.update() }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.clear(); self?.update() }
        BlockWorld.hold = d.bool(forKey: "behind") ? 1 : 0
        Pinch.shared.act = { [weak self] closer in guard let self, self.watching else { return }; self.view(!closer) }
        // Follow Spotify: wake when it opens, go fully idle (no icon, no listening) when it closes.
        hotKeys()
        // macOS sometimes skips a launch announcement, so the real state is also checked every 2 seconds.
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.sync() }
        }
        let w = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.sync() }
        w.tolerance = 0.5
        sync()
    }

    var awakeNow: Bool?
    func sync() {
        let on = NSRunningApplication.runningApplications(withBundleIdentifier: d.string(forKey: "watch") ?? "com.spotify.client").contains { !$0.isTerminated }
        if on != awakeNow { awakeNow = on; follow(on) }
    }

    func follow(_ on: Bool) {
        NSLog("Afterglow %@", on ? "awake" : "idle")
        item.isVisible = on
        timer?.invalidate(); timer = nil
        if on {
            DispatchQueue.global(qos: .utility).async { _ = BlockWorld.warm }; RealWorld.wake()
        player.start(); if d.bool(forKey: "listen") { beat.start() }
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.update() }
        } else {
            preview = false; if viewer != nil { closeViewer() }; player.stop(); beat.stop(); update(); Pinch.shared.run(false)
        }
    }
    func applicationWillTerminate(_ n: Notification) { clear(); beat.stop() }

    /// From behind, or through his eyes.
    func view(_ behind: Bool) { BlockWorld.hold = behind ? 1 : 0; d.set(behind, forKey: "behind") }
    @objc func turnView() { view(!d.bool(forKey: "behind")) }
    /// Pinching in some other app must not change anything here: it counts on the lock screen, in the full-screen view and on the bare desktop.
    var watching: Bool {
        if locked || preview || viewer != nil { return true }; guard !deskWins.isEmpty else { return false }
        let n = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
        guard n > 0, let w = (CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(n)) as? [[String: Any]])?.first else { return true }
        return (w[kCGWindowLayer as String] as? Int ?? 0) < 0
    }

    func clear() { (lockWins + deskWins).forEach { $0.close() }; lockWins = []; deskWins = [] }

    func update() {
        // A short pause (or the gap between songs) keeps the scene up; a real pause returns the normal screen.
        let now = ProcessInfo.processInfo.systemUptime
        if player.playing { pausedAt = nil } else if pausedAt == nil { pausedAt = now }
        let active = player.track != nil && (player.playing || now - (pausedAt ?? now) < 4)
        let wantLock = active && ((locked && d.bool(forKey: "lock")) || preview), wantDesk = active && !locked && d.bool(forKey: "desktop")
        if wantLock && lockWins.isEmpty, let space {
            lockWins = NSScreen.screens.map { s in
                let w = Overlay(s, Live(player: player, beat: beat, locked: true))
                w.orderFrontRegardless(); space.put(w); return w
            }
        } else if !wantLock && !lockWins.isEmpty { lockWins.forEach { $0.close() }; lockWins = [] }
        if wantDesk && deskWins.isEmpty {
            deskWins = NSScreen.screens.map { s in
                let w = Overlay(s, Live(player: player, beat: beat, locked: false))
                w.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) + 1); w.orderFrontRegardless(); return w
            }
        } else if !wantDesk && !deskWins.isEmpty { deskWins.forEach { $0.close() }; deskWins = [] }
        Pinch.shared.run(d.integer(forKey: "mode") == 2 && (!lockWins.isEmpty || !deskWins.isEmpty || viewer != nil))
        if wantLock && awake == 0 {
            IOPMAssertionCreateWithName(kIOPMAssertPreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Showing lyrics" as CFString, &awake)
        } else if !wantLock && awake != 0 { IOPMAssertionRelease(awake); awake = 0 }
    }

    var viewer: Viewer?
    @objc func openViewer() {
        guard viewer == nil else { return closeViewer() }
        let mouse = NSEvent.mouseLocation, scr = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main!
        let v = Viewer(scr, Live(player: player, beat: beat, locked: false)); v.onClose = { [weak self] in self?.closeViewer() }
        viewer = v; v.makeKeyAndOrderFront(nil); escape(true); NSCursor.setHiddenUntilMouseMoves(true)
    }
    func closeViewer() { escape(false); viewer?.close(); viewer = nil }
    /// While the full-screen view is open, Esc closes it even if another app has the keyboard. Given back as soon as it closes.
    private var escKey: EventHotKeyRef?
    func escape(_ on: Bool) {
        if let k = escKey { UnregisterEventHotKey(k); escKey = nil }
        if on { RegisterEventHotKey(UInt32(kVK_Escape), 0, EventHotKeyID(signature: 0x4146_4757, id: 4), GetApplicationEventTarget(), 0, &escKey) }
    }
    var escapeReady: Bool { escKey != nil }

    // Control-Option-1 / 2 / 0 work from any app, without needing keyboard access.
    func hotKeys() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, e, me in
            var id = EventHotKeyID(); GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let a = Unmanaged<App>.fromOpaque(me!).takeUnretainedValue()
            if id.id == 4 { a.closeViewer() } else if id.id == 3 { a.openViewer() } else { a.d.set(Int(id.id), forKey: "mode") }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
        for (n, k) in [(1, kVK_ANSI_1), (2, kVK_ANSI_2), (3, kVK_ANSI_0)] {
            var r: EventHotKeyRef?; let s = RegisterEventHotKey(UInt32(k), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x4146_4757, id: UInt32(n)), GetApplicationEventTarget(), 0, &r)
            if s != noErr { NSLog("Afterglow shortcut %d unavailable (%d)", n, s) }
        }
    }
    @objc func setMode(_ i: NSMenuItem) { d.set(Int(i.representedObject as! String)!, forKey: "mode") }

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        m.addItem(withTitle: space == nil ? "Lock screen drawing isn't available on this macOS" : player.status, action: nil, keyEquivalent: "")
        m.addItem(.separator())
        add(m, "1  Glowing lyrics  (⌃⌥1)", #selector(setMode), d.integer(forKey: "mode") == 1, "1")
        add(m, "2  Block world  (⌃⌥2)", #selector(setMode), d.integer(forKey: "mode") == 2, "2")
        add(m, "Open full screen  (⌃⌥0)", #selector(openViewer), viewer != nil, "")
        m.addItem(.separator())
        for s in Style.allCases { add(m, s.rawValue, #selector(pick), d.string(forKey: "style") == s.rawValue, s.rawValue) }
        m.addItem(.separator())
        if !player.lines.isEmpty { m.addItem(withTitle: "This song feels \(Mood(player.lines).name)", action: nil, keyEquivalent: "") }
        add(m, "Block world follows the mood (from the next song)", #selector(toggle), d.bool(forKey: "mood"), "mood")
        add(m, "See him from behind  (pinch on the trackpad)", #selector(turnView), d.bool(forKey: "behind"), "")
        add(m, RealWorld.shared == nil ? "Walk through real Minecraft worlds (none found yet)" : "Walk through real Minecraft worlds", #selector(toggle), d.bool(forKey: "ownWorld"), "ownWorld")
        add(m, "Glowing border", #selector(toggle), d.bool(forKey: "glow"), "glow")
        add(m, "Border follows the beat (listens to Mac audio)", #selector(listen), d.bool(forKey: "listen"), "")
        add(m, "Show on lock screen", #selector(toggle), d.bool(forKey: "lock"), "lock")
        add(m, "Use as live wallpaper", #selector(toggle), d.bool(forKey: "desktop"), "desktop")
        m.addItem(.separator())
        add(m, "Preview for 10 seconds", #selector(show), false, "")
        add(m, "Show the boat ride (15 seconds)", #selector(boat), false, "")
        add(m, "Show the lyric portal (15 seconds)", #selector(lyricPortal), false, "")
        add(m, "Show a sad song (15 seconds)", #selector(sadSong), false, "")
        add(m, "Show a happy song (15 seconds)", #selector(happySong), false, "")
        add(m, "Show an angry song (15 seconds)", #selector(angrySong), false, "")
        add(m, "Show a calm song (15 seconds)", #selector(calmSong), false, "")
        add(m, "Show a real world (15 seconds)", #selector(ownWorld), false, "")
        add(m, "Show a real sea by boat (15 seconds)", #selector(ownSea), false, "")
        add(m, "Show the real Nether (15 seconds)", #selector(ownNether), false, "")
        add(m, "Show the stronghold and the dragon ride (40 seconds)", #selector(ownBelow), false, "")
        add(m, "Show the real End (15 seconds)", #selector(ownEnd), false, "")
        add(m, "Lyrics earlier", #selector(shift), false, "0.1")
        add(m, String(format: "Lyrics later (now %+.1f s)", d.double(forKey: "offset")), #selector(shift), false, "-0.1")
        m.addItem(.separator())
        m.addItem(withTitle: "Made by RoboKids007", action: nil, keyEquivalent: "")
        m.addItem(withTitle: "Quit Afterglow", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }
    func add(_ m: NSMenu, _ t: String, _ a: Selector, _ on: Bool, _ v: String) {
        let i = m.addItem(withTitle: t, action: a, keyEquivalent: ""); i.target = self; i.state = on ? .on : .off; i.representedObject = v
    }
    @objc func boat() { tour("--boat") }
    @objc func angrySong() { tour("--angry") }
    @objc func calmSong() { tour("--calm") }
    @objc func ownWorld() { tour("--world") }
    @objc func ownNether() { tour("--nether") }
    @objc func ownBelow() { tour("--below") }
    @objc func ownEnd() { tour("--end") }
    @objc func ownSea() { tour("--sea") }
    @objc func sadSong() { tour("--sad") }
    @objc func happySong() { tour("--happy") }
    @objc func lyricPortal() { tour("--portal") }
    func tour(_ which: String) { let p = Process(); p.executableURL = Bundle.main.executableURL; p.arguments = ["--demo", "-mode", "2", which]; try? p.run() }
    @objc func pick(_ i: NSMenuItem) { d.set(i.representedObject, forKey: "style") }
    @objc func toggle(_ i: NSMenuItem) { let k = i.representedObject as! String; d.set(!d.bool(forKey: k), forKey: k); update() }
    @objc func listen() { let on = !d.bool(forKey: "listen"); d.set(on, forKey: "listen"); if on { beat.start() } else { beat.stop() } }
    @objc func shift(_ i: NSMenuItem) { d.set(d.double(forKey: "offset") + Double(i.representedObject as! String)!, forKey: "offset") }
    @objc func show() { preview = true; update(); DispatchQueue.main.asyncAfter(deadline: .now() + 10) { self.preview = false; self.update() } }
}

let args = CommandLine.arguments
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
if args.contains("--check") { MainActor.assumeIsolated { runChecks(args) } } else if args.contains("--demo") {
    // Five seconds of the real overlay with made-up lyrics.
    let pl = Player(), sp = LockSpace(), b = Beat()
    pl.track = Track(uri: "demo", title: "Demo", artist: "Nobody", album: "", duration: 60, art: "")   // preset, so nothing is looked up
    pl.apply(["playing", "demo", "Demo", "Nobody", "", "60000", "0", ""].joined(separator: "\u{1f}"), ProcessInfo.processInfo.systemUptime, nil)
    if feelTour { Mood.fixed = moodTour; Mood.fixedAnger = hotTour ? 1 : 0; Mood.fixedCalm = calmTour ? 1 : 0; BlockWorld.quickNight = true }
    if belowTour { RealWorld.wake(wait: true); BlockWorld.route = BlockWorld.below }
    if worldTour != nil { RealWorld.wake(wait: true); BlockWorld.trueOnly = true }
    if portalTour { Breaking.force = .portal }
    pl.lines = LRC.parse(belowTour ? "[00:01.00]Mind the floor\n[00:07.50]Down in the stronghold\n[00:11.50]Books on every wall\n[00:15.00]Into the portal\n[00:21.50]Hold on tight\n[00:25.50]Riding the dragon\n[00:30.00]High above the End\n[00:36.50]Back on solid ground\n[00:42.00]end" : worldTour != nil ? "[00:01.00]This is your own world\n[00:04.50]Every hill and every tree\n[00:08.00]A new place every time\n[00:11.50]Keep on walking\n[00:15.00]end" : hotTour ? "[00:01.00]Get out of my way\n[00:04.00]I will not back down\n[00:07.50]Break every wall\n[00:11.00]Louder than thunder\n[00:14.50]end" : calmTour ? "[00:01.50]Slowly the sun goes down\n[00:05.50]The river is quiet\n[00:09.00]Stars come out for us\n[00:12.50]Stay a while\n[00:15.50]end" : moodTour < 0 ? "[00:01.00]The rain came down\n[00:04.50]And I walked home alone\n[00:08.00]Nobody at the door\n[00:11.50]Only the sound of water\n[00:15.00]end" : moodTour > 0 ? "[00:01.00]Sun is out today\n[00:04.00]Everybody dance\n[00:07.50]Jump up and shout\n[00:11.00]What a lovely morning\n[00:14.50]end" : portalTour ? "[00:01.00]Watch the portal on the side\n[00:04.50]It follows every letter\n[00:08.00]And swallows them all\n[00:11.50]Gone\n[00:14.00]end" : boatTour ? "[00:01.50]Row row down the river\n[00:05.00]First through his own eyes\n[00:08.50]And now from behind\n[00:12.00]Hands on both the oars\n[00:15.50]end" : "[00:00.30]Neon rain on the window tonight\n[00:02.50]You keep the lights on for me\n[00:05.00]end")
    let w = Overlay(NSScreen.main!, Live(player: pl, beat: b, locked: !args.contains("-mode"))); w.orderFrontRegardless(); sp?.put(w)
    DispatchQueue.main.asyncAfter(deadline: .now() + (belowTour ? 42 : boatTour || portalTour || feelTour || worldTour != nil ? 15 : 5)) { exit(0) }
    app.run()
} else {
    let delegate = App(); app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
