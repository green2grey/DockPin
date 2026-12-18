import CoreGraphics
import Foundation
import Testing
@testable import DockPin

struct DisplayDisambiguationTests {

    private func display(_ id: CGDirectDisplayID, x: CGFloat, y: CGFloat = 0, serial: UInt32 = 0,
                         vendor: UInt32 = 0x22F0, model: UInt32 = 0x3A4B) -> DisplayDescriptor {
        DisplayDescriptor(
            displayID: id,
            stableID: DisplayStableID(vendorID: vendor, modelID: model, serial: serial),
            localizedName: "HP P22 G4",
            frame: CGRect(x: x, y: y, width: 1920, height: 1080),
            isBuiltIn: false,
            isMirroredSecondary: false
        )
    }

    @Test func sideBySideDisplaysAreNumberedLeftToRight() {
        let right = display(7, x: 1920)
        let left = display(3, x: 0)
        let result = DisplaySnapshot.disambiguatingUnserialed([right, left])

        #expect(result[1].stableID.position == 1)
        #expect(result[0].stableID.position == 2)
        #expect(result.allSatisfy { $0.stableID.hasSerial && !$0.stableID.hasRealSerial })
        #expect(result[0].stableID.covers(result[0].stableID))
        #expect(!result[0].stableID.covers(result[1].stableID))
    }

    @Test func stackedDisplaysAreNumberedTopToBottom() {
        // AppKit coordinates grow upward: y = 1080 is the upper display.
        let lower = display(3, x: 0, y: 0)
        let upper = display(7, x: 0, y: 1080)
        let result = DisplaySnapshot.disambiguatingUnserialed([lower, upper])

        #expect(result[1].stableID.position == 1)
        #expect(result[0].stableID.position == 2)
    }

    @Test func displaysWithRealSerialsAreUntouched() {
        let a = display(1, x: 0, serial: 1234)
        let b = display(2, x: 1920, serial: 5678)
        let result = DisplaySnapshot.disambiguatingUnserialed([a, b])
        #expect(result.map(\.stableID) == [a.stableID, b.stableID])
    }

    @Test func positionNeverCollidesWithARealSerial() {
        // A real serial that happens to look like a small number must stay distinct from a
        // position given to a display of the same model that has no serial.
        let real = display(1, x: 0, serial: 1)
        let unserialed = display(2, x: 1920)
        let result = DisplaySnapshot.disambiguatingUnserialed([real, unserialed])

        #expect(result[0].stableID != result[1].stableID)
        #expect(!result[0].stableID.covers(result[1].stableID))
        #expect(!result[1].stableID.covers(result[0].stableID))
        #expect(result[0].stableID.storageKey != result[1].stableID.storageKey)
    }

    @Test func oldStoredIDWithoutSerialStillCoversBoth() {
        let result = DisplaySnapshot.disambiguatingUnserialed([display(1, x: 0), display(2, x: 1920)])
        let legacy = DisplayStableID(vendorID: 0x22F0, modelID: 0x3A4B, serial: 0)
        #expect(result.allSatisfy { legacy.covers($0.stableID) })
    }

    @Test func settingsSavedWithoutPositionStillDecode() throws {
        let json = Data(#"{"vendorID":1,"modelID":2,"serial":3}"#.utf8)
        let id = try JSONDecoder().decode(DisplayStableID.self, from: json)
        #expect(id == DisplayStableID(vendorID: 1, modelID: 2, serial: 3))

        let roundTripped = try JSONDecoder().decode(
            DisplayStableID.self,
            from: JSONEncoder().encode(DisplayStableID(vendorID: 1, modelID: 2, serial: 0, position: 2))
        )
        #expect(roundTripped.position == 2)
    }
}
