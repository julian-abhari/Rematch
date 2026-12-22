//
//  AvatarConfig.swift
//  Rematch
//
//  User avatar configuration (fields kept for future hand-drawn avatars; UI shows initials)
//

import Foundation

/// Avatar configuration stored on user profile
struct AvatarConfig: Codable, Equatable {
    var species: DinoSpecies
    var outfit: String
    var expression: DinoExpression
    var colorway: String
    
    init(species: DinoSpecies = .raptor, outfit: String = "party hat", expression: DinoExpression = .happy, colorway: String = "green") {
        self.species = species
        self.outfit = outfit
        self.expression = expression
        self.colorway = colorway
    }
}
