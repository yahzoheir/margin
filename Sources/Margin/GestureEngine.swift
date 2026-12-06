import AppKit
import Carbon.HIToolbox

enum Zone: Equatable {
    case brightness, volume, timeline, cornerLeft, cornerRight
}

/// Decides when a click on the trackpad is really an edge gesture, and drives it.
///
/// Rules:
///  - a gesture needs exactly one finger, which must have *landed* inside a zone
///  - it only begins on a physical click (mouse down), never on a hover or scroll
///  - the click, drags and release are swallowed so apps never see them
///  - sliding out of the strip ends the gesture
@MainActor
final class GestureEngine {
    static let shared = GestureEngine()

    var config = MarginConfig() {
        didSet { TouchTracker.shared.wantsFrames = idleWantsFrames || slide != nil }
    }

    /// In swipe mode every touch frame is needed, even when nothing is happening yet.
    private var idleWantsFrames: Bool { config.enabled && config.swipeMode }

    private struct Slide {
        let zone: Zone
        let fingerID: Int32
        let anchor: CGPoint
        let onLeftSide: Bool
        var emitted = 0
        var maxLag: Double = 0   // worst touch-frame → action delay seen, in seconds
    }

    private var slide: Slide?

    // Swipe mode: the finger currently being watched, and where the pointer was when it landed.
    private var swipeFinger: Int32?
    private var swipeCursor: CGPoint?
    private var rejectedFinger: Int32?
    private var cornerDown: Zone?
    private(set) var isSwallowing = false

    private var pendingCorner: Zone?
    private var cornerClicks = 0
    private var cornerTimer: Timer?

    // MARK: - Zones

    func zone(for p: CGPoint) -> Zone? {
        let e = CGFloat(config.edgeWidth)
        let c = CGFloat(config.cornerSize)
        let b = CGFloat(config.bottomHeight)

        if p.y > 1 - c {
            if p.x < c, !config.corners.topLeft.isEmpty { return .cornerLeft }
            if p.x > 1 - c, !config.corners.topRight.isEmpty { return .cornerRight }
        }
        // Bottom corners belong to the timeline strip.
        if p.y < b { return .timeline }
        if p.x < e { return config.swapSides ? .volume : .brightness }
        if p.x > 1 - e { return config.swapSides ? .brightness : .volume }
        return nil
    }

    private func stillInside(_ p: CGPoint, _ s: Slide) -> Bool {
        let slack: CGFloat = 1.6 // a little forgiveness so a wobble doesn't cancel
        switch s.zone {
        case .timeline:
            return p.y < CGFloat(config.bottomHeight) * slack
        default:
            let e = CGFloat(config.edgeWidth) * slack
            return s.onLeftSide ? p.x < e : p.x > 1 - e
        }
    }

    // MARK: - Mouse events (from EventTap). Return true to swallow.

    func mouseDown() -> Bool {
        // A mouse-up can be lost if macOS disabled the tap mid-gesture. Don't stay stuck swallowing drags.
        if isSwallowing {
            log.notice("missed mouse-up, resetting stale gesture")
            reset()
        }
        guard config.enabled else { return false }
        // A click while a no-click swipe is running belongs to the swipe.
        if slide != nil {
            isSwallowing = true
            return true
        }
        let touches = TouchTracker.shared.snapshot()
        // A finger that clicked is a click, never a no-click swipe afterwards.
        for t in touches { rejectedFinger = t.id }
        swipeFinger = nil
        guard touches.count == 1,
              let t = touches.first,
              let z = zone(for: t.start),
              zone(for: t.current) == z
        else { return false }

        isSwallowing = true
        switch z {
        case .cornerLeft, .cornerRight:
            cornerDown = z
        case .brightness, .volume, .timeline:
            slide = Slide(zone: z, fingerID: t.id, anchor: t.current, onLeftSide: t.current.x < 0.5)
            TouchTracker.shared.wantsFrames = true
            _ = CGAssociateMouseAndMouseCursorPosition(0) // freeze the pointer
            if z == .timeline { HUD.shared.show(scrubLabel(0)) }
        }
        return true
    }

    func mouseUp() -> Bool {
        guard isSwallowing else { return false }
        isSwallowing = false
        if slide != nil { endSlide(cancelled: false) }
        if let corner = cornerDown {
            cornerDown = nil
            registerCornerClick(corner)
        }
        return true
    }

    /// Stop whatever is going on (used when disabling or quitting).
    func reset() {
        if slide != nil { endSlide(cancelled: true) }
        swipeFinger = nil
        swipeCursor = nil
        rejectedFinger = nil
        cornerDown = nil
        isSwallowing = false
        _ = CGAssociateMouseAndMouseCursorPosition(1)
    }

    // MARK: - Sliding

    /// Called for every touch frame while a slide is active.
    func update() {
        guard var s = slide else {
            if config.enabled && config.swipeMode && !isSwallowing { watchForSwipe() }
            return
        }
        guard let t = TouchTracker.shared.snapshot().first(where: { $0.id == s.fingerID }) else {
            endSlide(cancelled: false) // finger lifted
            return
        }
        guard stillInside(t.current, s) else {
            endSlide(cancelled: true)
            return
        }
        s.maxLag = max(s.maxLag, CACurrentMediaTime() - TouchTracker.shared.lastFrameTime)
        slide = s

        let delta: CGFloat
        let step: CGFloat
        if s.zone == .timeline {
            delta = t.current.x - s.anchor.x
            step = CGFloat(config.scrubStepDistance)
        } else {
            delta = t.current.y - s.anchor.y
            step = CGFloat(config.stepDistance)
        }

        // Smooth mode: quarter steps (like Shift+Option+volume key) every quarter of the travel,
        // so the level follows the finger 4× more often at the same overall speed.
        let smooth = config.smoothSteps && s.zone != .timeline
        let unit = smooth ? step / 4 : step
        let target = Int(delta / unit) // truncates toward zero
        let previous = s.emitted
        let diff = target - previous
        guard diff != 0 else { return }

        s.emitted = target
        slide = s
        apply(s.zone, steps: diff, total: target, quarterSteps: smooth)
        // One tick per whole step, so quarter steps don't turn into a buzz.
        if !smooth || target / 4 != previous / 4 {
            Haptics.tick(config.effectiveHaptics)
        }
    }

    private func apply(_ zone: Zone, steps: Int, total: Int, quarterSteps: Bool = false) {
        let flags = CGEventSource.flagsState(.combinedSessionState)
        let fine = quarterSteps || (flags.contains(.maskShift) && flags.contains(.maskAlternate))
        switch zone {
        case .volume:
            // With Accessibility, press the real media keys so macOS shows its own volume popup.
            // Without it macOS drops synthetic keys, so set the level directly instead.
            if AXIsProcessTrusted() {
                for _ in 0..<abs(steps) { SystemKeys.press(steps > 0 ? .soundUp : .soundDown, fine: fine) }
            } else if let v = SystemControls.volume() {
                SystemControls.setVolume(stepped(v, steps, fine))
            }
        case .brightness:
            if AXIsProcessTrusted() {
                for _ in 0..<abs(steps) { SystemKeys.press(steps > 0 ? .brightnessUp : .brightnessDown, fine: fine) }
            } else if let b = SystemControls.brightness() {
                SystemControls.setBrightness(stepped(b, steps, fine))
            }
        case .timeline:
            HUD.shared.show(scrubLabel(total))
        case .cornerLeft, .cornerRight:
            break
        }
    }

    /// Same steps as the keyboard keys: 1/16, or 1/64 with Shift+Option.
    private func stepped(_ value: Float, _ steps: Int, _ fine: Bool) -> Float {
        let unit: Float = fine ? 1.0 / 64 : 1.0 / 16
        let target = value + Float(steps) * unit
        return min(max((target * 64).rounded() / 64, 0), 1)
    }

    private func endSlide(cancelled: Bool) {
        guard let s = slide else { return }
        slide = nil
        log.notice("slide ended: \(String(describing: s.zone), privacy: .public), steps \(s.emitted), max lag \(Int(s.maxLag * 1000)) ms")
        TouchTracker.shared.wantsFrames = idleWantsFrames
        _ = CGAssociateMouseAndMouseCursorPosition(1) // pointer comes back where it was
        swipeCursor = nil

        guard s.zone == .timeline else { return }
        if cancelled || s.emitted == 0 {
            HUD.shared.hide()
            return
        }
        // The jump happens on release: one arrow key per step to the frontmost player.
        let code = CGKeyCode(s.emitted > 0 ? kVK_RightArrow : kVK_LeftArrow)
        for _ in 0..<abs(s.emitted) { SystemKeys.key(code) }
        HUD.shared.hide(after: 0.4)
    }

    // MARK: - Swipe mode (no click)

    private func watchForSwipe() {
        let touches = TouchTracker.shared.snapshot()
        guard touches.count == 1, let t = touches.first else {
            // Lifted, or more fingers joined (scrolling, gestures): start over.
            swipeFinger = nil
            swipeCursor = nil
            if touches.isEmpty { rejectedFinger = nil }
            return
        }
        if t.id == rejectedFinger { return }
        if t.id != swipeFinger {
            swipeFinger = t.id
            swipeCursor = CGEvent(source: nil)?.location
        }

        switch SwipeDetector.decide(start: t.start, current: t.current, config: config) {
        case .pending:
            return
        case .reject:
            rejectedFinger = t.id
            swipeFinger = nil
            swipeCursor = nil
        case .activate(let z):
            // Undo the little pointer drift before we knew it was a swipe, then hold it still.
            if let p = swipeCursor { CGWarpMouseCursorPosition(p) }
            _ = CGAssociateMouseAndMouseCursorPosition(0)
            rejectedFinger = t.id // this touch is used up once the swipe ends
            swipeFinger = nil
            slide = Slide(zone: z, fingerID: t.id, anchor: t.start, onLeftSide: t.start.x < 0.5)
            TouchTracker.shared.wantsFrames = true
            log.notice("swipe started: \(String(describing: z), privacy: .public), accessibility: \(AXIsProcessTrusted(), privacy: .public)")
            if z == .timeline { HUD.shared.show(scrubLabel(0)) }
            Haptics.tick(config.effectiveHaptics)
            update() // apply any steps already travelled
        }
    }

    private func scrubLabel(_ steps: Int) -> String {
        if steps == 0 { return "◀︎  scrub  ▶︎" }
        let seconds = Int((Double(abs(steps)) * config.scrubSecondsPerStep).rounded())
        return steps > 0 ? "▶︎▶︎  +\(seconds)s" : "◀︎◀︎  −\(seconds)s"
    }

    // MARK: - Corners

    private func actions(for corner: Zone) -> [String: ActionSpec] {
        corner == .cornerLeft ? config.corners.topLeft : config.corners.topRight
    }

    private func registerCornerClick(_ corner: Zone) {
        if pendingCorner != corner { cornerClicks = 0 }
        pendingCorner = corner
        cornerClicks += 1
        cornerTimer?.invalidate()

        let maxCount = actions(for: corner).keys.compactMap { Int($0) }.max() ?? 1
        if cornerClicks >= maxCount {
            fireCorner() // nothing more to wait for
        } else {
            cornerTimer = Timer.scheduledTimer(withTimeInterval: 0.32, repeats: false) { _ in
                MainActor.assumeIsolated { GestureEngine.shared.fireCorner() }
            }
        }
    }

    private func fireCorner() {
        cornerTimer?.invalidate()
        cornerTimer = nil
        guard let corner = pendingCorner else { return }
        let count = cornerClicks
        pendingCorner = nil
        cornerClicks = 0
        guard let action = actions(for: corner)[String(count)] else { return }
        Haptics.tick(config.effectiveHaptics)
        ActionRunner.run(action)
    }
}
