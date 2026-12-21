//
//  OnboardingView.swift
//  Rematch
//
//  Onboarding flow placeholder view (demo only, not saved)
//

import SwiftUI

struct OnboardingView: View {
    @State private var step = 0
    
    let steps = [
        "Welcome",
        "Build Your Dino",
        "Claim User Tag",
        "Demo Match",
        "Demo Tournament",
        "Add Friend"
    ]
    
    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                // Progress indicator
                HStack(spacing: 8) {
                    ForEach(0..<steps.count, id: \.self) { index in
                        Circle()
                            .fill(index <= step ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: 10, height: 10)
                    }
                }
                
                // Step content placeholder
                VStack(spacing: 16) {
                    switch step {
                    case 0:
                        Text("Welcome to Rematch!")
                            .font(.title)
                            .fontWeight(.bold)
                        Text("Keep score. Stay extinct-ion free.")
                            .font(.body)
                            .foregroundColor(.secondary)
                        DinoAvatarView(config: demoConfig, size: 100)
                        
                    case 1:
                        Text("Build Your Dino")
                            .font(.title2)
                            .fontWeight(.semibold)
                        DinoAvatarView(config: demoConfig, size: 80)
                        
                    case 2:
                        Text("Claim Your User Tag")
                            .font(.title2)
                            .fontWeight(.semibold)
                        Text("@vlocity")
                            .font(.largeTitle)
                            .fontWeight(.bold)
                        
                    case 3:
                        Text("Demo Match")
                            .font(.title2)
                            .fontWeight(.semibold)
                        Text("V. Locity beats Michael Ceratops")
                            .font(.body)
                        Text("Chess - \"total extinction\"")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                    case 4:
                        Text("Demo Tournament")
                            .font(.title2)
                            .fontWeight(.semibold)
                        Text("Game Night - 3/3 Complete")
                            .font(.body)
                        
                    case 5:
                        Text("Add a Friend")
                            .font(.title2)
                            .fontWeight(.semibold)
                        Text("Search by user-tag")
                            .font(.body)
                        
                    default:
                        Text("Done!")
                            .font(.title)
                    }
                }
                
                // Navigation buttons
                HStack {
                    if step > 0 {
                        Button("Back") {
                            withAnimation { step -= 1 }
                        }
                        .padding()
                    }
                    
                    Spacer()
                    
                    Button(step == steps.count - 1 ? "Finish" : "Continue") {
                        if step < steps.count - 1 {
                            withAnimation { step += 1 }
                        }
                    }
                    .font(.headline)
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(Color.accentColor)
                    .cornerRadius(10)
                }
            }
            .padding()
        }
    }
    
    private var demoConfig: AvatarConfig {
        AvatarConfig(species: .raptor, outfit: "sunglasses", expression: .smug, colorway: "green")
    }
}

#Preview {
    OnboardingView()
}
