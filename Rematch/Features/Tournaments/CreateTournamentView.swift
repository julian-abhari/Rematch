//
//  CreateTournamentView.swift
//  Rematch
//
//  Create tournament sheet/view
//

import SwiftUI
import PhotosUI

struct CreateTournamentView: View {
    @ObservedObject var viewModel: TournamentCreateViewModel
    @Environment(\.dismiss) private var dismiss
    
    var onSave: ((Tournament) -> Void)?
    
    init(viewModel: TournamentCreateViewModel, onSave: ((Tournament) -> Void)? = nil) {
        self.viewModel = viewModel
        self.onSave = onSave
    }
    
    var body: some View {
        NavigationStack {
            Form {
                // Title section
                Section("Title") {
                    TextField("Tournament name", text: $viewModel.title)
                        .autocapitalization(.words)
                }
                
                // Participants section
                Section("Participants") {
                    ForEach(viewModel.selectedParticipants, id: \.self) { uid in
                        Text("Participant \(uid)")  // Would show actual names with friend lookup
                    }
                    
                    Button("Add Friend") {
                        // Would open friend picker
                    }
                } footer: {
                    Text("Select at least 2 participants")
                }
                
                // Games section (using TournamentGameSelector)
                Section("Games") {
                    ForEach(viewModel.selectedGames, id: \.id) { game in
                        HStack {
                            Text(game.title)
                            
                            Spacer()
                            
                            Button(role: .destructive) {
                                viewModel.removeGame(game)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundColor(.red)
                            }
                        }
                    }
                    
                    if viewModel.selectedGames.isEmpty {
                        Text("No games selected")
                            .foregroundColor(.secondary)
                    }
                    
                    Button("Add Game") {
                        viewModel.showGamePicker = true
                    }
                } footer: {
                    Text("Select games for the tournament")
                }
                
                // Date section
                Section {
                    Toggle("Set a date", isOn: Binding(
                        get: { viewModel.scheduledDate != nil },
                        set: { if !$0 { viewModel.scheduledDate = nil } else if viewModel.scheduledDate == nil { viewModel.scheduledDate = Date() } }
                    ))
                    
                    if viewModel.scheduledDate != nil {
                        DatePicker("Scheduled date", selection: $viewModel.scheduledDate!, in: Date()...)
                            .datePickerStyle(.graphical)
                    }
                }
                
                // Recurrence section
                Section("Recurrence") {
                    Picker("Repeat", selection: $viewModel.recurrence) {
                        Text("None").tag(Recurrence.none)
                        Text("Daily").tag(Recurrence.daily)
                        Text("Weekly").tag(Recurrence.weekly)
                        Text("Monthly").tag(Recurrence.monthly)
                    }
                    
                    if viewModel.recurrence != .none {
                        // Reminder time picker
                        Picker("Reminder time", selection: Binding(
                            get: { viewModel.reminderTime != nil },
                            set: { if !$0 { viewModel.reminderTime = nil } else if viewModel.reminderTime == nil { viewModel.reminderTime = ReminderTime(hour: 19, minute: 0) } }
                        )) {
                            Text("None").tag(true)
                            // Would show actual time picker options
                        }
                        
                        if viewModel.reminderTime != nil {
                            HStack {
                                Text("Hour")
                                Picker("Hour", selection: $viewModel.reminderTime!.hour) {
                                    ForEach(0..<24, id: \.self) { hour in
                                        Text("\(hour)").tag(hour)
                                    }
                                }
                                
                                Text("Minute")
                                Picker("Minute", selection: $viewModel.reminderTime!.minute) {
                                    ForEach(0..<60, by: 5) { minute in
                                        Text(String(format: "%02d", minute)).tag(minute)
                                    }
                                }
                            }
                        }
                    }
                }
                
                // Summary
                Section("Summary") {
                    HStack {
                        Text("Total games:")
                            .foregroundColor(.secondary)
                        Text("\(viewModel.selectedGames.count)")
                            .fontWeight(.semibold)
                    }
                    
                    HStack {
                        Text("Participants:")
                            .foregroundColor(.secondary)
                        Text("\(viewModel.selectedParticipants.count)")
                            .fontWeight(.semibold)
                    }
                }
            }
            .navigationTitle("New Tournament")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .primaryAction) {
                    Button("Create") {
                        saveTournament()
                    }
                    .disabled(!viewModel.isValid)
                }
            }
        }
    }
    
    private func saveTournament() {
        let tournament = Tournament(
            id: UUID().uuidString,
            participantIds: viewModel.selectedParticipants,
            title: viewModel.title.trimmingCharacters(in: .whitespaces),
            gameIds: viewModel.selectedGames.map { $0.id },
            coveredGameIds: [],
            status: .upcoming,
            scheduledDate: viewModel.scheduledDate,
            recurrence: viewModel.recurrence,
            reminderTime: viewModel.reminderTime,
            round: 1,
            history: [],
            createdBy: "current_user_placeholder",  // Would use actual current user
            createdAt: Date()
        )
        
        onSave?(tournament)
        dismiss()
    }
}

#Preview("Create Tournament") {
    CreateTournamentView(viewModel: TournamentCreateViewModel()) { tournament in
        print("Created tournament: \(tournament.title)")
    }
}
