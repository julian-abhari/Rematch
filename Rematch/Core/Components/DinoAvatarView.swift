//
//  DinoAvatarView.swift
//  Rematch
//
//  Reusable dino avatar component with emoji placeholders
//

import SwiftUI

struct DinoAvatarView: View {
    let config: AvatarConfig
    var expression: DinoExpression? = nil
    var size: CGFloat = 60
    
    private var displayExpression: DinoExpression {
        expression ?? config.expression
    }
    
    private var emoji: String {
        // Context-aware expression mapping
        let effectiveExpression = displayExpression
        
        // Species-based emoji with expression context
        switch config.species {
        case .raptor:
            switch effectiveExpression {
            case .happy, .smug: return "🦖"
            case .shocked: return "😲"
            case .sad: return "😢"
            case .determined: return "💪"
            case .sleepy: return "😴"
            case .neutral: return "🦖"  // Default raptor emoji
            }
        case .triceratops:
            switch effectiveExpression {
            case .happy, .smug: return "🦕"
            case .shocked: return "😲"
            case .sad: return "😢"
            case .determined: return "💪"
            case .sleepy: return "😴"
            case .neutral: return "🦕"  // Default triceratops emoji
            }
        case .trex:
            switch effectiveExpression {
            case .happy, .smug: return "🦖"
            case .shocked: return "😲"
            case .sad: return "😢"
            case .determined: return "💪"
            case .sleepy: return "😴"
            case .neutral: return "🦖"  // Default trex emoji
            }
        case .pterodactyl:
            switch effectiveExpression {
            case .happy, .smug: return "🦇"
            case .shocked: return "😲"
            case .sad: return "😢"
            case .determined: return "💪"
            case .sleepy: return "😴"
            case .neutral: return "🦇"  // Default pterodactyl emoji
            }
        }
    }
    
    var body: some View {
        Text(emoji)
            .font(.system(size: size * 0.8))
            .frame(width: size, height: size)
    }
}

#Preview("Happy Raptor") {
    DinoAvatarView(
        config: AvatarConfig(
            species: .raptor,
            outfit: "sunglasses",
            expression: .happy,
            colorway: "green"
        ),
        size: 80
    )
}

#Preview("Shocked Triceratops") {
    DinoAvatarView(
        config: AvatarConfig(
            species: .triceratops,
            outfit: "party hat",
            expression: .shocked,
            colorway: "blue"
        ),
        expression: .shocked,
        size: 60
    )
}

#Preview("Smug T-Rex") {
    DinoAvatarView(
        config: AvatarConfig(
            species: .trex,
            outfit: "crown",
            expression: .smug,
            colorway: "red"
        ),
        size: 100
    )
}
