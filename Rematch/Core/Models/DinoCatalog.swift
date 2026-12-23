//
//  DinoCatalog.swift
//  Rematch
//
//  THE list of selectable dinosaurs. Add or remove a dino = one line here + one image set in
//  Assets.xcassets/Dinos (dino-<key>.imageset with an SVG; see Design/ONBOARDING.md "Avatar art").
//  Stored avatars reference a dino by `key` only, so removing a line sends those users back to initials.
//  Foundation only (Tools/run-avatar-tests.sh checks every line has its asset on disk).
//

import Foundation

struct DinoOption: Identifiable, Equatable {
    /// Stable id stored on users (`avatar.dino`). Never rename a key that has shipped.
    let key: String
    /// Shown in the picker and read by VoiceOver.
    let name: String
    /// Image set in the asset catalog. Defaults to `Dinos/dino-<key>`.
    let assetName: String
    /// Where the head sits in the artwork, normalized to the square canvas. Wearables (hats, glasses...)
    /// are placed relative to this. Only override it for art whose head is not at 50% / 36%.
    let headX: Double
    let headY: Double

    var id: String { key }

    init(_ key: String, _ name: String, asset: String? = nil, headX: Double = 0.5, headY: Double = 0.36) {
        self.key = key
        self.name = name
        self.assetName = asset ?? "Dinos/dino-\(key)"
        self.headX = headX
        self.headY = headY
    }
}

enum DinoCatalog {
    /// Order here is the order in the picker. First entry is the default selection.
    static let all: [DinoOption] = [
        DinoOption("trex", "T. Rex", headX: 0.55, headY: 0.34),
        DinoOption("triceratops", "Triceratops", headX: 0.43, headY: 0.63),
        DinoOption("bronto", "Bronto", headX: 0.37, headY: 0.73),
        DinoOption("parasaur", "Parasaur", headX: 0.55, headY: 0.57),
        DinoOption("raptor", "Raptor", headX: 0.33, headY: 0.28),
        DinoOption("ankylo", "Ankylo", headX: 0.26, headY: 0.68),
    ]

    static var defaultOption: DinoOption? { all.first }

    /// Nil for nil/unknown keys (the caller shows initials).
    static func option(for key: String?) -> DinoOption? {
        guard let key else { return nil }
        return all.first { $0.key == key }
    }
}
