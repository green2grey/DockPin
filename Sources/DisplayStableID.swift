import AppKit
import CoreGraphics

struct DisplayStableID: Codable, Hashable, Sendable {
    var vendorID: UInt32
    var modelID: UInt32
    var serial: UInt32
    /// For a display that reports no serial, while another of the same vendor and model is
    /// connected: its place (1, 2, …) in the arrangement among them. 0 for every other display.
    /// Kept apart from `serial` so a synthetic identity can never equal a real manufacturer serial.
    var position: UInt32

    init(vendorID: UInt32, modelID: UInt32, serial: UInt32, position: UInt32 = 0) {
        self.vendorID = vendorID
        self.modelID = modelID
        self.serial = serial
        self.position = position
    }

    init(displayID: CGDirectDisplayID) {
        vendorID = CGDisplayVendorNumber(displayID)
        modelID = CGDisplayModelNumber(displayID)
        serial = CGDisplaySerialNumber(displayID)
        position = 0
    }

    private enum CodingKeys: String, CodingKey {
        case vendorID, modelID, serial, position
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vendorID = try c.decode(UInt32.self, forKey: .vendorID)
        modelID = try c.decode(UInt32.self, forKey: .modelID)
        serial = try c.decode(UInt32.self, forKey: .serial)
        // Settings saved before positions existed have no such key.
        position = try c.decodeIfPresent(UInt32.self, forKey: .position) ?? 0
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(vendorID, forKey: .vendorID)
        try c.encode(modelID, forKey: .modelID)
        try c.encode(serial, forKey: .serial)
        // Left out when unused, so settings without positions look exactly as before.
        if position != 0 { try c.encode(position, forKey: .position) }
    }

    /// Whether the display reported a usable manufacturer serial.
    var hasRealSerial: Bool {
        serial != 0 && serial != 0xFFFF_FFFF
    }

    /// Whether this ID names exactly one display: by its real serial, or, without one, by its
    /// position among displays of the same model.
    var hasSerial: Bool {
        hasRealSerial || position != 0
    }

    var vendorModelKey: VendorModelKey {
        VendorModelKey(vendorID: vendorID, modelID: modelID)
    }

    /// A stable string form, used as a dictionary key in stored settings.
    var storageKey: String {
        position == 0
            ? "\(vendorID)-\(modelID)-\(serial)"
            : "\(vendorID)-\(modelID)-\(serial)-p\(position)"
    }

    /// Whether a stored ID stands for this display. A stored ID with a serial or a position names
    /// one exact display; one without matches every display of that vendor and model.
    ///
    /// A display without a serial has a position only while another of its model is connected. Once
    /// the other is unplugged there is nothing left to tell apart, so a stored position stands for
    /// the one that remains.
    func covers(_ display: DisplayStableID) -> Bool {
        guard vendorModelKey == display.vendorModelKey else { return false }
        guard hasSerial else { return true }
        return self == display || (position != 0 && !display.hasSerial)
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
    /// one at a time. Give each such display a position from its place in the arrangement (left
    /// to right, then top to bottom) among the displays of the same vendor and model. The position
    /// lives in its own field, never in `serial`, so it can't collide with a real serial. IDs
    /// stored without a position still cover every display of the model, as before.
    ///
    /// A display that is the only one of its model gets no position: it needs none, and its number
    /// would change as soon as its twin is plugged in on the other side.
    static func disambiguatingUnserialed(_ displays: [DisplayDescriptor]) -> [DisplayDescriptor] {
        var result = displays
        let connectedOfModel = Dictionary(grouping: displays, by: \.stableID.vendorModelKey).mapValues(\.count)
        let unserialed = displays.indices.filter {
            let id = displays[$0].stableID
            return !id.hasRealSerial && connectedOfModel[id.vendorModelKey, default: 0] > 1
        }
        let groups = Dictionary(grouping: unserialed) { displays[$0].stableID.vendorModelKey }
        for (_, indices) in groups {
            let ordered = indices.sorted { a, b in
                let fa = displays[a].frame, fb = displays[b].frame
                if fa.minX != fb.minX { return fa.minX < fb.minX }
                // AppKit screen coordinates grow upward, so the higher display has the larger maxY.
                if fa.maxY != fb.maxY { return fa.maxY > fb.maxY }
                return displays[a].displayID < displays[b].displayID
            }
            for (ordinal, index) in ordered.enumerated() {
                result[index].stableID.position = UInt32(ordinal + 1)
                // "No serial" is reported as 0 or as 0xFFFFFFFF. Use one of them, so the identity
                // depends on the position alone.
                result[index].stableID.serial = 0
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
        filtered(for: mirroringPolicy)
            .filter { stableID.covers($0.stableID) }
            .map(\.displayID)
    }
}
