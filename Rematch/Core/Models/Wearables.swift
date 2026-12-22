//
//  Wearables.swift
//  Rematch
//
//  Curated wearable emojis and where each one lands by default. Foundation only.
//

import Foundation

/// Where a wearable naturally sits relative to the dino's head.
enum WearableSlot {
    case hat, eyes, ears, neck, bow, extra

    /// Offset from the head anchor (normalized to the avatar), default scale and rotation.
    var placement: (dx: Double, dy: Double, scale: Double, rotation: Double) {
        switch self {
        case .hat:   (0, -0.17, 0.36, 0)
        case .eyes:  (0, -0.03, 0.32, 0)
        case .ears:  (0, -0.02, 0.54, 0)
        case .neck:  (0, 0.20, 0.30, 0)
        case .bow:   (0.17, -0.14, 0.26, 14)
        case .extra: (-0.20, -0.12, 0.26, -10)
        }
    }
}

struct Wearable: Identifiable, Equatable {
    let emoji: String
    let name: String
    let slot: WearableSlot
    var id: String { emoji }

    static func == (l: Wearable, r: Wearable) -> Bool { l.emoji == r.emoji }
}

enum WearableCatalog {
    static let all: [Wearable] = [
        Wearable(emoji: "🎩", name: "Top hat", slot: .hat),
        Wearable(emoji: "👑", name: "Crown", slot: .hat),
        Wearable(emoji: "🧢", name: "Cap", slot: .hat),
        Wearable(emoji: "🎓", name: "Graduation cap", slot: .hat),
        Wearable(emoji: "👒", name: "Sun hat", slot: .hat),
        Wearable(emoji: "🪖", name: "Helmet", slot: .hat),
        Wearable(emoji: "🕶️", name: "Sunglasses", slot: .eyes),
        Wearable(emoji: "👓", name: "Glasses", slot: .eyes),
        Wearable(emoji: "🥽", name: "Goggles", slot: .eyes),
        Wearable(emoji: "🎧", name: "Headphones", slot: .ears),
        Wearable(emoji: "🎀", name: "Bow", slot: .bow),
        Wearable(emoji: "🧣", name: "Scarf", slot: .neck),
        Wearable(emoji: "🏅", name: "Medal", slot: .neck),
        Wearable(emoji: "🌸", name: "Flower", slot: .extra),
        Wearable(emoji: "⭐️", name: "Star", slot: .extra),
        Wearable(emoji: "🔥", name: "Flame", slot: .extra),
    ]

    static func wearable(for emoji: String) -> Wearable? { all.first { $0.emoji == emoji } }

    /// Spoken name: curated name, else the Unicode name of the first scalar ("TOP HAT" -> "top hat"), else "emoji".
    static func name(for emoji: String) -> String {
        if let w = wearable(for: emoji) { return w.name.lowercased() }
        return emoji.unicodeScalars.first?.properties.name?.lowercased() ?? "emoji"
    }

    /// A new accessory at its natural spot for `dino`'s head. `index` (how many are already worn) nudges
    /// repeats and custom emojis apart so they never stack exactly.
    static func defaultAccessory(for emoji: String, dino: DinoOption?, index: Int = 0) -> AvatarAccessory {
        let slot = wearable(for: emoji)?.slot ?? .extra
        let p = slot.placement
        let hx = dino?.headX ?? 0.5, hy = dino?.headY ?? 0.36
        let nudge = Double(index % 3) * 0.04
        return AvatarAccessory(emoji: emoji, x: hx + p.dx + nudge, y: hy + p.dy + nudge * 0.5,
                               scale: p.scale, rotation: p.rotation)
    }
}

extension AvatarConfig {
    /// Convenience for seeds, previews and tests: a dino with these emojis at their default spots.
    static func dressed(_ dinoKey: String, _ emojis: String...) -> AvatarConfig {
        let dino = DinoCatalog.option(for: dinoKey)
        var accessories: [AvatarAccessory] = []
        for e in emojis { accessories.append(WearableCatalog.defaultAccessory(for: e, dino: dino, index: accessories.count)) }
        return AvatarConfig(dino: dinoKey, accessories: accessories)
    }
}
