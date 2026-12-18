import CoreGraphics
import Foundation
import Testing
@testable import DockPin

struct DisplayDisambiguationTests {

    private func display(_ id: CGDirectDisplayID, x: CGFloat, serial: UInt32 = 0,
                         vendor: UInt32 = 0x22F0, model: UInt32 = 0x3A4B) -> DisplayDescriptor {
        DisplayDescriptor(
            displayID: id,
            stableID: DisplayStableID(vendorID: vendor, modelID: model, serial: serial),
            localizedName: "HP P22 G4",
            frame: CGRect(x: x, y: 0, width: 1920, height: 1080),
            isBuiltIn: false,
            isMirroredSecondary: false
        )
    }

    @Test func identicalUnserialedDisplaysGetDistinctIDsByPosition() {
        let right = display(7, x: 1920)
        let left = display(3, x: 0)
        let result = DisplaySnapshot.disambiguatingUnserialed([right, left])

        #expect(result[0].stableID != result[1].stableID)
        #expect(result.allSatisfy { $0.stableID.hasSerial })
        #expect(result[1].stableID.serial == DisplaySnapshot.syntheticSerialTag | 1)
        #expect(result[0].stableID.serial == DisplaySnapshot.syntheticSerialTag | 2)
        #expect(result[0].stableID.covers(result[0].stableID))
        #expect(!result[0].stableID.covers(result[1].stableID))
    }

    @Test func displaysWithRealSerialsAreUntouched() {
        let a = display(1, x: 0, serial: 1234)
        let b = display(2, x: 1920, serial: 5678)
        let result = DisplaySnapshot.disambiguatingUnserialed([a, b])
        #expect(result.map(\.stableID) == [a.stableID, b.stableID])
    }

    @Test func oldStoredIDWithoutSerialStillCoversBoth() {
        let result = DisplaySnapshot.disambiguatingUnserialed([display(1, x: 0), display(2, x: 1920)])
        let legacy = DisplayStableID(vendorID: 0x22F0, modelID: 0x3A4B, serial: 0)
        #expect(result.allSatisfy { legacy.covers($0.stableID) })
    }
}
