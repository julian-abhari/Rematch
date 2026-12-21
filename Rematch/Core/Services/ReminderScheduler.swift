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
        // Cancel existing reminder first (in case of reschedule)
        await cancelReminders(for: tournament.id)
        
        // Determine trigger date/time
        let triggerDate = calculateTriggerDate(for: tournament)
        guard triggerDate > Date() else { return }  // Don't schedule past reminders
        
        // Create notification content
        let content = UNMutableNotificationContent()
        content.title = "Tournament Reminder"
        content.body = "It's time for \(tournament.title)!"
        content.sound = .default
        
        // Create date trigger
        let triggerDateComponents = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: triggerDate
        )
        let trigger = UNCalendarNotificationTrigger(dateMatching: triggerDateComponents, repeats: false)
        
        // Create notification request
        let request = UNNotificationRequest(
            identifier: Self.notificationIdentifier(for: tournament.id),
            content: content,
            trigger: trigger
        )
        
        // Schedule the notification
        try await center.add(request)
    }
    
    /// Calculate when the reminder should trigger based on tournament settings
    private func calculateTriggerDate(for tournament: Tournament) -> Date {
        // Use reminderTime if set, otherwise default to 6 PM
        let hour = tournament.reminderTime?.hour ?? 18
        let minute = tournament.reminderTime?.minute ?? 0
        
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        
        // Use scheduledDate if available, otherwise default to tomorrow
        let baseDate: Date
        if let scheduledDate = tournament.scheduledDate {
            baseDate = scheduledDate
        } else {
            // Default to tomorrow for upcoming tournaments without a date
            baseDate = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        }
        
        // Combine base date with reminder time
        var calendar = Calendar.current
        var resultComponents = calendar.dateComponents([.year, .month, .day], from: baseDate)
        resultComponents.hour = hour
        resultComponents.minute = minute
        
        return calendar.date(from: resultComponents) ?? baseDate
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
