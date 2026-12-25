import CoreAudio
import Foundation

/// Listens to the Mac's own output (not the microphone) and keeps only two loudness numbers. Nothing is stored.
final class Beat {
    private var tap = AudioObjectID(0), dev = AudioObjectID(0), proc: AudioDeviceIOProcID?
    private var lp: Float = 0, peakB: Float = 0.01, peakL: Float = 0.01, coef: Float = 0.02
    private var bass: Float = 0, loud: Float = 0, heardAt = 0.0
    private(set) var error: String?
    private let q = DispatchQueue(label: "beat")

    /// Values 0...1. Falls back to a soft pulse if listening is off or not allowed.
    func levels(_ t: Double) -> (bass: Double, loud: Double) {
        if ProcessInfo.processInfo.systemUptime - heardAt < 2 { return (Double(bass), Double(loud)) }
        let b = pow(max(0, sin(t * .pi * 1.8)), 6)
        return (b * 0.25, 0.35 + 0.15 * sin(t * 1.3))
    }

    func start() {
        guard proc == nil else { return }
        let d = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        d.isPrivate = true; d.muteBehavior = .unmuted
        guard check(AudioHardwareCreateProcessTap(d, &tap), "tap") else { return stop() }
        let agg: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Afterglow", kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: d.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]]]
        guard check(AudioHardwareCreateAggregateDevice(agg as CFDictionary, &dev), "device") else { return stop() }
        var fmt = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        AudioObjectGetPropertyData(tap, &addr, 0, nil, &size, &fmt)
        coef = 1 - exp(-2 * .pi * 140 / Float(fmt.mSampleRate > 0 ? fmt.mSampleRate : 48000))
        guard check(AudioDeviceCreateIOProcIDWithBlock(&proc, dev, q, { [weak self] _, input, _, _, _ in self?.feed(input) }), "reader"),
              check(AudioDeviceStart(dev, proc), "start") else { return stop() }
    }

    func stop() {
        if let p = proc { AudioDeviceStop(dev, p); AudioDeviceDestroyIOProcID(dev, p) }
        if dev != 0 { AudioHardwareDestroyAggregateDevice(dev) }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        proc = nil; dev = 0; tap = 0
    }

    private func check(_ s: OSStatus, _ what: String) -> Bool {
        if s != noErr { error = "\(what) \(s)"; NSLog("Afterglow audio: %@ failed (%d)", what, s) }
        return s == noErr
    }

    private func feed(_ list: UnsafePointer<AudioBufferList>) {
        let bufs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: list))
        guard let b = bufs.first, let p = b.mData?.assumingMemoryBound(to: Float.self) else { return }
        let ch = max(1, Int(b.mNumberChannels)), n = Int(b.mDataByteSize) / 4 / ch
        guard n > 0 else { return }
        var eb: Float = 0, el: Float = 0
        for i in 0..<n { let x = p[i * ch]; lp += coef * (x - lp); eb += lp * lp; el += x * x }
        let rb = sqrt(eb / Float(n)), rl = sqrt(el / Float(n))
        guard rl > 0.0002 else { bass *= 0.9; loud *= 0.9; return }
        heardAt = ProcessInfo.processInfo.systemUptime
        peakB = max(rb, peakB * 0.9995, 0.002); peakL = max(rl, peakL * 0.9995, 0.002)
        let nb = pow(rb / peakB, 1.6), nl = rl / peakL
        bass += (nb - bass) * (nb > bass ? 0.7 : 0.12)       // jump up on a hit, ease back down
        loud += (nl - loud) * 0.15
    }
}

