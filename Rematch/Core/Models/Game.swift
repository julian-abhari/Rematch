//
//  Game.swift
//  Rematch
//
//  Global game catalog model for Firestore
//

import Foundation

/// Global game catalog entry
struct Game: Codable, Identifiable, Hashable {
    var id: String
    
    var title: String
    var titleLower: String
    var kind: GameKind
    var mode: GameMode
    var coverPhotoPath: String?
    var createdBy: String
    var createdAt: Date
    
    init(
        id: String = "",
        title: String,
        kind: GameKind,
        mode: GameMode,
        coverPhotoPath: String? = nil,
        createdBy: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.titleLower = title.lowercased()
        self.kind = kind
        self.mode = mode
        self.coverPhotoPath = coverPhotoPath
        self.createdBy = createdBy
        self.createdAt = createdAt
    }
    
    /// Max title length accepted by the repositories (mirrors the Firestore rule).
    static let maxTitleLength = 80

    /// Generate slug ID from title (lowercased, punctuation stripped, spaces → hyphens)
    static func slugId(from title: String) -> String {
        let lowercased = title.lowercased()
        let stripped = lowercased.components(separatedBy: .punctuationCharacters).joined()
        let slugified = stripped.components(separatedBy: .whitespaces).filter { !$0.isEmpty }.joined(separator: "-")
        return slugified
    }
}
