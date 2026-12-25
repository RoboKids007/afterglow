import AppKit

/// Two fingers on the trackpad: spreading them goes into his eyes, bringing them together goes behind him.
/// Read straight from the trackpad, because pinches never reach a wallpaper or anything on the lock screen.
/// Only the distance between two fingers is looked at; nothing is kept.
final class Pinch {
    static let shared = Pinch()
    /// Called on the main thread; true = fingers apart (zoom in).
    var act: ((Bool) -> Void)?
    private(set) var devices = 0
    private var base: Double?, list: CFArray?, running = false
    private typealias Frame = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32) -> Int32
    private typealias Make = @convention(c) () -> Unmanaged<CFArray>?
    private typealias Hook = @convention(c) (UnsafeMutableRawPointer, Frame) -> Void
    private typealias Start = @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
    private typealias Stop = @convention(c) (UnsafeMutableRawPointer) -> Int32
    private static let lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LAZY)
    private static func find<T>(_ n: String, _ t: T.Type) -> T? { lib.flatMap { dlsym($0, n) }.map { unsafeBitCast($0, to: t) } }
    private static let frame: Frame = { _, data, n, _, _ in
        var p: [SIMD2<Double>] = []
        if let data, n > 0, n < 12 { for i in 0..<Int(n) { let t = data + i * 96; if t.load(fromByteOffset: 20, as: Int32.self) == 4 { p.append([Double(t.load(fromByteOffset: 32, as: Float.self)) * 1.6, Double(t.load(fromByteOffset: 36, as: Float.self))]) } } }
        DispatchQueue.main.async { Pinch.shared.feed(p) }; return 0
    }
    func run(_ on: Bool) {
        guard on != running else { return }; running = on; base = nil
        if on {
            guard let make = Pinch.find("MTDeviceCreateList", Make.self), let hook = Pinch.find("MTRegisterContactFrameCallback", Hook.self), let start = Pinch.find("MTDeviceStart", Start.self) else { return }
            list = make()?.takeRetainedValue(); devices = 0
            each { hook($0, Pinch.frame); if start($0, 0) == 0 { devices += 1 } }
        } else {
            if let hook = Pinch.find("MTUnregisterContactFrameCallback", Hook.self), let stop = Pinch.find("MTDeviceStop", Stop.self) { each { hook($0, Pinch.frame); _ = stop($0) } }
            list = nil
        }
    }
    private func each(_ f: (UnsafeMutableRawPointer) -> Void) { guard let list else { return }; for i in 0..<CFArrayGetCount(list) { if let d = CFArrayGetValueAtIndex(list, i) { f(UnsafeMutableRawPointer(mutating: d)) } } }
    /// The fingers now on the pad. Scrolling keeps their distance, so only a real pinch counts.
    func feed(_ p: [SIMD2<Double>]) {
        guard p.count == 2 else { base = nil; return }
        let v = p[0] - p[1], d = (v.x * v.x + v.y * v.y).squareRoot(); guard let b = base else { base = d; return }
        if abs(d - b) > 0.12, d > b * 1.25 || d < b * 0.8 { base = d; act?(d > b) }
    }
}
