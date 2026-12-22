//
//  TournamentProgressBar.swift
//  Rematch
//
//  Shared capsule progress bar for tournaments (card + detail)
//

import SwiftUI

struct TournamentProgressBar: View {
    let covered: Int
    let total: Int
    var tint: Color = .accentColor
    
    private var fraction: Double {
        guard total > 0 else { return 0 }
        return min(max(Double(covered) / Double(total), 0), 1)
    }
    
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.tertiarySystemFill))
                Capsule()
                    .fill(tint)
                    .frame(width: max(proxy.size.width * fraction, fraction > 0 ? 8 : 0))
            }
        }
        .frame(height: 8)
        .animation(.snappy, value: fraction)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue("\(covered) of \(total) games, \(Int(fraction * 100)) percent")
    }
}

#Preview {
    VStack(spacing: 16) {
        TournamentProgressBar(covered: 0, total: 3)
        TournamentProgressBar(covered: 2, total: 3)
        TournamentProgressBar(covered: 3, total: 3, tint: Brand.gold)
    }
    .padding()
}
