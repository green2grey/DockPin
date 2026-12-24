import CoreGraphics

/// Whether the Dock can be brought back right now: where to, or why not.
struct ReanchorPlan {
    /// The display edge to aim for; nil when there is a reason not to.
    var target: DisplayEdgeReachability?
    /// Why it can't be done, in words for the interface.
    var disabledReason: String?

    init(
        activeProfile: DockProfile?,
        resolvedAllowed: Set<CGDirectDisplayID>,
        reachability: [CGDirectDisplayID: DisplayEdgeReachability],
        isAccessibilityTrusted: Bool,
        hasSeparateSpaces: Bool
    ) {
        if activeProfile == nil {
            disabledReason = L("Set up DockPin first.")
        } else if activeProfile?.isEnabled != true {
            disabledReason = L("Turn on pinning first.")
        } else if !isAccessibilityTrusted {
            disabledReason = L("Grant Accessibility access first.")
        } else if !hasSeparateSpaces {
            disabledReason = L("Needs “Displays have separate Spaces” turned on.")
        } else if reachability.count < 2 {
            disabledReason = L("Needs two or more displays.")
        } else if resolvedAllowed.isEmpty {
            disabledReason = L("None of the allowed displays is connected.")
        } else if resolvedAllowed.count > 1 {
            disabledReason = L("Works when exactly one connected display is allowed, so DockPin knows where to send the Dock.")
        } else if let allowed = resolvedAllowed.first.flatMap({ reachability[$0] }) {
            if allowed.isReachable {
                target = allowed
            } else {
                disabledReason = allowed.blockedReason
            }
        } else {
            disabledReason = L("The allowed display isn’t available right now.")
        }
    }
}
