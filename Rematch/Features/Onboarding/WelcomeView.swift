//
//  WelcomeView.swift
//  Rematch
//
//  One full-screen gradient: title, King T against Mike Ceratops, sign-in buttons at the bottom.
//

import SwiftUI

struct WelcomeView: View {
    let onCreate: () -> Void
    let onSignIn: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                ScrollView {
                    VStack(spacing: 32) { header; matchup; actions }
                        .padding(24)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else {
                VStack(spacing: 0) {
                    header.padding(.top, 48)
                    Spacer(minLength: 24)
                    matchup
                    Spacer(minLength: 24)
                    actions
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(colors: [Brand.violet, Brand.magenta], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
    }

    private var header: some View {
        Text("Rematch")
            .font(.system(.largeTitle, design: .rounded).weight(.heavy))
            .scaleEffect(1.4)
            .foregroundStyle(.white)
            .accessibilityAddTraits(.isHeader)
    }

    private var matchup: some View {
        HStack(alignment: .top, spacing: 4) {
            // Both drawings face left, so King T is mirrored to face the opponent.
            fighter("King T", dino: "trex", background: 8, mirrored: true)
            Text("VS")
                .font(.system(.title2, design: .rounded).weight(.black))
                .foregroundStyle(.white)
                .frame(height: Self.avatarSize)
            fighter("Mike Ceratops", dino: "triceratops", background: 9, mirrored: false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("King T, a T. Rex, versus Mike Ceratops, a Triceratops")
    }

    private static let avatarSize: CGFloat = 144

    private func fighter(_ name: String, dino: String, background: Int, mirrored: Bool) -> some View {
        VStack(spacing: 12) {
            AvatarView(config: AvatarConfig(dino: dino, background: background, blackLines: true),
                       size: Self.avatarSize)
                .scaleEffect(x: mirrored ? -1 : 1)
                .overlay { Circle().strokeBorder(.white, lineWidth: 4) }
                .shadow(color: .black.opacity(0.18), radius: 10, y: 6)
            Text(name)
                .font(.system(.headline, design: .rounded))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private var actions: some View {
        VStack(spacing: 12) {
            Button(action: onCreate) {
                label("Create account")
                    .foregroundStyle(Brand.violet)
                    .background(.white, in: shape)
            }
            Button(action: onSignIn) {
                label("Sign in")
                    .foregroundStyle(.white)
                    .background(.white.opacity(0.16), in: shape)
                    .overlay { shape.strokeBorder(.white, lineWidth: 1.5) }
            }
        }
        .buttonStyle(.plain)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: PillButtonStyle.radius, style: .continuous)
    }

    private func label(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .frame(maxWidth: .infinity, minHeight: PillButtonStyle.height)
            .contentShape(shape)
    }
}

#Preview {
    WelcomeView(onCreate: {}, onSignIn: {})
}
