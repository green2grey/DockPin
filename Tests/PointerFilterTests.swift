import CoreGraphics
import Foundation
import os
import Testing
@testable import DockPin

// Frames are AppKit's: origin at the bottom left of the primary display, y growing upward. Zones
// and events are Core Graphics': origin at its top left, y growing downward.
private let primaryHeight: CGFloat = 1000

private func display(_ id: CGDirectDisplayID, _ frame: CGRect, mirrored: Bool = false) -> DisplayDescriptor {
    DisplayDescriptor(displayID: id, stableID: DisplayStableID(vendorID: 1, modelID: id, serial: id),
                      localizedName: "Display \(id)", frame: frame, isBuiltIn: false, isMirroredSecondary: mirrored)
}

private let primary = display(1, CGRect(x: 0, y: 0, width: 1600, height: 1000))
/// To the right of the primary, and 200 points lower.
private let right = display(2, CGRect(x: 1600, y: -200, width: 1920, height: 1080))

private func zones(_ displays: [DisplayDescriptor], allowed: Set<CGDirectDisplayID>, edge: DockEdge = .bottom) -> [DockTriggerZone] {
    DockTriggerZone.zones(for: DisplaySnapshot(displays: displays), allowed: allowed, edge: edge, primaryHeight: primaryHeight)
}

@Suite struct BlockedEdgeTests {
    @Test func theBottomOfEveryOtherDisplayIsBlocked() throws {
        let blocked = zones([primary, right], allowed: [1])
        let zone = try #require(blocked.first)
        #expect(blocked.count == 1)
        // The lower display's bottom edge is at 1200 from the top of the primary.
        #expect(zone.contains(CGPoint(x: 2000, y: 1199)))
        #expect(!zone.contains(CGPoint(x: 2000, y: 1190)))
        // The allowed display's own edge stays free.
        #expect(!zone.contains(CGPoint(x: 800, y: 999)))
    }

    @Test func aDockOnTheSideBlocksThatSide() throws {
        let left = try #require(zones([primary, right], allowed: [2], edge: .left).first)
        #expect(left.contains(CGPoint(x: 0, y: 500)))
        #expect(!left.contains(CGPoint(x: 20, y: 500)))

        let rightmost = try #require(zones([primary, right], allowed: [1], edge: .right).first)
        #expect(rightmost.contains(CGPoint(x: 3519, y: 600)))
        #expect(!rightmost.contains(CGPoint(x: 3500, y: 600)))
    }

    /// A display above another only has a Dock edge where it hangs over.
    @Test func onlyTheFreePartOfAnEdgeIsBlocked() {
        let above = display(3, CGRect(x: -400, y: 1000, width: 2400, height: 1000))
        let blocked = zones([primary, above], allowed: [1])
        #expect(blocked.map { [$0.minX, $0.maxX] } == [[-400, 0], [1600, 2000]])
        #expect(blocked.allSatisfy { !$0.contains(CGPoint(x: 800, y: -1)) })
    }

    @Test func nothingIsBlockedWithoutAnAllowedDisplayThatCanHostTheDock() {
        #expect(zones([primary, right], allowed: []).isEmpty)
        #expect(zones([primary, right], allowed: [99]).isEmpty)
        // Allowed, but its bottom edge is covered by the display below.
        let covered = display(3, CGRect(x: 0, y: 1000, width: 1600, height: 1000))
        #expect(zones([primary, covered], allowed: [3]).isEmpty)
    }

    @Test func mirroredDisplaysAreLeftOut() {
        let mirrored = display(4, CGRect(x: 0, y: 0, width: 1600, height: 1000), mirrored: true)
        #expect(zones([primary, right, mirrored], allowed: [1]).count == 1)
    }

    /// The point the pointer is put at has to be outside the zone, or it would be moved again
    /// and again, and on the same display.
    @Test(arguments: [DockEdge.bottom, .left, .right])
    func theNewPointIsClearOfTheEdge(edge: DockEdge) throws {
        let allowed: Set<CGDirectDisplayID> = edge == .left ? [2] : [1]
        let zone = try #require(zones([primary, right], allowed: allowed, edge: edge).first)
        let corners = [zone.minX, zone.maxX].flatMap { x in [zone.minY, zone.maxY].map { CGPoint(x: x, y: $0) } }
        for corner in corners {
            let moved = zone.nudgedPoint(from: corner)
            #expect(!zone.contains(moved))
            #expect(abs(moved.x - corner.x) <= 12 && abs(moved.y - corner.y) <= 12)
        }
    }
}

@Suite struct PointerRulesTests {
    private let rules = PointerRules(zones: zones([primary, right], allowed: [1]))
    private let atTheEdge = CGPoint(x: 2000, y: 1199)

    @Test func theKeyboardIsOnlyAskedAtABlockedEdge() {
        var asked = 0
        let verdict = rules.verdict(at: CGPoint(x: 2000, y: 700)) { _ in asked += 1; return true }
        #expect(verdict == .pass)
        #expect(asked == 0)
    }

    @Test func theOverrideKeyLetsThePointerThrough() {
        #expect(rules.verdict(at: atTheEdge) { _ in true } == .override)
        #expect(rules.verdict(at: atTheEdge) { _ in false } == .move(CGPoint(x: 2000, y: 1193)))
    }

    @Test func aModifierIsReadFromTheEvent() throws {
        let event = try #require(CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                                         mouseCursorPosition: atTheEdge, mouseButton: .left))
        event.flags = [.maskAlternate, .maskShift]
        #expect(OverrideTrigger.modifier(.option).isActive(for: event))
        #expect(OverrideTrigger.modifier(.shift).isActive(for: event))
        #expect(!OverrideTrigger.modifier(.command).isActive(for: event))
        #expect(!OverrideTrigger.none.isActive(for: event))
    }

    @Test func aProfileWithoutAnOverrideKeyHasNoTrigger() {
        var profile = DockProfile(name: "Work", isEnabled: true, overrideModifier: .none, allowedDisplays: [])
        #expect(profile.overrideTrigger == .none)
        profile.overrideModifier = .command
        #expect(profile.overrideTrigger == .modifier(.command))
        let key = CustomOverrideKey(keyCode: 105, label: "F13")
        profile.customOverrideKey = key
        #expect(profile.overrideTrigger == .key(key))
    }
}

/// Stands in for macOS: hands out a port that isn't a real event tap, and keeps a record.
private final class FakeSystem: Sendable {
    struct Record {
        var tapsCreated = 0
        var isTapOn = true
        var isTrusted = true
        var givesTaps = true
        var checks = 0
        var checksOnMainThread = 0
    }

    let record = OSAllocatedUnfairLock(initialState: Record())

    var system: PointerFilter.System {
        PointerFilter.System(
            createTap: { [record] _, _, _ in
                guard record.withLock({ $0.givesTaps }) else { return nil }
                record.withLock { $0.tapsCreated += 1; $0.isTapOn = true }
                return CFMachPortCreate(kCFAllocatorDefault, nil, nil, nil)
            },
            setTapEnabled: { [record] _, enabled in record.withLock { $0.isTapOn = enabled } },
            isTapEnabled: { [record] _ in record.withLock { $0.isTapOn } },
            isProcessTrusted: { [record] in
                let isMain = Thread.isMainThread
                return record.withLock {
                    $0.checks += 1
                    if isMain { $0.checksOnMainThread += 1 }
                    return $0.isTrusted
                }
            }
        )
    }

    /// Waits for the filter's thread to get there; false if it hasn't after two seconds.
    func reaches(_ condition: @Sendable (Record) -> Bool) async -> Bool {
        for _ in 0..<400 {
            if record.withLock({ condition($0) }) { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return false
    }
}

@Suite struct PointerFilterEventTests {
    private func event(_ type: CGEventType, at point: CGPoint, flags: CGEventFlags = []) throws -> CGEvent {
        let event = try #require(CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left))
        event.flags = flags
        return event
    }

    private func filter(_ state: PointerFilterState, _ fake: FakeSystem = FakeSystem()) -> PointerFilter {
        state.rules = PointerRules(zones: zones([primary, right], allowed: [1]))
        return PointerFilter(state: state, system: fake.system) { _ in }
    }

    @Test(arguments: [CGEventType.mouseMoved, .leftMouseDragged])
    func eventsAtABlockedEdgeAreMoved(type: CGEventType) throws {
        let filter = filter(PointerFilterState())
        let blocked = try event(type, at: CGPoint(x: 2000, y: 1199))
        filter.handle(blocked, type: type)
        #expect(blocked.location == CGPoint(x: 2000, y: 1193))

        let elsewhere = try event(type, at: CGPoint(x: 2000, y: 700))
        filter.handle(elsewhere, type: type)
        #expect(elsewhere.location == CGPoint(x: 2000, y: 700))
    }

    @Test func theOverrideKeyIsRemembered() throws {
        let state = PointerFilterState()
        let filter = filter(state)

        // Held away from an edge it means nothing.
        filter.handle(try event(.mouseMoved, at: CGPoint(x: 2000, y: 700), flags: .maskAlternate), type: .mouseMoved)
        #expect(state.lastOverrideUptime == nil)

        let through = try event(.mouseMoved, at: CGPoint(x: 2000, y: 1199), flags: .maskAlternate)
        filter.handle(through, type: .mouseMoved)
        #expect(through.location == CGPoint(x: 2000, y: 1199))
        #expect(state.lastOverrideUptime != nil)
    }

    /// Pinning is switched off at the very moment the tap is being turned back on.
    @Test func stoppingWinsOverTurningTheTapBackOn() throws {
        let fake = FakeSystem()
        let held = OSAllocatedUnfairLock<PointerFilter?>(initialState: nil)
        var system = fake.system
        system.setTapEnabled = { [record = fake.record] _, enabled in
            // The stop gets in just before the tap goes on, after every check that came earlier.
            if enabled { held.withLock { filter in defer { filter = nil }; return filter }?.stop() }
            record.withLock { $0.isTapOn = enabled }
        }
        // Long enough that only the event below turns the tap back on.
        let filter = PointerFilter(state: PointerFilterState(), system: system, healthCheckInterval: 60) { _ in }
        #expect(filter.start())
        while !fake.record.withLock({ $0.isTapOn }) { usleep(1000) }

        held.withLock { $0 = filter }
        filter.handle(try event(.mouseMoved, at: .zero), type: .tapDisabledByTimeout)
        #expect(!fake.record.withLock { $0.isTapOn })
    }

    @Test func aStoppedFilterLeavesEventsAlone() throws {
        let filter = filter(PointerFilterState())
        filter.stop()
        let blocked = try event(.mouseMoved, at: CGPoint(x: 2000, y: 1199))
        filter.handle(blocked, type: .mouseMoved)
        #expect(blocked.location == CGPoint(x: 2000, y: 1199))
    }
}

@MainActor
@Suite struct DockMonitorTests {
    private func monitor(_ fake: FakeSystem) -> DockMonitor {
        DockMonitor(system: fake.system, healthCheckInterval: 0.01)
    }

    @Test func theTapIsOnWhileLockingAndOffAfterwards() async {
        let fake = FakeSystem()
        let monitor = monitor(fake)
        #expect(!monitor.isEnabled)

        #expect(monitor.startLocking() && monitor.isEnabled)
        // Asking again changes nothing.
        #expect(monitor.startLocking())
        #expect(await fake.reaches { $0.isTapOn && $0.checks > 2 })
        #expect(fake.record.withLock { $0.tapsCreated } == 1)

        monitor.stopLocking()
        #expect(!monitor.isEnabled)
        #expect(await fake.reaches { !$0.isTapOn })
        // Off for good: no health check that was already on its way turns it back on.
        let checks = fake.record.withLock { $0.checks }
        try? await Task.sleep(for: .milliseconds(60))
        #expect(fake.record.withLock { !$0.isTapOn && $0.checks <= checks + 1 })
    }

    /// The point of the separate thread: nothing the filter does waits for the interface.
    @Test func theFilterRunsWhileTheMainThreadIsBusy() {
        let fake = FakeSystem()
        let monitor = monitor(fake)
        monitor.startLocking()
        Thread.sleep(forTimeInterval: 0.3)
        let (checks, onMain) = fake.record.withLock { ($0.checks, $0.checksOnMainThread) }
        #expect(checks > 2)
        #expect(onMain == 0)
        monitor.stopLocking()
    }

    @Test func aTapThatMacOSSwitchedOffComesBack() async {
        let fake = FakeSystem()
        let monitor = monitor(fake)
        monitor.startLocking()
        #expect(await fake.reaches { $0.checks > 0 })
        fake.record.withLock { $0.isTapOn = false }
        #expect(await fake.reaches { $0.isTapOn })
        monitor.stopLocking()
    }

    @Test func losingAccessibilityShutsTheTapDownAndSaysSo() async {
        let fake = FakeSystem()
        let monitor = monitor(fake)
        var reports = 0
        monitor.onAccessibilityLost = { reports += 1 }
        monitor.startLocking()

        fake.record.withLock { $0.isTrusted = false }
        #expect(await fake.reaches { !$0.isTapOn })
        for _ in 0..<400 where reports == 0 { try? await Task.sleep(for: .milliseconds(5)) }
        #expect(reports == 1)
        #expect(!monitor.isEnabled)

        // Once access is back it can start again, with a new tap.
        fake.record.withLock { $0.isTrusted = true }
        #expect(monitor.startLocking())
        #expect(await fake.reaches { $0.isTapOn && $0.tapsCreated == 2 })
        monitor.stopLocking()
    }

    @Test func noTapMeansNotLocking() {
        let fake = FakeSystem()
        fake.record.withLock { $0.givesTaps = false }
        let monitor = monitor(fake)
        #expect(!monitor.startLocking())
        #expect(!monitor.isEnabled)
    }

    /// Switching pinning on and off quickly must never leave a tap behind.
    @Test func quickRestartsEndWithTheTapOff() async {
        let fake = FakeSystem()
        let monitor = monitor(fake)
        for _ in 0..<50 {
            monitor.startLocking()
            monitor.stopLocking()
        }
        try? await Task.sleep(for: .milliseconds(100))
        #expect(fake.record.withLock { !$0.isTapOn && $0.tapsCreated == 50 })
    }
}
