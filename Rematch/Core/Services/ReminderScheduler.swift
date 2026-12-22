//
//  ReminderScheduler.swift
//  Rematch
//
//  Local notification scheduling for tournament reminders
//

import Foundation
import UserNotifications

/// Protocol for reminder scheduling - enables testing and mocking
protocol ReminderSchedulerProtocol {
    /// Request notification permissions from the user
    func requestPermissions() async -> Bool
    
    /// Schedule a reminder for a tournament
    func scheduleReminder(for tournament: Tournament) async throws
    
    /// Cancel all reminders for a specific tournament
    func cancelReminders(for tournamentId: String) async
    
    /// Cancel all reminders for a user
    func cancelAllReminders() async
    
    /// Tournament ids that currently have a pending reminder
    func pendingTournamentIds() async -> Set<String>
}

/// Reminder scheduler using UNUserNotificationCenter
final class ReminderScheduler: ReminderSchedulerProtocol {
    private let center = UNUserNotificationCenter.current()
    
    // MARK: - Notification Identifiers
    
    /// Generate a unique notification identifier for a tournament
    static func notificationIdentifier(for tournamentId: String) -> String {
        "tournament_reminder_\(tournamentId)"
    }
    
    // MARK: - Permission Request
    
    func requestPermissions() async -> Bool {
        do {
            let authorized = try await center.requestAuthorization(options: [.alert, .sound])
            return authorized
        } catch {
            print("Failed to request notification permissions: \(error)")
            return false
        }
    }
    
    // MARK: - Scheduling
    
    func scheduleReminder(for tournament: Tournament) async throws {
        // Always replace any existing reminder for this tournament.
        await cancelReminders(for: tournament.id)
        
        guard let plan = ReminderPlanner.plan(for: tournament) else { return }
        
        let content = UNMutableNotificationContent()
        content.title = tournament.title
        content.body = "Game time! Round \(tournament.round) of \(tournament.title) is ready."
        content.sound = .default
        content.userInfo = ["tournamentId": tournament.id]
        
        // Floating (no time zone) wall-clock trigger: DST and travel safe.
        let trigger = UNCalendarNotificationTrigger(dateMatching: plan.components, repeats: false)
        let request = UNNotificationRequest(
            identifier: Self.notificationIdentifier(for: tournament.id),
            content: content,
            trigger: trigger
        )
        try await center.add(request)
    }
    
    // MARK: - Cancellation
    
    func cancelReminders(for tournamentId: String) async {
        center.removePendingNotificationRequests(withIdentifiers: [
            Self.notificationIdentifier(for: tournamentId)
        ])
    }
    
    func cancelAllReminders() async {
        center.removeAllPendingNotificationRequests()
    }
    
    func pendingTournamentIds() async -> Set<String> {
        let prefix = "tournament_reminder_"
        let pending = await center.pendingNotificationRequests()
        return Set(pending.compactMap { $0.identifier.hasPrefix(prefix) ? String($0.identifier.dropFirst(prefix.count)) : nil })
    }
}

/// Keeps this device's reminders in sync with the tournaments it can see.
/// Reminders are per device (PRD): each device calls `reconcile` after loading tournaments,
/// so re-armed rounds created on another device still get a reminder here,
/// and completed or deleted tournaments lose theirs.
struct TournamentReminderCoordinator {
    let scheduler: ReminderSchedulerProtocol
    
    init(scheduler: ReminderSchedulerProtocol = ReminderScheduler()) {
        self.scheduler = scheduler
    }
    
    func reconcile(visible tournaments: [Tournament]) async {
        let visibleIds = Set(tournaments.map(\.id))
        for tournament in tournaments {
            if tournament.status == .completed || tournament.reminderTime == nil {
                await scheduler.cancelReminders(for: tournament.id)
            } else {
                try? await scheduler.scheduleReminder(for: tournament)
            }
        }
        // Deleted tournaments: cancel anything pending that is no longer visible.
        for stale in await scheduler.pendingTournamentIds().subtracting(visibleIds) {
            await scheduler.cancelReminders(for: stale)
        }
    }
    
    func tournamentDeleted(_ id: String) async { await scheduler.cancelReminders(for: id) }
}

// MARK: - Recurrence Helper Extensions

extension Tournament {
    /// Calculate the next occurrence date based on recurrence pattern
    func nextOccurrenceDate() -> Date? {
        guard let baseDate = scheduledDate else { return nil }
        
        switch recurrence {
        case .daily:
            return Calendar.current.date(byAdding: .day, value: 1, to: baseDate)
        case .weekly:
            return Calendar.current.date(byAdding: .weekOfYear, value: 1, to: baseDate)
        case .monthly:
            return Calendar.current.date(byAdding: .month, value: 1, to: baseDate)
        case .none:
            return scheduledDate
        }
    }
}
