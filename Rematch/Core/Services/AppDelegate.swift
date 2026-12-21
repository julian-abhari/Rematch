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
    let appEnvironment = AppEnvironment(useInMemory: false)
    
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Configure Firebase
        FirebaseApp.configure()
        
        // Enable Firestore offline persistence (default settings)
        let settings = FirestoreSettings()
        settings.isPersistenceEnabled = true
        Firestore.firestore().settings = settings
        
        return true
    }
}
