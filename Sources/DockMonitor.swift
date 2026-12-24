import AppKit
import CoreGraphics

// MARK: - Modifier key override option

enum ModifierOption: Int, CaseIterable, Codable, Sendable {
    case none    = 0
    case option  = 1
    case control = 2
    case shift   = 3
    case command = 4

    var label: String {
        switch self {
        case .none:    return L("None")
        case .option:  return L("Option (\u{2325})")
        case .control: return L("Control (\u{2303})")
        case .shift:   return L("Shift (\u{21E7})")
        case .command: return L("Command (\u{2318})")
        }
    }

    var cgFlag: CGEventFlags? {
        switch self {
        case .none:    return nil
        case .option:  return .maskAlternate
        case .control: return .maskControl
        case .shift:   return .maskShift
        case .command: return .maskCommand
        }
    }
}

// MARK: - DockMonitor

/// Keeps the Dock on the allowed displays by keeping the pointer off the other displays' Dock
/// edges. This is the main thread's side of it: what to block, and whether to. The blocking
/// itself happens in `PointerFilter`, on a thread of its own.
@MainActor
final class DockMonitor {
    var allowedDisplays: Set<CGDirectDisplayID> = []
    var overrideTrigger: OverrideTrigger = .modifier(.option) {
        didSet { state.rules.overrideTrigger = overrideTrigger }
    }
    var isEnabled: Bool { filter != nil }

    /// Called after the event tap was shut down because Accessibility access went away.
    var onAccessibilityLost: (() -> Void)?

    private let state = PointerFilterState()
    private let system: PointerFilter.System
    private let healthCheckInterval: TimeInterval
    private var filter: PointerFilter?

    init(system: PointerFilter.System = .live, healthCheckInterval: TimeInterval = 0.5) {
        self.system = system
        self.healthCheckInterval = healthCheckInterval
    }

    @discardableResult
    func startLocking() -> Bool {
        guard filter == nil else { return true }
        refreshScreenCache()

        let filter = PointerFilter(
            state: state,
            system: system,
            healthCheckInterval: healthCheckInterval
        ) { [weak self] stopped in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.accessibilityLost(by: stopped) }
            }
        }
        guard filter.start() else { return false }
        self.filter = filter
        return true
    }

    func stopLocking() {
        filter?.stop()
        filter = nil
    }

    private func accessibilityLost(by stopped: PointerFilter) {
        // By the time this arrives the filter may have been stopped, or replaced, from here.
        guard filter === stopped else { return }
        filter = nil
        onAccessibilityLost?()
    }

    /// Works out the blocked edges again. Needed after a change of displays, of the Dock's edge
    /// or of what is allowed; `AppDelegate` watches for all three.
    func refreshScreenCache() {
        state.rules.zones = DockTriggerZone.zones(
            for: .current(),
            allowed: allowedDisplays,
            edge: .current(),
            primaryHeight: CGDisplayBounds(CGMainDisplayID()).height
        )
    }

    /// Whether the user recently used the override key to push through a blocked Dock edge,
    /// which means a Dock move right now is theirs and not macOS acting on its own.
    func overrideBypassed(within interval: TimeInterval) -> Bool {
        guard let last = state.lastOverrideUptime else { return false }
        return ProcessInfo.processInfo.systemUptime - last <= interval
    }

    /// Whether the override key is physically held right now.
    var isOverrideDown: Bool {
        overrideTrigger.isDown
    }
}
