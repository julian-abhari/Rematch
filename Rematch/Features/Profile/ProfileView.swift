//
//  ProfileView.swift
//  Rematch
//
//  Profile tab placeholder view (Me tab)
//

import SwiftUI

struct ProfileView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Avatar and user tag
                    VStack(spacing: 12) {
                        DinoAvatarView(config: demoConfig, size: 100)
                        
                        Text("V. Locity")
                            .font(.title2)
                            .fontWeight(.semibold)
                        
                        Text("@vlocity")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    
                    // Menu items placeholder
                    VStack(spacing: 8) {
                        ProfileMenuItem(icon: "person.badge.plus", title: "Friends")
                        ProfileMenuItem(icon: "chart.bar", title: "Lifetime Stats")
                        ProfileMenuItem(icon: "bell", title: "Notifications")
                        ProfileMenuItem(icon: "gearshape", title: "Settings")
                    }
                }
                .padding()
            }
            .navigationTitle("Me")
        }
    }
    
    private var demoConfig: AvatarConfig {
        AvatarConfig(species: .raptor, outfit: "sunglasses", expression: .smug, colorway: "green")
    }
}

struct ProfileMenuItem: View {
    let icon: String
    let title: String
    
    var body: some View {
        HStack {
            Image(systemName: icon)
                .foregroundColor(.secondary)
                .frame(width: 30)
            
            Text(title)
                .font(.body)
            
            Spacer()
            
            Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding()
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(10)
    }
}

#Preview {
    ProfileView()
}
