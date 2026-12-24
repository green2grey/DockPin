import CoreGraphics
import Testing
@testable import DockPin

@Suite struct ReanchorPlanTests {
    private let left = DisplayDescriptor(displayID: 1, stableID: DisplayStableID(vendorID: 1, modelID: 1, serial: 1),
                                         localizedName: "Left", frame: CGRect(x: 0, y: 0, width: 1600, height: 1000),
                                         isBuiltIn: false, isMirroredSecondary: false)
    private let right = DisplayDescriptor(displayID: 2, stableID: DisplayStableID(vendorID: 1, modelID: 2, serial: 2),
                                          localizedName: "Right", frame: CGRect(x: 1600, y: 0, width: 1600, height: 1000),
                                          isBuiltIn: false, isMirroredSecondary: false)

    private func plan(
        profile: DockProfile? = DockProfile(name: "Work", isEnabled: true, overrideModifier: .option, allowedDisplays: []),
        allowed: Set<CGDirectDisplayID> = [1],
        displays: [DisplayDescriptor]? = nil,
        edge: DockEdge = .bottom,
        trusted: Bool = true,
        separateSpaces: Bool = true
    ) -> ReanchorPlan {
        ReanchorPlan(
            activeProfile: profile,
            resolvedAllowed: allowed,
            reachability: DisplayLayoutAnalyzer.reachabilityMap(snapshot: DisplaySnapshot(displays: displays ?? [left, right]), edge: edge),
            isAccessibilityTrusted: trusted,
            hasSeparateSpaces: separateSpaces
        )
    }

    @Test func aimsForTheOneAllowedDisplay() {
        #expect(plan().target?.descriptor.displayID == 1)
        #expect(plan(allowed: [2]).target?.descriptor.displayID == 2)
        #expect(plan().disabledReason == nil)
    }

    /// Every other case has a reason to show and nothing to aim for.
    @Test func saysWhyItCannot() {
        let off = DockProfile(name: "Work", isEnabled: false, overrideModifier: .option, allowedDisplays: [])
        let cases: [(ReanchorPlan, String)] = [
            (plan(profile: nil), "Set up"),
            (plan(profile: off), "Turn on pinning"),
            (plan(trusted: false), "Accessibility"),
            (plan(separateSpaces: false), "separate Spaces"),
            (plan(displays: [left]), "two or more"),
            (plan(allowed: []), "None of the allowed"),
            (plan(allowed: [1, 2]), "exactly one"),
            (plan(allowed: [9]), "isn’t available"),
            // The display on the right covers the left one's right edge.
            (plan(edge: .right), "can’t host the Dock"),
        ]
        for (plan, words) in cases {
            #expect(plan.target == nil)
            #expect(plan.disabledReason?.contains(words) == true, "\(plan.disabledReason ?? "nil") should mention \(words)")
        }
    }
}
