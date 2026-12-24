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

    /// Two monitors of one model can report a missing serial differently. The choice still has to
    /// follow the position when they are swapped.
    @Test func aMissingSerialIsTheSameHoweverItIsReported() {
        let before = DisplaySnapshot.disambiguatingUnserialed([display(3, x: 0), display(7, x: 1920, serial: 0xFFFF_FFFF)])
        let swapped = DisplaySnapshot.disambiguatingUnserialed([display(3, x: 1920), display(7, x: 0, serial: 0xFFFF_FFFF)])
        #expect(before[0].stableID == swapped[1].stableID)
        #expect(before[1].stableID == swapped[0].stableID)
        #expect(before[0].stableID != before[1].stableID)
    }

    @Test func theOnlyDisplayOfItsModelGetsNoPosition() {
        let other = display(9, x: 1920, model: 0x1111)
        let result = DisplaySnapshot.disambiguatingUnserialed([display(3, x: 0), other])
        #expect(result.allSatisfy { $0.stableID.position == 0 })
    }

    // MARK: - Turning one of two identical displays on or off

    private func profile(_ allowed: Set<DisplayStableID>, trigger: [DisplayStableID: Int]? = nil) -> DockProfile {
        DockProfile(name: "Work", isEnabled: true, overrideModifier: .option,
                    allowedDisplays: allowed, triggerRequirements: trigger)
    }

    private func rows(_ profile: DockProfile, _ displays: [DisplayDescriptor]) -> [DisplayRow] {
        let snapshot = DisplaySnapshot(displays: displays)
        return SettingsState(SettingsState.Inputs(
            profiles: [profile],
            activeProfileID: profile.id,
            snapshot: snapshot,
            reachability: DisplayLayoutAnalyzer.reachabilityMap(snapshot: snapshot, edge: .bottom),
            dockEdge: .bottom,
            lockStatus: .locking,
            dockDisplay: nil,
            displayNames: [:]
        )).displays
    }

    /// The case from issue #9 on a profile that already exists: its one stored ID covers both
    /// monitors, and either has to be possible to turn off without the other going with it.
    @Test func aProfileSavedBeforePositionsCanTurnOffEitherDisplay() {
        let both = DisplaySnapshot.disambiguatingUnserialed([display(3, x: 0), display(7, x: 1920)])
        let ids = both.map(\.stableID)
        let saved = profile([DisplayStableID(vendorID: 0x22F0, modelID: 0x3A4B, serial: 0)])

        #expect(rows(saved, both).allSatisfy { $0.isAllowed && $0.canDisallow })
        #expect(saved.allowedDisplays(turningOff: ids[0], connected: ids) == [ids[1]])
        #expect(saved.allowedDisplays(turningOff: ids[1], connected: ids) == [ids[0]])

        // The one that is left is the last, and stays on.
        let after = rows(profile([ids[1]]), both)
        #expect(after.map(\.isAllowed) == [false, true])
        #expect(!after[1].canDisallow)
    }

    @Test func theAllowedDisplayStaysAllowedWhenItsTwinIsUnplugged() {
        let both = DisplaySnapshot.disambiguatingUnserialed([display(3, x: 0), display(7, x: 1920)])
        let rightOnly = profile([both[1].stableID])
        let manager = ProfileManager(defaults: InMemoryDefaults())
        #expect(manager.resolveAllowedDisplayIDs(for: rightOnly, snapshot: DisplaySnapshot(displays: both)) == [7])

        let alone = DisplaySnapshot.disambiguatingUnserialed([display(7, x: 0)])
        #expect(manager.resolveAllowedDisplayIDs(for: rightOnly, snapshot: DisplaySnapshot(displays: alone)) == [7])
        // Listed once, as connected, with no leftover entry for "the other" monitor.
        #expect(rows(rightOnly, alone).map(\.isConnected) == [true])
        #expect(rows(rightOnly, alone).map(\.isAllowed) == [true])
    }

    @Test func removingAnUnpluggedDisplayLeavesTheOthersAlone() {
        let first = DisplayStableID(vendorID: 0x22F0, modelID: 0x3A4B, serial: 0, position: 1)
        let second = DisplayStableID(vendorID: 0x22F0, modelID: 0x3A4B, serial: 0, position: 2)
        let connected = DisplayStableID(vendorID: 1, modelID: 1, serial: 5)
        let saved = profile([first, second, connected])
        #expect(saved.allowedDisplays(turningOff: second, connected: [connected]) == [first, connected])
    }

    @Test func autoSwitchingStillTellsOneMonitorFromTwo() {
        let both = DisplaySnapshot(displays: DisplaySnapshot.disambiguatingUnserialed([display(3, x: 0), display(7, x: 1920)]))
        let alone = DisplaySnapshot(displays: DisplaySnapshot.disambiguatingUnserialed([display(7, x: 0)]))
        let legacy = DisplayStableID(vendorID: 0x22F0, modelID: 0x3A4B, serial: 0)

        func matches(_ trigger: [DisplayStableID: Int]?, _ snapshot: DisplaySnapshot) -> Bool {
            let manager = ProfileManager(defaults: InMemoryDefaults())
            manager.addProfile(profile([legacy], trigger: trigger))
            manager.setupCompleted = true
            return manager.bestAutoSwitchMatch(snapshot: snapshot) != nil
        }

        let linkedToTwo = ProfileManager.triggerRequirements(for: both, mirroringPolicy: .ignoreMirroredSecondaries)
        let linkedToOne = ProfileManager.triggerRequirements(for: alone, mirroringPolicy: .ignoreMirroredSecondaries)
        #expect(matches(linkedToTwo, both) && !matches(linkedToTwo, alone))
        #expect(matches(linkedToOne, alone))
        // Links saved before positions existed.
        #expect(matches([legacy: 2], both) && !matches([legacy: 2], alone))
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
