//
//  NewMatchSheet.swift
//  Rematch
//
//  New Match sheet placeholder (center tab action)
//

import SwiftUI

struct NewMatchSheet: View {
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationStack {
            Form {
                Section("Participants") {
                    Text("Me (V. Locity)")
                    Text("Michael Ceratops")
                        .foregroundColor(.secondary)
                }
                
                Section("Game") {
                    Text("Chess")
                        .foregroundColor(.secondary)
                }
                
                Section("Result") {
                    Text("Versus Mode")
                    
                    Picker("Outcome", selection: .constant(0)) {
                        Text("Win").tag(0)
                        Text("Draw").tag(1)
                    }
                }
                
                Section {
                    Button("Save Match") {
                        dismiss()
                    }
                }
            }
            .navigationTitle("New Match")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
            }
        }
    }
}

#Preview {
    NewMatchSheet()
}
