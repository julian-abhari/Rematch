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
                        .accessibilityLabel("Tournament name")
                }
                
                // Participants section
                Section {
                    ForEach(viewModel.selectedParticipants, id: \.self) { uid in
                        Text("Participant \(uid)")  // Would show actual names with friend lookup
                    }
                    
                    Button("Add Friend") {
                        // Would open friend picker
                    }
                    .accessibilityLabel("Add a friend as participant")
                } header: { Text("Participants") } footer: {
                    Text("Select at least 2 participants")
                }
                
                // Games section (using TournamentGameSelector)
                Section {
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
                            .accessibilityLabel("Remove \(game.title) from tournament")
                        }
                    }
                    
                    if viewModel.selectedGames.isEmpty {
                        Text("No games selected")
                            .foregroundColor(.secondary)
                    }
                    
                    Button("Add Game") {
                        viewModel.showGamePicker = true
                    }
                    .accessibilityLabel("Add a game to the tournament")
                } header: { Text("Games") } footer: {
                    Text("Select games for the tournament")
                }
                
                // Date section
                Section {
                    Toggle("Set a date", isOn: Binding(
                        get: { viewModel.scheduledDate != nil },
                        set: { if !$0 { viewModel.scheduledDate = nil } else if viewModel.scheduledDate == nil { viewModel.scheduledDate = Date() } }
                    ))
                    
                    if viewModel.scheduledDate != nil {
                        DatePicker("Scheduled date", selection: Binding(get: { viewModel.scheduledDate ?? Date() }, set: { viewModel.scheduledDate = $0 }), in: Date()...)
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
                                Picker("Hour", selection: Binding(get: { viewModel.reminderTime?.hour ?? 19 }, set: { viewModel.reminderTime = ReminderTime(hour: $0, minute: viewModel.reminderTime?.minute ?? 0) })) {
                                    ForEach(0..<24, id: \.self) { hour in
                                        Text("\(hour)").tag(hour)
                                    }
                                }
                                
                                Text("Minute")
                                Picker("Minute", selection: Binding(get: { viewModel.reminderTime?.minute ?? 0 }, set: { viewModel.reminderTime = ReminderTime(hour: viewModel.reminderTime?.hour ?? 19, minute: $0) })) {
                                    ForEach(Array(stride(from: 0, to: 60, by: 5)), id: \.self) { (minute: Int) in
                                        Text(minute < 10 ? "0\(minute)" : "\(minute)").tag(minute)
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
        // Use actual current user ID from auth provider
        let currentUid = "current_user_placeholder"  // TODO: Inject AppEnvironment and use environment.authProvider.currentUserUid
        
        var participantIds = viewModel.selectedParticipants
        // Ensure creator is included in participants
        if !participantIds.contains(currentUid) {
            participantIds.append(currentUid)
        }
        
        let tournament = Tournament(
            id: UUID().uuidString,
            participantIds: participantIds,
            title: viewModel.title.trimmingCharacters(in: .whitespaces),
            gameIds: viewModel.selectedGames.map { $0.id },
            coveredGameIds: [],
            status: .upcoming,
            scheduledDate: viewModel.scheduledDate,
            recurrence: viewModel.recurrence,
            reminderTime: viewModel.reminderTime,
            round: 1,
            history: [],
            createdBy: currentUid,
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
