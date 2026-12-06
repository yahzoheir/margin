import CoreGraphics

/// Decides whether a single finger resting on the very edge of the trackpad is an edge swipe
/// (no click needed). Pure logic, no side effects, so it can be tested on its own.
///
/// Rules:
///  - the finger must *land* in a thin strip at the left, right or bottom edge
///    (top corners stay click-only, so they never fire by accident)
///  - it becomes a swipe once it has travelled `swipeActivateDistance` along the edge,
///    with that movement clearly dominating sideways movement, while still on the edge
///  - if it drifts off the edge (or moves mostly inward) first, it's a normal pointer move
///    and is rejected until the finger lifts
enum SwipeDetector {
    enum Decision: Equatable {
        case pending
        case reject
        case activate(Zone)
    }

    static func decide(start: CGPoint, current: CGPoint, config: MarginConfig) -> Decision {
        let w = CGFloat(config.swipeEdgeWidth)
        let slack: CGFloat = 1.5
        let c = CGFloat(config.cornerSize)

        let onLeft = start.x < w
        let onRight = start.x > 1 - w
        let onBottom = start.y < w

        // Landed in a configured top corner, or nowhere near an edge.
        if start.y > 1 - c {
            if start.x < c, !config.corners.topLeft.isEmpty { return .reject }
            if start.x > 1 - c, !config.corners.topRight.isEmpty { return .reject }
        }
        guard onLeft || onRight || (onBottom && config.swipeScrub) else { return .reject }

        let dx = current.x - start.x
        let dy = current.y - start.y
        let travel = max(abs(dx), abs(dy))
        let activate = CGFloat(config.swipeActivateDistance)

        // Still on the edge it started on?
        let stillLeft = onLeft && current.x < w * slack
        let stillRight = onRight && current.x > 1 - w * slack
        let stillBottom = onBottom && config.swipeScrub && current.y < w * slack

        if !(stillLeft || stillRight || stillBottom) { return .reject }
        guard travel >= activate else { return .pending }

        // Moving along a side edge → volume / brightness.
        if (stillLeft || stillRight), abs(dy) >= 2 * abs(dx) {
            let left = stillLeft
            return .activate(left == !config.swapSides ? .brightness : .volume)
        }
        // Moving along the bottom edge → scrub.
        if stillBottom, abs(dx) >= 2 * abs(dy) {
            return .activate(.timeline)
        }
        return .reject
    }
}
