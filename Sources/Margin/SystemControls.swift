import AudioToolbox
import CoreAudio
import CoreGraphics
import Foundation

/// Changes volume and brightness directly through CoreAudio and DisplayServices.
/// Unlike synthetic media keys, this needs no Accessibility permission and can't be silently dropped.
enum SystemControls {
    // MARK: - Volume

    private static func defaultOutputDevice() -> AudioDeviceID? {
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let err = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return err == noErr && id != 0 ? id : nil
    }

    private static let volumeAddr = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    private static let muteAddr = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    /// Current output volume 0...1, or nil if the output device has no software volume (e.g. some HDMI).
    static func volume() -> Float? {
        guard let dev = defaultOutputDevice() else { return nil }
        var addr = volumeAddr
        guard AudioObjectHasProperty(dev, &addr) else { return nil }
        var v = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &v) == noErr ? v : nil
    }

    static func isMuted() -> Bool {
        guard let dev = defaultOutputDevice() else { return false }
        var addr = muteAddr
        guard AudioObjectHasProperty(dev, &addr) else { return false }
        var m = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &m) == noErr && m != 0
    }

    private static func setMuted(_ muted: Bool, _ dev: AudioDeviceID) {
        var addr = muteAddr
        guard AudioObjectHasProperty(dev, &addr) else { return }
        var m = UInt32(muted ? 1 : 0)
        AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &m)
    }

    /// Sets volume 0...1. Returns false if the device doesn't allow it.
    @discardableResult
    static func setVolume(_ value: Float) -> Bool {
        guard let dev = defaultOutputDevice() else { return false }
        var addr = volumeAddr
        var settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(dev, &addr),
              AudioObjectIsPropertySettable(dev, &addr, &settable) == noErr, settable.boolValue
        else { return false }
        var v = Float32(min(max(value, 0), 1))
        let ok = AudioObjectSetPropertyData(dev, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &v) == noErr
        if ok { setMuted(v == 0, dev) } // turning up unmutes, sliding to zero mutes, like the keys
        return ok
    }

    // MARK: - Brightness (built-in display)

    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let displayServices: (get: GetFn, set: SetFn)? = {
        let path = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"
        guard let h = dlopen(path, RTLD_NOW),
              let g = dlsym(h, "DisplayServicesGetBrightness"),
              let s = dlsym(h, "DisplayServicesSetBrightness")
        else { return nil }
        return (unsafeBitCast(g, to: GetFn.self), unsafeBitCast(s, to: SetFn.self))
    }()

    private static func builtInDisplay() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count = UInt32(0)
        guard CGGetOnlineDisplayList(16, &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    /// Built-in display brightness 0...1, or nil if there isn't one (lid closed, desktop Mac).
    static func brightness() -> Float? {
        guard let ds = displayServices, let d = builtInDisplay() else { return nil }
        var b = Float(0)
        return ds.get(d, &b) == 0 ? b : nil
    }

    @discardableResult
    static func setBrightness(_ value: Float) -> Bool {
        guard let ds = displayServices, let d = builtInDisplay() else { return false }
        return ds.set(d, min(max(value, 0), 1)) == 0
    }
}
