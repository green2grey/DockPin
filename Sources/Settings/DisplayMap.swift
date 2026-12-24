import SwiftUI

/// Fits the displays' arrangement into a drawing area.
enum DisplayMapLayout {
    /// Where to draw each frame, in the same order: all at one scale, as large as fits, centered.
    /// Frames are AppKit's, with y growing upward; the result has y growing downward.
    static func rects(for frames: [CGRect], in size: CGSize) -> [CGRect] {
        let bounds = frames.reduce(CGRect.null) { $0.union($1) }
        guard bounds.width > 0, bounds.height > 0, size.width > 0, size.height > 0 else {
            return frames.map { _ in .zero }
        }
        let scale = min(size.width / bounds.width, size.height / bounds.height)
        let margin = CGPoint(x: (size.width - bounds.width * scale) / 2,
                             y: (size.height - bounds.height * scale) / 2)
        return frames.map { frame in
            CGRect(
                x: margin.x + (frame.minX - bounds.minX) * scale,
                y: margin.y + (bounds.maxY - frame.maxY) * scale,
                width: frame.width * scale,
                height: frame.height * scale
            )
        }
    }
}

/// The connected displays as they are arranged in System Settings. Clicking one allows the Dock
/// there or blocks it, like its switch in the list.
struct DisplayMap: View {
    let displays: [DisplayRow]
    let dockEdge: DockEdge
    let setAllowed: (DisplayRow, Bool) -> Void

    static let height: CGFloat = 148

    var body: some View {
        GeometryReader { geometry in
            let tiles = displays.filter { $0.frame != nil }
            let rects = DisplayMapLayout.rects(for: tiles.compactMap(\.frame), in: geometry.size)
            ForEach(Array(zip(tiles, rects)), id: \.0.id) { display, rect in
                DisplayTile(display: display, dockEdge: dockEdge) {
                    setAllowed(display, !display.isAllowed)
                }
                // Displays touch each other; a gap shows where one ends.
                .frame(width: max(rect.width - 4, 1), height: max(rect.height - 4, 1))
                .position(x: rect.midX, y: rect.midY)
            }
        }
        .frame(height: Self.height)
        .padding(.vertical, 6)
        // The list below says and does all of this, in a form that can be read out.
        .accessibilityHidden(true)
    }
}

private struct DisplayTile: View {
    let display: DisplayRow
    let dockEdge: DockEdge
    let toggle: () -> Void

    @State private var isHovered = false

    private var canToggle: Bool { !display.isAllowed || display.canDisallow }
    private var needsAttention: Bool { display.isAllowed && display.blockedReason != nil }
    private var tint: Color { needsAttention ? .orange : (display.isAllowed ? .accentColor : .primary) }

    var body: some View {
        // The last allowed display can't be turned off. It isn't disabled, because that would
        // draw the one display that matters most as if it were off.
        Button { if canToggle { toggle() } } label: {
            shape
                .fill(tint.opacity((display.isAllowed ? 0.2 : 0.06) + (isHovered && canToggle ? 0.08 : 0)))
                .overlay(shape.strokeBorder(tint.opacity(display.isAllowed ? 0.9 : 0.22), lineWidth: display.isAllowed ? 1.5 : 1))
                .overlay { label }
                .overlay(alignment: dockAlignment) { if display.hasDock { dock } }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(tooltip)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
    }

    private var label: some View {
        VStack(spacing: 3) {
            if display.isAllowed {
                Image(systemName: needsAttention ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
            }
            Text(display.name)
                .font(.system(size: 11, weight: display.isAllowed ? .medium : .regular))
                .foregroundStyle(display.isAllowed ? .primary : .secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
        }
        .padding(.vertical, 8)
        // Clear of the Dock when it's on a side.
        .padding(.horizontal, display.hasDock && dockEdge != .bottom ? 13 : 8)
    }

    /// The Dock, on the edge it is on.
    private var dock: some View {
        Capsule()
            .fill(Color.primary.opacity(0.75))
            .frame(width: dockEdge == .bottom ? 40 : 4, height: dockEdge == .bottom ? 4 : 30)
            .padding(4)
    }

    private var dockAlignment: Alignment {
        switch dockEdge {
        case .bottom: return .bottom
        case .left: return .leading
        case .right: return .trailing
        }
    }

    private var tooltip: String {
        if !canToggle { return L("At least one display has to stay allowed.") }
        return display.isAllowed
            ? L("Click to keep the Dock off %@.", display.name)
            : L("Click to allow the Dock on %@.", display.name)
    }
}
