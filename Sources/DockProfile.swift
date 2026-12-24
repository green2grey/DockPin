import Foundation

struct DockProfile: Codable, Identifiable, Sendable, Equatable {
    var id: UUID
    var name: String
    var isEnabled: Bool
    var overrideModifier: ModifierOption
    var allowedDisplays: Set<DisplayStableID>
    var triggerRequirements: [DisplayStableID: Int]?
    var mirroringPolicy: MirroringPolicy
    /// A specific key to use as the override. When set it wins over `overrideModifier`, which is
    /// then stored as `.none`: versions before 2.2 can't read a modifier value they don't know,
    /// so the new setting lives in a field they ignore.
    var customOverrideKey: CustomOverrideKey?

    init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool,
        overrideModifier: ModifierOption,
        allowedDisplays: Set<DisplayStableID>,
        triggerRequirements: [DisplayStableID: Int]? = nil,
        mirroringPolicy: MirroringPolicy = .ignoreMirroredSecondaries,
        customOverrideKey: CustomOverrideKey? = nil
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.overrideModifier = overrideModifier
        self.allowedDisplays = allowedDisplays
        self.triggerRequirements = triggerRequirements
        self.mirroringPolicy = mirroringPolicy
        self.customOverrideKey = customOverrideKey
        sanitize()
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, isEnabled, overrideModifier, allowedDisplays, triggerRequirements, mirroringPolicy
        case customOverrideKey
    }

    /// A profile is only unreadable when its identity or its display list is. Every other field
    /// falls back to a default, so a value written by a newer or older build (say, a modifier this
    /// build doesn't know) can't cost the user the whole profile.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        allowedDisplays = try container.decode(Set<DisplayStableID>.self, forKey: .allowedDisplays)
        isEnabled = (try? container.decode(Bool.self, forKey: .isEnabled)) ?? false
        overrideModifier = (try? container.decode(ModifierOption.self, forKey: .overrideModifier)) ?? .option
        triggerRequirements = try? container.decodeIfPresent(
            [DisplayStableID: Int].self,
            forKey: .triggerRequirements
        )
        mirroringPolicy = (try? container.decode(MirroringPolicy.self, forKey: .mirroringPolicy))
            ?? .ignoreMirroredSecondaries
        customOverrideKey = try? container.decodeIfPresent(CustomOverrideKey.self, forKey: .customOverrideKey)
        sanitize()
    }

    /// The stored IDs that allow the given display.
    func allowedIDs(covering display: DisplayStableID) -> Set<DisplayStableID> {
        allowedDisplays.filter { $0.covers(display) }
    }

    func allows(_ display: DisplayStableID) -> Bool {
        allowedDisplays.contains { $0.covers(display) }
    }

    /// What `allowedDisplays` becomes when one display is turned off. Empty means it can't be: a
    /// profile always keeps one allowed display.
    ///
    /// An ID stored without a serial or position (every one saved before 2.3.2, for a monitor that
    /// reports no serial) covers all connected displays of its model. Removing it would turn the
    /// others off too, so they are put back under IDs of their own.
    func allowedDisplays(turningOff display: DisplayStableID, connected: [DisplayStableID]) -> Set<DisplayStableID> {
        // An unplugged display is listed by its stored ID; that entry is all there is to remove.
        guard connected.contains(display) else { return allowedDisplays.subtracting([display]) }

        let covering = allowedIDs(covering: display)
        let others = connected.filter { other in
            other != display && covering.contains { $0.covers(other) }
        }
        return allowedDisplays.subtracting(covering).union(others)
    }

    mutating func sanitize() {
        if customOverrideKey != nil {
            overrideModifier = .none
        }
        if var reqs = triggerRequirements {
            reqs = reqs.filter { $0.value > 0 }
            for (key, value) in reqs where key.hasSerial && value != 1 {
                reqs[key] = 1
            }
            triggerRequirements = reqs.isEmpty ? nil : reqs
        }
    }
}

