//
//  AvatarConfig.swift
//  Rematch
//
//  A user's avatar: one dinosaur from `DinoCatalog` (by key) plus wearable emojis placed on it.
//  Stored as-is in `users/{uid}.avatar`. Foundation only, so Tools/run-avatar-tests.sh compiles it.
//
//  Decoding NEVER fails: the old shape { species, outfit, expression, colorway }, a missing or garbage
//  field, or a non-object all decode to a usable value (no dino chosen = the initials fallback).
//  Anything the server hands us is also clamped (count, size, position, emoji length), because
//  firestore.rules does not validate the avatar map.
//

import Foundation

// MARK: - Accessory (one wearable emoji)

/// One emoji on the avatar. Positions are normalized to the avatar square (0...1 on both axes,
/// origin top-left), and `scale` is the emoji's size as a fraction of the avatar size, so it looks
/// the same at 28pt in a list and 280pt in the editor.
struct AvatarAccessory: Codable, Equatable, Identifiable {
    static let scaleRange: ClosedRange<Double> = 0.12...0.9
    static let defaultScale = 0.34
    /// Centers must stay inside this disc (radius, around 0.5/0.5) so the emoji is visible in the circular avatar.
    static let maxCenterRadius = 0.46
    static let maxEmojiBytes = 64

    var id: String
    var emoji: String
    /// Center, normalized (0...1).
    var x: Double
    var y: Double
    /// Emoji size as a fraction of the avatar size.
    var scale: Double
    /// Degrees, -180...180.
    var rotation: Double

    init(id: String = AvatarAccessory.makeID(), emoji: String, x: Double = 0.5, y: Double = 0.5,
         scale: Double = AvatarAccessory.defaultScale, rotation: Double = 0) {
        self.id = id.isEmpty ? Self.makeID() : id
        self.emoji = emoji
        self.x = x; self.y = y; self.scale = scale; self.rotation = rotation
        self = clamped()
    }

    static func makeID() -> String { String(UUID().uuidString.prefix(8)) }

    private enum CodingKeys: String, CodingKey { case id, emoji, x, y, scale, rotation }

    /// Throws only when there is no valid emoji (the caller drops that accessory); numbers fall back to defaults.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let emoji = try c.decode(String.self, forKey: .emoji)
        guard Self.isValidEmoji(emoji) else {
            throw DecodingError.dataCorruptedError(forKey: .emoji, in: c, debugDescription: "not a single emoji")
        }
        self.id = ((try? c.decodeIfPresent(String.self, forKey: .id)) ?? nil) ?? Self.makeID()
        self.emoji = emoji
        self.x = ((try? c.decodeIfPresent(Double.self, forKey: .x)) ?? nil) ?? 0.5
        self.y = ((try? c.decodeIfPresent(Double.self, forKey: .y)) ?? nil) ?? 0.5
        self.scale = ((try? c.decodeIfPresent(Double.self, forKey: .scale)) ?? nil) ?? Self.defaultScale
        self.rotation = ((try? c.decodeIfPresent(Double.self, forKey: .rotation)) ?? nil) ?? 0
        self = clamped()
    }

    /// Always-valid copy: finite numbers, center inside the avatar disc, size in range, rotation in -180...180.
    func clamped() -> AvatarAccessory {
        var a = self
        let nx = x.isFinite ? x : 0.5
        let ny = y.isFinite ? y : 0.5
        // Pull the center back onto the disc if it is outside.
        let dx = nx - 0.5, dy = ny - 0.5
        let dist = (dx * dx + dy * dy).squareRoot()
        let k = dist > Self.maxCenterRadius ? Self.maxCenterRadius / dist : 1
        a.x = 0.5 + dx * k
        a.y = 0.5 + dy * k
        let s = scale.isFinite ? scale : Self.defaultScale
        a.scale = min(max(s, Self.scaleRange.lowerBound), Self.scaleRange.upperBound)
        var r = rotation.isFinite ? rotation.truncatingRemainder(dividingBy: 360) : 0
        if r > 180 { r -= 360 } else if r < -180 { r += 360 }
        a.rotation = r
        return a
    }

    /// One grapheme cluster that is an emoji (a digit or letter alone is not).
    static func isValidEmoji(_ s: String) -> Bool {
        guard !s.isEmpty, s.count == 1, s.utf8.count <= maxEmojiBytes else { return false }
        return s.unicodeScalars.contains { $0.properties.isEmojiPresentation || ($0.properties.isEmoji && $0.value >= 0x203C) }
    }

    /// First emoji found in arbitrary typed or pasted text, or nil.
    static func firstEmoji(in text: String) -> String? {
        text.first { isValidEmoji(String($0)) }.map(String.init)
    }
}

// MARK: - AvatarConfig

struct AvatarConfig: Codable, Equatable {
    static let maxAccessories = 6
    /// Number of background gradients (`AvatarPalette.choices`; append only, the index is stored).
    static let backgroundCount = 12

    /// `DinoCatalog` key. Nil (or a key no longer in the catalog) = show initials instead.
    var dino: String?
    /// Back to front: later items are drawn on top.
    var accessories: [AvatarAccessory]
    /// Chosen gradient (index into `AvatarPalette.choices`). Nil = the automatic per-user color.
    var background: Int?
    /// Dino outline color: black when true, else white.
    var blackLines: Bool

    init(dino: String? = nil, accessories: [AvatarAccessory] = [], background: Int? = nil, blackLines: Bool = false) {
        self.dino = dino
        self.accessories = accessories
        self.background = background
        self.blackLines = blackLines
        self = sanitized()
    }

    private enum CodingKeys: String, CodingKey { case dino, accessories, background, blackLines }

    /// Tolerant by design: the old shape, wrong types, or a non-object all give a valid (possibly empty) config.
    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else {
            self.init()
            return
        }
        let dino = ((try? c.decodeIfPresent(String.self, forKey: .dino)) ?? nil)
        let lossy = ((try? c.decodeIfPresent([Lossy<AvatarAccessory>].self, forKey: .accessories)) ?? nil) ?? []
        let background = ((try? c.decodeIfPresent(Int.self, forKey: .background)) ?? nil)
        let blackLines = ((try? c.decodeIfPresent(Bool.self, forKey: .blackLines)) ?? nil) ?? false
        self.init(dino: dino, accessories: lossy.compactMap(\.value), background: background, blackLines: blackLines)
    }

    /// Normalized copy: trimmed dino key, at most `maxAccessories`, unique ids, every accessory clamped.
    func sanitized() -> AvatarConfig {
        var out = self
        let key = dino?.trimmingCharacters(in: .whitespacesAndNewlines)
        out.dino = (key?.isEmpty == false && key!.utf8.count <= 40) ? key : nil
        out.background = background.flatMap { (0..<Self.backgroundCount).contains($0) ? $0 : nil }
        var seen = Set<String>()
        out.accessories = accessories.prefix(Self.maxAccessories).map { acc in
            var a = acc.clamped()
            if !AvatarAccessory.isValidEmoji(a.emoji) { return nil }
            if seen.contains(a.id) { a.id = AvatarAccessory.makeID() }
            seen.insert(a.id)
            return a
        }.compactMap { $0 }
        return out
    }

    var canAddAccessory: Bool { accessories.count < Self.maxAccessories }
}

/// Decodes one array element without failing the whole array when that element is bad.
private struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}
