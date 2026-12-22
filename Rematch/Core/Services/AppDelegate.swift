//
//  AppDelegate.swift
//  Rematch
//
//  AppDelegate for Firebase initialization and offline persistence
//

import Foundation
import SwiftUI
import FirebaseCore
import FirebaseFirestore

/// Firebase bootstrap. `configureFirebaseIfNeeded()` is idempotent and MUST run before anything touches
/// Auth/Firestore/Storage; `RematchApp.init` calls it before creating `AppEnvironment` (property
/// initializers and `@State` run before any `UIApplicationDelegate` callback, so a delegate alone is too late).
enum FirebaseBootstrap {
    static func configureFirebaseIfNeeded() {
        guard FirebaseApp.app() == nil else { return }
        FirebaseApp.configure()
        // Enable Firestore offline persistence with proper cache settings
        let settings = FirestoreSettings()
        settings.cacheSettings = PersistentCacheSettings()
        Firestore.firestore().settings = settings
    }
}

/// Kept for future push/notification delegate work; Firebase itself is configured by `FirebaseBootstrap`.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        if !CommandLine.arguments.contains("-useInMemory") { FirebaseBootstrap.configureFirebaseIfNeeded() }
        return true
    }
}
