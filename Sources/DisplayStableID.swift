import AppKit
import CoreGraphics

struct DisplayStableID: Codable, Hashable, Sendable {
    var vendorID: UInt32
    var modelID: UInt32
    var serial: UInt32

    init(vendorID: UInt32, modelID: UInt32, serial: UInt32) {
        self.vendorID = vendorID
        self.modelID = modelID
        self.serial = serial
    }

    init(displayID: CGDirectDisplayID) {
        vendorID = CGDisplayVendorNumber(displayID)
        modelID = CGDisplayModelNumber(displayID)
        serial = CGDisplaySerialNumber(displayID)
    }

    var hasSerial: Bool {
        serial != 0 && serial != 0xFFFF_FFFF
    }

    var vendorModelKey: VendorModelKey {
        VendorModelKey(vendorID: vendorID, modelID: modelID)
    }

    /// A stable string form, used as a dictionary key in stored settings.
    var storageKey: String {
        "\(vendorID)-\(modelID)-\(serial)"
    }

    /// Whether a stored ID stands for this display. A stored ID with a serial names one exact
    /// display; one without matches every display of that vendor and model.
    func covers(_ display: DisplayStableID) -> Bool {
        hasSerial ? self == display : vendorModelKey == display.vendorModelKey
    }

    struct VendorModelKey: Codable, Hashable, Sendable {
        var vendorID: UInt32
        var modelID: UInt32
    }
}

struct DisplayDescriptor: Hashable, Sendable {
    var displayID: CGDirectDisplayID
    var stableID: DisplayStableID
    var localizedName: String
    var frame: CGRect
    var isBuiltIn: Bool
    var isMirroredSecondary: Bool
}

enum MirroringPolicy: String, Codable, CaseIterable, Sendable {
    case ignoreMirroredSecondaries
    case includeMirroredSecondaries
}

struct DisplaySnapshot: Sendable {
    var displays: [DisplayDescriptor]

    static func current() -> DisplaySnapshot {
        let displays: [DisplayDescriptor] = NSScreen.screens.compactMap { screen in
            guard let displayID = screen.dockPinDisplayID else { return nil }
            let stableID = DisplayStableID(displayID: displayID)

            let mirrors = CGDisplayMirrorsDisplay(displayID)
            let isMirroredSecondary = mirrors != 0 && mirrors != displayID

            return DisplayDescriptor(
                displayID: displayID,
                stableID: stableID,
                localizedName: screen.localizedName,
                frame: screen.frame,
                isBuiltIn: CGDisplayIsBuiltin(displayID) != 0,
                isMirroredSecondary: isMirroredSecondary
            )
        }

        return DisplaySnapshot(displays: disambiguatingUnserialed(displays))
    }

    /// Displays that report no serial number can't be told apart by vendor and model alone, so
    /// two identical monitors would share one stored ID and could never be allowed or disallowed
    /// one at a time. Give each such display a synthetic serial from its place in the arrangement
    /// (left to right, then top to bottom) among the displays of the same vendor and model.
    /// The synthetic serial is never 0 or 0xFFFFFFFF, so `hasSerial` is true and the stored ID
    /// names that one position. IDs stored without a serial still cover every display of the
    /// model, as before.
    static let syntheticSerialTag: UInt32 = 0xD0C0_0000

    static func disambiguatingUnserialed(_ displays: [DisplayDescriptor]) -> [DisplayDescriptor] {
        var result = displays
        let unserialed = displays.indices.filter { !displays[$0].stableID.hasSerial }
        let groups = Dictionary(grouping: unserialed) { displays[$0].stableID.vendorModelKey }
        for (_, indices) in groups {
            let ordered = indices.sorted { a, b in
                let fa = displays[a].frame, fb = displays[b].frame
                if fa.minX != fb.minX { return fa.minX < fb.minX }
                if fa.minY != fb.minY { return fa.minY < fb.minY }
                return displays[a].displayID < displays[b].displayID
            }
            for (ordinal, index) in ordered.enumerated() {
                result[index].stableID.serial = syntheticSerialTag | UInt32(ordinal + 1)
            }
        }
        return result
    }

    func filtered(for mirroringPolicy: MirroringPolicy) -> [DisplayDescriptor] {
        switch mirroringPolicy {
        case .ignoreMirroredSecondaries:
            return displays.filter { !$0.isMirroredSecondary }
        case .includeMirroredSecondaries:
            return displays
        }
    }

    func exactCounts(mirroringPolicy: MirroringPolicy) -> [DisplayStableID: Int] {
        var result: [DisplayStableID: Int] = [:]
        for d in filtered(for: mirroringPolicy) {
            result[d.stableID, default: 0] += 1
        }
        return result
    }

    func vendorModelCounts(mirroringPolicy: MirroringPolicy) -> [DisplayStableID.VendorModelKey: Int] {
        var result: [DisplayStableID.VendorModelKey: Int] = [:]
        for d in filtered(for: mirroringPolicy) {
            result[d.stableID.vendorModelKey, default: 0] += 1
        }
        return result
    }

    func displayIDs(matching stableID: DisplayStableID, mirroringPolicy: MirroringPolicy) -> [CGDirectDisplayID] {
        if stableID.hasSerial {
            return filtered(for: mirroringPolicy)
                .filter { $0.stableID == stableID }
                .map(\.displayID)
        }

        let key = stableID.vendorModelKey
        return filtered(for: mirroringPolicy)
            .filter { $0.stableID.vendorModelKey == key }
            .map(\.displayID)
    }
}
