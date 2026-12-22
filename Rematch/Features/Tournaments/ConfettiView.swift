//
//  ConfettiView.swift
//  Rematch
//
//  Lightweight confetti burst. Renders nothing when Reduce Motion is on.
//

import SwiftUI

struct ConfettiView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animate = false
    
    private struct Piece: Identifiable {
        let id: Int
        let x: CGFloat
        let delay: Double
        let duration: Double
        let size: CGFloat
        let color: Color
        let rotation: Double
        let drift: CGFloat
    }
    
    private let pieces: [Piece] = {
        let colors: [Color] = [Brand.forest, Brand.gold, Brand.shield, Brand.heart, Brand.gold, Brand.forest]
        return (0..<44).map { i in
            Piece(id: i,
                  x: CGFloat.random(in: 0...1),
                  delay: Double.random(in: 0...0.5),
                  duration: Double.random(in: 1.6...2.6),
                  size: CGFloat.random(in: 6...11),
                  color: colors[i % colors.count],
                  rotation: Double.random(in: 180...720),
                  drift: CGFloat.random(in: -40...40))
        }
    }()
    
    var body: some View {
        if reduceMotion {
            EmptyView()
        } else {
            GeometryReader { proxy in
                ZStack {
                    ForEach(pieces) { p in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(p.color)
                            .frame(width: p.size, height: p.size * 1.6)
                            .rotationEffect(.degrees(animate ? p.rotation : 0))
                            .position(x: p.x * proxy.size.width + (animate ? p.drift : 0),
                                      y: animate ? proxy.size.height + 40 : -20)
                            .opacity(animate ? 0 : 1)
                            .animation(.easeIn(duration: p.duration).delay(p.delay), value: animate)
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear { animate = true }
        }
    }
}
