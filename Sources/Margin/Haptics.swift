import AppKit

/// How strong each haptic tick feels.
enum HapticStrength: String, CaseIterable, Codable {
    case off, light, medium, strong

    /// Actuation waveforms in the trackpad's haptic engine, weakest to strongest.
    var actuationID: Int32? {
        switch self {
        case .off: return nil
        case .light: return 3
        case .medium: return 4
        case .strong: return 6
        }
    }
}

/// Drives the Force Touch trackpad's haptic engine directly through the private MultitouchSupport
/// actuator API, which offers stronger waveforms than NSHapticFeedbackManager.
/// Falls back to NSHapticFeedbackManager if the private API isn't available.
final class TrackpadActuator: @unchecked Sendable {
    static let shared = TrackpadActuator()

    private typealias CreateFn = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    private typealias OpenFn = @convention(c) (CFTypeRef) -> Int32
    private typealias ActuateFn = @convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32
    private typealias DeviceIDFn = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias DefaultDeviceFn = @convention(c) () -> UnsafeMutableRawPointer?

    private var create: CreateFn?
    private var open: OpenFn?
    private var actuate: ActuateFn?
    private var deviceID: DeviceIDFn?
    private var defaultDevice: DefaultDeviceFn?
    private var actuators: [UInt64: CFTypeRef] = [:]
    private let lock = NSLock()

    private init() {
        let path = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"
        guard let h = dlopen(path, RTLD_NOW),
              let c = dlsym(h, "MTActuatorCreateFromDeviceID"),
              let o = dlsym(h, "MTActuatorOpen"),
              let a = dlsym(h, "MTActuatorActuate"),
              let d = dlsym(h, "MTDeviceGetDeviceID"),
              let def = dlsym(h, "MTDeviceCreateDefault")
        else {
            log.notice("trackpad actuator API unavailable, using NSHapticFeedbackManager")
            return
        }
        create = unsafeBitCast(c, to: CreateFn.self)
        open = unsafeBitCast(o, to: OpenFn.self)
        actuate = unsafeBitCast(a, to: ActuateFn.self)
        deviceID = unsafeBitCast(d, to: DeviceIDFn.self)
        defaultDevice = unsafeBitCast(def, to: DefaultDeviceFn.self)
    }

    private func actuator(for device: UnsafeMutableRawPointer?) -> CFTypeRef? {
        guard let create, let open, let deviceID else { return nil }
        guard let dev = device ?? defaultDevice?() else { return nil }
        var id: UInt64 = 0
        guard deviceID(dev, &id) == 0, id != 0 else { return nil }
        if let cached = actuators[id] { return cached }
        guard let act = create(id)?.takeRetainedValue(), open(act) == 0 else { return nil }
        actuators[id] = act
        return act
    }

    /// Plays one tick on the given trackpad (or the built-in one). Returns false if it couldn't.
    @discardableResult
    func tick(_ strength: HapticStrength, device: UnsafeMutableRawPointer? = nil) -> Bool {
        guard let wave = strength.actuationID else { return true }
        lock.lock(); defer { lock.unlock() }
        guard let actuate, let act = actuator(for: device) else { return false }
        return actuate(act, wave, 0, 0, 0) == 0
    }
}

@MainActor
enum Haptics {
    /// Playing a waveform blocks for ~8 ms, so it runs on its own queue and never delays touch handling.
    private static let queue = DispatchQueue(label: "margin.haptics", qos: .userInteractive)

    static func tick(_ strength: HapticStrength) {
        guard strength != .off else { return }
        let device = TouchTracker.shared.currentDevice
        queue.async {
            if !TrackpadActuator.shared.tick(strength, device: device) {
                DispatchQueue.main.async {
                    let pattern: NSHapticFeedbackManager.FeedbackPattern = strength == .light ? .alignment : .levelChange
                    NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
                }
            }
        }
    }
}
