import CoreGraphics
import Testing
@testable import DockPin

@Suite struct DisplayMapTests {
    private func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 0.01 && abs(a.minY - b.minY) < 0.01
            && abs(a.width - b.width) < 0.01 && abs(a.height - b.height) < 0.01
    }

    @Test func sideBySideDisplaysFillTheWidth() {
        let rects = DisplayMapLayout.rects(for: [
            CGRect(x: 0, y: 0, width: 1000, height: 500),
            CGRect(x: 1000, y: 0, width: 1000, height: 500),
        ], in: CGSize(width: 200, height: 100))
        // A tenth of the size, and centered top to bottom.
        #expect(close(rects[0], CGRect(x: 0, y: 25, width: 100, height: 50)))
        #expect(close(rects[1], CGRect(x: 100, y: 25, width: 100, height: 50)))
    }

    /// AppKit's y grows upward, the drawing's downward: the display above has to be drawn above.
    @Test func theUpperDisplayIsDrawnAbove() {
        let rects = DisplayMapLayout.rects(for: [
            CGRect(x: 0, y: 0, width: 1000, height: 500),
            CGRect(x: -200, y: 500, width: 1000, height: 500),
        ], in: CGSize(width: 400, height: 100))
        #expect(close(rects[1], CGRect(x: 140, y: 0, width: 100, height: 50)))
        #expect(close(rects[0], CGRect(x: 160, y: 50, width: 100, height: 50)))
    }

    /// Whatever the arrangement, displays that don't overlap on the desk don't on the map,
    /// everything stays inside, and proportions are kept.
    @Test func anyArrangementFits() {
        let arrangements: [[CGRect]] = [
            [CGRect(x: 0, y: 0, width: 1470, height: 956), CGRect(x: 1470, y: -300, width: 3840, height: 2160)],
            [CGRect(x: 0, y: 0, width: 1470, height: 956), CGRect(x: -1080, y: -400, width: 1080, height: 1920),
             CGRect(x: 1470, y: 956, width: 5120, height: 1440)],
            [CGRect(x: 0, y: 0, width: 800, height: 600)],
        ]
        let area = CGRect(x: 0, y: 0, width: 490, height: 148)
        for frames in arrangements {
            let rects = DisplayMapLayout.rects(for: frames, in: area.size)
            for (index, rect) in rects.enumerated() {
                #expect(area.insetBy(dx: -0.01, dy: -0.01).contains(rect))
                #expect(abs(rect.width / rect.height - frames[index].width / frames[index].height) < 0.001)
                for other in rects[(index + 1)...] {
                    let overlap = rect.intersection(other)
                    #expect(overlap.isNull || overlap.width < 0.01 || overlap.height < 0.01)
                }
            }
        }
    }

    @Test func nothingToDrawIsNotACrash() {
        #expect(DisplayMapLayout.rects(for: [], in: CGSize(width: 100, height: 100)).isEmpty)
        #expect(DisplayMapLayout.rects(for: [CGRect(x: 0, y: 0, width: 10, height: 10)], in: .zero) == [.zero])
    }
}
