import ApplicationServices
import CoreGraphics
import Foundation
import os

// MARK: - The decision

/// A strip along one Dock edge where the pointer would bring the Dock over. Coordinates are Core
/// Graphics ones (top-left origin), like the events it is compared with.
struct DockTriggerZone: Equatable, Sendable {
    let edge: DockEdge
    let minX: CGFloat
    let maxX: CGFloat
    let minY: CGFloat
    let maxY: CGFloat
    let triggerLine: CGFloat

    func contains(_ point: CGPoint) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }

    func nudgedPoint(from point: CGPoint) -> CGPoint {
        var nudged = point
        switch edge {
        case .bottom:
            nudged.y = triggerLine - 7
        case .left:
            nudged.x = triggerLine + 7
        case .right:
            nudged.x = triggerLine - 7
        }
        return nudged
    }

    /// The strips to block: every free stretch of Dock edge on a display that isn't allowed.
    /// Empty when no allowed display can host the Dock, because then there is nowhere to keep it.
    static func zones(
        for snapshot: DisplaySnapshot,
        allowed: Set<CGDirectDisplayID>,
        edge: DockEdge,
        primaryHeight: CGFloat
    ) -> [DockTriggerZone] {
        let reachability = DisplayLayoutAnalyzer.reachabilityMap(snapshot: snapshot, edge: edge)
        let reachableAllowed = allowed.filter { reachability[$0]?.isReachable == true }
        guard !reachableAllowed.isEmpty else { return [] }

        return snapshot.filtered(for: .ignoreMirroredSecondaries)
            .filter { !reachableAllowed.contains($0.displayID) }
            .flatMap { display in
                (reachability[display.displayID]?.exposedIntervals ?? []).map { interval in
                    zone(for: display.frame, edge: edge, interval: interval, primaryHeight: primaryHeight)
                }
            }
    }

    private static func zone(
        for frame: CGRect,
        edge: DockEdge,
        interval: EdgeInterval,
        primaryHeight: CGFloat
    ) -> DockTriggerZone {
        switch edge {
        case .bottom:
            let cgBottom = primaryHeight - frame.minY
            return DockTriggerZone(
                edge: .bottom,
                minX: interval.start,
                maxX: interval.end,
                minY: cgBottom - 5,
                maxY: cgBottom + 2,
                triggerLine: cgBottom
            )
        case .left:
            return DockTriggerZone(
                edge: .left,
                minX: frame.minX - 2,
                maxX: frame.minX + 5,
                minY: primaryHeight - interval.end,
                maxY: primaryHeight - interval.start,
                triggerLine: frame.minX
            )
        case .right:
            return DockTriggerZone(
                edge: .right,
                minX: frame.maxX - 5,
                maxX: frame.maxX + 2,
                minY: primaryHeight - interval.end,
                maxY: primaryHeight - interval.start,
                triggerLine: frame.maxX
            )
        }
    }
}

/// What the filter works from, and the one decision it makes.
struct PointerRules: Equatable, Sendable {
    var zones: [DockTriggerZone] = []
    var overrideTrigger: OverrideTrigger = .modifier(.option)

    enum Verdict: Equatable, Sendable {
        /// Nowhere near a blocked edge.
        case pass
        /// At a blocked edge, with the override key held: the user wants the Dock to move.
        case override
        /// At a blocked edge: put the pointer here instead.
        case move(CGPoint)
    }

    /// Nearly every event is nowhere near a blocked edge. Only inside a zone is it worth asking
    /// whether the override is held, which for a custom key means a look at the keyboard state.
    func verdict(at location: CGPoint, isOverrideHeld: (OverrideTrigger) -> Bool) -> Verdict {
        guard let zone = zones.first(where: { $0.contains(location) }) else { return .pass }
        return isOverrideHeld(overrideTrigger) ? .override : .move(zone.nudgedPoint(from: location))
    }
}

/// The part the main thread and the filter's thread share.
final class PointerFilterState: Sendable {
    private struct Contents {
        var rules = PointerRules()
        var lastOverrideUptime: TimeInterval?
    }

    private let contents = OSAllocatedUnfairLock(initialState: Contents())

    var rules: PointerRules {
        get { contents.withLock { $0.rules } }
        set { contents.withLock { $0.rules = newValue } }
    }

    /// System uptime of the last event the override key let through a blocked zone.
    var lastOverrideUptime: TimeInterval? {
        contents.withLock { $0.lastOverrideUptime }
    }

    func noteOverride(at uptime: TimeInterval) {
        contents.withLock { $0.lastOverrideUptime = uptime }
    }
}

// MARK: - The event tap

/// The event tap that keeps the pointer off blocked Dock edges, on a thread of its own.
///
/// macOS holds back every pointer event until the tap has answered. Answered on the main thread,
/// the pointer of the whole Mac would wait for whatever DockPin's interface is doing. Here it
/// waits for nothing but this file.
///
/// One filter is one tap: started once, stopped once, then thrown away.
final class PointerFilter: @unchecked Sendable {
    /// Everything the filter asks of macOS, so it can be tested without touching the real pointer.
    struct System: Sendable {
        var createTap: @Sendable (CGEventMask, CGEventTapCallBack, UnsafeMutableRawPointer) -> CFMachPort?
        var setTapEnabled: @Sendable (CFMachPort, Bool) -> Void
        var isTapEnabled: @Sendable (CFMachPort) -> Bool
        var isProcessTrusted: @Sendable () -> Bool

        static let live = System(
            createTap: { mask, callback, context in
                CGEvent.tapCreate(
                    tap: .cgSessionEventTap,
                    place: .headInsertEventTap,
                    options: .defaultTap,
                    eventsOfInterest: mask,
                    callback: callback,
                    userInfo: context
                )
            },
            setTapEnabled: { CGEvent.tapEnable(tap: $0, enable: $1) },
            isTapEnabled: { CGEvent.tapIsEnabled(tap: $0) },
            isProcessTrusted: { AXIsProcessTrusted() }
        )
    }

    private struct Lifecycle {
        // Core Foundation run loops may be stopped and woken from any thread.
        nonisolated(unsafe) var runLoop: CFRunLoop?
        var isStopped = false
    }

    private let state: PointerFilterState
    private let system: System
    private let healthCheckInterval: TimeInterval
    /// Called on the filter's thread, after the tap is off, when Accessibility access went away.
    private let onAccessibilityLost: @Sendable (PointerFilter) -> Void
    private let lifecycle = OSAllocatedUnfairLock(initialState: Lifecycle())
    /// Set in `start`, before the thread that reads it exists, and never changed.
    private var tap: CFMachPort?

    init(
        state: PointerFilterState,
        system: System = .live,
        healthCheckInterval: TimeInterval = 0.5,
        onAccessibilityLost: @escaping @Sendable (PointerFilter) -> Void
    ) {
        self.state = state
        self.system = system
        self.healthCheckInterval = healthCheckInterval
        self.onAccessibilityLost = onAccessibilityLost
    }

    /// Returns false when macOS won't give us a tap.
    func start() -> Bool {
        let mask: CGEventMask =
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.rightMouseDragged.rawValue) |
            (1 << CGEventType.otherMouseDragged.rawValue)

        // Unretained is safe: the callback only ever runs on the thread below, which keeps the
        // filter alive until its run loop has ended.
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = system.createTap(mask, pointerFilterCallback, context) else { return false }
        // A new tap is on already. Off until its thread is there to answer.
        system.setTapEnabled(tap, false)
        self.tap = tap

        let thread = Thread { self.run(tap) }
        thread.name = "DockPin pointer filter"
        thread.qualityOfService = .userInteractive
        thread.start()
        return true
    }

    /// Turns the tap off before returning; its thread ends shortly after. Safe on any thread.
    func stop() {
        let runLoop = lifecycle.withLock { lifecycle -> CFRunLoop? in
            lifecycle.isStopped = true
            return lifecycle.runLoop
        }
        if let tap { system.setTapEnabled(tap, false) }
        guard let runLoop else { return }
        // As a block, so it also ends a run loop that is only just about to start.
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) { CFRunLoopStop(CFRunLoopGetCurrent()) }
        CFRunLoopWakeUp(runLoop)
    }

    private var isStopped: Bool {
        lifecycle.withLock { $0.isStopped }
    }

    /// Turns the tap on, unless the filter has been stopped. `stop` can arrive from the main thread
    /// at any point here. It raises its flag first and turns the tap off second, so looking at the
    /// flag after turning the tap on leaves it off whichever comes first.
    private func turnOn(_ tap: CFMachPort) {
        guard !isStopped else { return }
        system.setTapEnabled(tap, true)
        if isStopped { system.setTapEnabled(tap, false) }
    }

    private func run(_ tap: CFMachPort) {
        let runLoop = CFRunLoopGetCurrent()
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        let shouldRun = lifecycle.withLock { lifecycle -> Bool in
            guard !lifecycle.isStopped else { return false }
            lifecycle.runLoop = runLoop
            return true
        }

        if shouldRun, let source {
            CFRunLoopAddSource(runLoop, source, .commonModes)
            let timer = Timer(timeInterval: healthCheckInterval, repeats: true) { [unowned self] _ in
                autoreleasepool { self.checkHealth(of: tap) }
            }
            timer.tolerance = healthCheckInterval / 5
            RunLoop.current.add(timer, forMode: .common)

            turnOn(tap)
            CFRunLoopRun()

            timer.invalidate()
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
        }
        system.setTapEnabled(tap, false)
        CFMachPortInvalidate(tap)
    }

    private func checkHealth(of tap: CFMachPort) {
        guard !isStopped else { return }

        // An active tap held by a process that has lost Accessibility access can stall mouse
        // input for the whole session, so this is checked before anything else, and here, where
        // a busy main thread can't hold it up.
        guard system.isProcessTrusted() else {
            stop()
            onAccessibilityLost(self)
            return
        }

        // macOS can switch a tap off (after a timeout, across sleep) without the callback
        // hearing about it; without this DockPin would silently stop blocking.
        if !system.isTapEnabled(tap) {
            turnOn(tap)
        }
    }

    // MARK: - Events

    /// Moves the event off a blocked edge, or leaves it as it is.
    func handle(_ event: CGEvent, type: CGEventType) {
        guard !isStopped else { return }

        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // macOS switched the tap off; turn it back on, but never re-arm a filter we're no
            // longer allowed to run. In that case the tap stays off and the next health check
            // (at most about half a second away) tears it down, outside its own callback.
            if system.isProcessTrusted(), let tap {
                turnOn(tap)
            }
            return
        }

        switch state.rules.verdict(at: event.location, isOverrideHeld: { $0.isActive(for: event) }) {
        case .pass:
            break
        case .override:
            state.noteOverride(at: ProcessInfo.processInfo.systemUptime)
        case .move(let point):
            event.location = point
        }
    }
}

// MARK: - C callback (no captures)

private func pointerFilterCallback(
    _ proxy: CGEventTapProxy,
    _ type: CGEventType,
    _ event: CGEvent,
    _ context: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let context {
        // A secondary thread's run loop doesn't empty the autorelease pool between events.
        autoreleasepool {
            Unmanaged<PointerFilter>.fromOpaque(context).takeUnretainedValue().handle(event, type: type)
        }
    }
    return Unmanaged.passUnretained(event)
}
