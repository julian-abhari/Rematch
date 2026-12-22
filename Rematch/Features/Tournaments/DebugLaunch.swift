//
//  DebugLaunch.swift
//  Rematch
//
//  DEBUG-only launch arguments used to drive screenshots/walkthroughs without UI automation.
//  e.g. -useInMemory -signedIn -openTab tournaments -openCreateTournament -prefillCreate
//

#if DEBUG
import Foundation

enum DebugLaunch {
    static func has(_ flag: String) -> Bool { CommandLine.arguments.contains(flag) }
    
    static func value(for flag: String) -> String? {
        guard let i = CommandLine.arguments.firstIndex(of: flag), i + 1 < CommandLine.arguments.count else { return nil }
        return CommandLine.arguments[i + 1]
    }
}
#endif
