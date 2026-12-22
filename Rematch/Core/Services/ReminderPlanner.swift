//
//  ReminderPlanner.swift
//  Rematch
//
//  Pure, testable reminder planning for tournaments (Foundation only).
//  Reminders are "floating": built from wall-clock components with NO time zone,
//  so a 7:00 PM reminder stays 7:00 PM local across DST changes and travel.
//

import Foundation

struct ReminderPlan: Equatable {
    /// year/month/day/hour/minute in the device's local wall-clock time.
    var components: DateComponents
}

enum ReminderPlanner {
    /// Returns the next reminder to schedule for a tournament, or nil when none should exist.
    /// - Completed tournaments never have a reminder.
    /// - A tournament needs a `reminderTime` to be reminded.
    /// - A past one-off date yields nil; a past recurring date rolls forward to the next occurrence.
    static func plan(for tournament: Tournament, now: Date = Date(), calendar: Calendar = .current) -> ReminderPlan? {
        guard tournament.status != .completed, let time = tournament.reminderTime else { return nil }
        
        func at(_ day: Date) -> Date? {
            calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day)
        }
        
        var target: Date?
        if let scheduled = tournament.scheduledDate {
            target = at(scheduled)
        } else if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) {
            target = at(tomorrow)
        }
        guard var fire = target else { return nil }
        
        if fire <= now {
            guard tournament.recurrence != .none else { return nil }
            fire = nextOccurrence(after: now, of: fire, recurrence: tournament.recurrence, time: time, calendar: calendar) ?? fire
            if fire <= now { return nil }
        }
        
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
        var floating = DateComponents()
        floating.year = parts.year
        floating.month = parts.month
        floating.day = parts.day
        floating.hour = parts.hour
        floating.minute = parts.minute
        return ReminderPlan(components: floating)
    }
    
    private static func nextOccurrence(after now: Date, of anchor: Date, recurrence: Recurrence,
                                       time: ReminderTime, calendar: Calendar) -> Date? {
        var pattern = DateComponents()
        pattern.hour = time.hour
        pattern.minute = time.minute
        pattern.second = 0
        switch recurrence {
        case .daily:
            break
        case .weekly:
            pattern.weekday = calendar.component(.weekday, from: anchor)
        case .monthly:
            pattern.day = calendar.component(.day, from: anchor)
        case .none:
            return nil
        }
        return calendar.nextDate(after: now, matching: pattern, matchingPolicy: .nextTimePreservingSmallerComponents)
    }
    
    /// Upcoming reminders to schedule: the next occurrence plus (for recurring tournaments)
    /// a few more, so a weekly tournament still reminds when the app is not opened between rounds.
    /// Later occurrences step from the FIRST fire (no month-end drift) and are scheduled as floating
    /// wall-clock times like the first one.
    static func plans(for tournament: Tournament, now: Date = Date(), calendar: Calendar = .current) -> [ReminderPlan] {
        guard let first = plan(for: tournament, now: now, calendar: calendar),
              let firstDate = calendar.date(from: first.components) else { return [] }
        let component: Calendar.Component
        let count: Int
        switch tournament.recurrence {
        case .none: return [first]
        case .daily: component = .day; count = 7
        case .weekly: component = .weekOfYear; count = 4
        case .monthly: component = .month; count = 3
        }
        var plans = [first]
        for step in 1..<count {
            guard let date = calendar.date(byAdding: component, value: step, to: firstDate) else { break }
            let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            plans.append(ReminderPlan(components: c))
        }
        return plans
    }
}
