//
//  Avatar tests: AvatarConfig decoding (old shape, new shape, garbage), placement clamping,
//  catalog <-> asset consistency. Run with Tools/run-avatar-tests.sh.
//

import Foundation

var passed = 0
var failed = 0

func check(_ name: String, _ cond: @autoclosure () -> Bool, _ detail: @autoclosure () -> String = "") {
    if cond() { passed += 1; print("  ok   \(name)") }
    else { failed += 1; print("  FAIL \(name) \(detail())") }
}

func decode(_ json: String) -> AvatarConfig? {
    try? JSONDecoder().decode(AvatarConfig.self, from: Data(json.utf8))
}

// MARK: Decoding

print("Decoding: old shape")
do {
    let old = #"{"species":"raptor","outfit":"party hat","expression":"happy","colorway":"green"}"#
    let c = decode(old)
    check("old document decodes", c != nil)
    check("old document = no dino (initials fallback)", c?.dino == nil)
    check("old document = no wearables", c?.accessories.isEmpty == true)
}

print("Decoding: new shape")
do {
    let json = #"{"dino":"trex","accessories":[{"id":"a1","emoji":"🎩","x":0.5,"y":0.2,"scale":0.4,"rotation":10}]}"#
    let c = decode(json)
    check("new document decodes", c != nil)
    check("dino key kept", c?.dino == "trex")
    check("accessory kept", c?.accessories.count == 1 && c?.accessories.first?.emoji == "🎩")
    check("accessory numbers kept", c?.accessories.first.map { $0.x == 0.5 && $0.y == 0.2 && $0.scale == 0.4 && $0.rotation == 10 } == true)

    let original = AvatarConfig.dressed("triceratops", "👑", "🕶️")
    let data = try! JSONEncoder().encode(original)
    check("encode/decode round trip", (try? JSONDecoder().decode(AvatarConfig.self, from: data)) == original)

    let mixed = #"{"dino":"trex","species":"raptor","outfit":"x","accessories":[{"emoji":"👑"}]}"#
    check("mixed old+new keys decode", decode(mixed)?.dino == "trex" && decode(mixed)?.accessories.count == 1)
    check("accessory without numbers gets defaults",
          decode(mixed)?.accessories.first.map { $0.x == 0.5 && $0.y == 0.5 && $0.scale == AvatarAccessory.defaultScale } == true)
}

print("Decoding: garbage")
do {
    let cases: [(String, String)] = [
        ("empty object", "{}"),
        ("null", "null"),
        ("string", #""hello""#),
        ("number", "42"),
        ("array", "[1,2,3]"),
        ("wrong types", #"{"dino":5,"accessories":"nope"}"#),
        ("accessories not objects", #"{"dino":"trex","accessories":[1,"a",null]}"#),
        ("accessory without emoji", #"{"accessories":[{"x":0.1}]}"#),
        ("accessory with letters", #"{"accessories":[{"emoji":"abc"}]}"#),
        ("accessory with digit", #"{"accessories":[{"emoji":"7"}]}"#),
        ("accessory numbers wrong type", #"{"accessories":[{"emoji":"🎩","x":"left","scale":true}]}"#),
        ("empty dino", #"{"dino":""}"#),
    ]
    for (name, json) in cases {
        check("garbage decodes without throwing: \(name)", decode(json) != nil)
    }
    check("garbage wrong types = empty", decode(#"{"dino":5,"accessories":"nope"}"#) == AvatarConfig())
    check("null = empty config", decode("null") == AvatarConfig())
    check("bad accessory dropped, good kept",
          decode(#"{"accessories":[{"emoji":"abc"},{"emoji":"🎩"},{"x":1}]}"#)?.accessories.map(\.emoji) == ["🎩"])
    check("empty dino string = nil", decode(#"{"dino":""}"#)?.dino == nil)
    check("whole User-style wrapper tolerates garbage avatar field",
          (try? JSONDecoder().decode([String: AvatarConfig].self, from: Data(#"{"avatar":{"species":"x"}}"#.utf8)))?["avatar"] != nil)
}

print("Decoding: hostile values are bounded")
do {
    let many = (0..<50).map { _ in #"{"emoji":"⭐️"}"# }.joined(separator: ",")
    check("accessory count capped", decode(#"{"accessories":[\#(many)]}"#)?.accessories.count == AvatarConfig.maxAccessories)
    let huge = #"{"accessories":[{"emoji":"🎩","x":9999,"y":-9999,"scale":1e9,"rotation":1e9}]}"#
    if let a = decode(huge)?.accessories.first {
        check("huge numbers clamped into range", insideDisc(a) && a.scale == AvatarAccessory.scaleRange.upperBound && abs(a.rotation) <= 180, "\(a)")
    } else { check("huge numbers decode", false) }
    let longEmoji = String(repeating: "👨‍👩‍👧‍👦", count: 20)
    check("multi-emoji string rejected", !AvatarAccessory.isValidEmoji(longEmoji))
    check("duplicate ids made unique",
          Set(decode(#"{"accessories":[{"id":"z","emoji":"🎩"},{"id":"z","emoji":"👑"}]}"#)?.accessories.map(\.id) ?? []).count == 2)
}

// MARK: Placement clamping

func insideDisc(_ a: AvatarAccessory) -> Bool {
    let dx = a.x - 0.5, dy = a.y - 0.5
    return (dx * dx + dy * dy).squareRoot() <= AvatarAccessory.maxCenterRadius + 1e-9
}

print("Placement clamping")
do {
    let corner = AvatarAccessory(emoji: "🎩", x: 0, y: 0)
    check("corner pulled inside the disc", insideDisc(corner), "\(corner)")
    check("corner keeps its direction (top-left)", corner.x < 0.5 && corner.y < 0.5)
    check("center untouched", { let a = AvatarAccessory(emoji: "🎩", x: 0.5, y: 0.5); return a.x == 0.5 && a.y == 0.5 }())
    check("inside point untouched", { let a = AvatarAccessory(emoji: "🎩", x: 0.6, y: 0.4); return a.x == 0.6 && a.y == 0.4 }())
    check("scale min", AvatarAccessory(emoji: "🎩", scale: 0.0001).scale == AvatarAccessory.scaleRange.lowerBound)
    check("scale max", AvatarAccessory(emoji: "🎩", scale: 50).scale == AvatarAccessory.scaleRange.upperBound)
    check("negative scale = min", AvatarAccessory(emoji: "🎩", scale: -3).scale == AvatarAccessory.scaleRange.lowerBound)
    check("rotation 190 -> -170", abs(AvatarAccessory(emoji: "🎩", rotation: 190).rotation - (-170)) < 1e-9)
    check("rotation -190 -> 170", abs(AvatarAccessory(emoji: "🎩", rotation: -190).rotation - 170) < 1e-9)
    check("rotation 720 -> 0", AvatarAccessory(emoji: "🎩", rotation: 720).rotation == 0)
    let nan = AvatarAccessory(emoji: "🎩", x: .nan, y: .infinity, scale: .nan, rotation: .infinity)
    check("NaN/inf become finite defaults", nan.x == 0.5 && nan.y.isFinite && insideDisc(nan) && nan.scale == AvatarAccessory.defaultScale && nan.rotation == 0, "\(nan)")
    var moved = AvatarAccessory(emoji: "🎩", x: 0.5, y: 0.5)
    moved.x += 5
    check("editing past the edge re-clamps", insideDisc(moved.clamped()))
    // sanitized() fixes values set after init (editor mutations)
    var cfg = AvatarConfig(dino: "trex", accessories: [AvatarAccessory(emoji: "🎩")])
    cfg.accessories[0].y = -4
    cfg.accessories.append(contentsOf: (0..<10).map { _ in AvatarAccessory(emoji: "⭐️") })
    let s = cfg.sanitized()
    check("sanitized caps count after edits", s.accessories.count == AvatarConfig.maxAccessories)
    check("sanitized re-clamps after edits", s.accessories.allSatisfy(insideDisc))
    check("canAddAccessory false at the cap", !s.canAddAccessory)
}

print("Default wearable placement")
do {
    for w in WearableCatalog.all {
        for dino in DinoCatalog.all {
            let a = WearableCatalog.defaultAccessory(for: w.emoji, dino: dino)
            check("default spot valid: \(w.name) on \(dino.key)", insideDisc(a) && AvatarAccessory.scaleRange.contains(a.scale), "\(a)")
        }
    }
    let hat = WearableCatalog.defaultAccessory(for: "🎩", dino: DinoCatalog.all[0])
    let eyes = WearableCatalog.defaultAccessory(for: "🕶️", dino: DinoCatalog.all[0])
    check("hat sits above glasses", hat.y < eyes.y)
    let a0 = WearableCatalog.defaultAccessory(for: "🌈", dino: nil, index: 0)
    let a1 = WearableCatalog.defaultAccessory(for: "🌈", dino: nil, index: 1)
    check("custom emojis are nudged apart", a0.x != a1.x || a0.y != a1.y)
    check("custom emoji name falls back to Unicode name", WearableCatalog.name(for: "🌈") == "rainbow")
    check("firstEmoji skips text", AvatarAccessory.firstEmoji(in: "hi 🎩 there") == "🎩")
    check("firstEmoji nil for no emoji", AvatarAccessory.firstEmoji(in: "abc 123") == nil)
    check("flag/ZWJ sequences count as one emoji", AvatarAccessory.isValidEmoji("👨‍👩‍👧‍👦") && AvatarAccessory.isValidEmoji("🏳️‍🌈"))
}

// MARK: Catalog <-> assets

print("Catalog and assets")
do {
    let keys = DinoCatalog.all.map(\.key)
    check("catalog is not empty", !keys.isEmpty)
    check("catalog keys are unique", Set(keys).count == keys.count)
    check("catalog keys are simple (a-z, 0-9, -)", keys.allSatisfy { $0.range(of: "^[a-z0-9-]{1,24}$", options: .regularExpression) != nil })
    check("unknown key -> nil (initials)", DinoCatalog.option(for: "nope") == nil && DinoCatalog.option(for: nil) == nil)

    if CommandLine.arguments.count > 1 {
        let assets = CommandLine.arguments[1]
        for d in DinoCatalog.all {
            let folder = d.assetName.replacingOccurrences(of: "Dinos/", with: "Dinos/") + ".imageset"
            let dir = "\(assets)/\(folder)"
            let contents = (try? Data(contentsOf: URL(fileURLWithPath: "\(dir)/Contents.json"))).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let images = contents?["images"] as? [[String: Any]]
            let file = images?.first?["filename"] as? String
            check("\(d.key): imageset exists", contents != nil, dir)
            check("\(d.key): file is an .svg that exists", file.map { $0.hasSuffix(".svg") && FileManager.default.fileExists(atPath: "\(dir)/\($0)") } == true)
            check("\(d.key): vector data preserved", ((contents?["properties"] as? [String: Any])?["preserves-vector-representation"] as? Bool) == true)
            check("\(d.key): asset name is namespaced", d.assetName.hasPrefix("Dinos/"))
        }
        let ns = (try? Data(contentsOf: URL(fileURLWithPath: "\(assets)/Dinos/Contents.json"))).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        check("Dinos folder provides a namespace", ((ns?["properties"] as? [String: Any])?["provides-namespace"] as? Bool) == true)
        // Every imageset on disk is in the catalog (no orphan art).
        let onDisk = ((try? FileManager.default.contentsOfDirectory(atPath: "\(assets)/Dinos")) ?? [])
            .filter { $0.hasSuffix(".imageset") }.map { String($0.dropFirst("dino-".count).dropLast(".imageset".count)) }
        check("every dino imageset has a catalog line", Set(onDisk) == Set(keys), "disk=\(onDisk.sorted()) catalog=\(keys.sorted())")
    } else {
        print("  (skipped asset checks: pass the Assets.xcassets path)")
    }
}

// Colors
check("colors default for old documents", decode(#"{"dino":"trex"}"#).map { $0.background == nil && !$0.blackLines } == true)
let colored = decode(#"{"dino":"trex","background":9,"blackLines":true}"#)
check("colors decode", colored?.background == 9 && colored?.blackLines == true)
check("colors round trip", colored.flatMap { try? JSONDecoder().decode(AvatarConfig.self, from: JSONEncoder().encode($0)) } == colored)
check("out of range background dropped", decode(#"{"background":99}"#)?.background == nil && decode(#"{"background":-1}"#)?.background == nil)
check("garbage color fields ignored", decode(#"{"dino":"trex","background":"red","blackLines":"yes"}"#)?.dino == "trex")

print("\n\(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
