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

/// AppDelegate to configure Firebase and enable offline persistence
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Configure Firebase FIRST before any Firestore/Auth access
        FirebaseApp.configure()
        
        // Enable Firestore offline persistence with proper cache settings
        let settings = FirestoreSettings()
        settings.cacheSettings = PersistentCacheSettings()
        Firestore.firestore().settings = settings
        
        return true
    }
}
