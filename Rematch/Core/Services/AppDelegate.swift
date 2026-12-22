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
import FirebaseAuth
import FirebaseStorage

/// Firebase bootstrap. `configureFirebaseIfNeeded()` is idempotent and MUST run before anything touches
/// Auth/Firestore/Storage; `RematchApp.init` calls it before creating `AppEnvironment` (property
/// initializers and `@State` run before any `UIApplicationDelegate` callback, so a delegate alone is too late).
enum FirebaseBootstrap {
    static func configureFirebaseIfNeeded() {
        guard FirebaseApp.app() == nil else { return }
        FirebaseApp.configure()
        #if DEBUG
        if let emulator = EmulatorLaunchConfig.current {
            // Emulator runs: point every client at the emulators BEFORE first use, and keep nothing on disk
            // (memory cache) so state cannot leak between runs.
            let settings = FirestoreSettings()
            settings.cacheSettings = MemoryCacheSettings()
            settings.host = "\(emulator.sdkHost):\(emulator.firestorePort)"
            settings.isSSLEnabled = false
            Firestore.firestore().settings = settings
            Auth.auth().useEmulator(withHost: emulator.sdkHost, port: emulator.authPort)
            Storage.storage().useEmulator(withHost: emulator.sdkHost, port: emulator.storagePort)
            return
        }
        #endif
        // Enable Firestore offline persistence with proper cache settings
        let settings = FirestoreSettings()
        settings.cacheSettings = PersistentCacheSettings()
        Firestore.firestore().settings = settings
    }
}

#if DEBUG
/// DEBUG launch args: `-useEmulator [host]` (default localhost) and
/// `-emulatorPorts firestore=9181,auth=10581,storage=10681` (defaults: the Firebase CLI's 8080 / 9099 / 9199).
/// Absent flag = production behavior, untouched.
struct EmulatorLaunchConfig {
    let host: String
    let firestorePort: Int
    let authPort: Int
    let storagePort: Int

    /// "localhost" resolves to ::1 first on iOS while the emulators listen on 127.0.0.1.
    var sdkHost: String { host == "localhost" ? "127.0.0.1" : host }

    static let current: EmulatorLaunchConfig? = parse(CommandLine.arguments)

    static func parse(_ args: [String]) -> EmulatorLaunchConfig? {
        guard let i = args.firstIndex(of: "-useEmulator") else { return nil }
        var host = "localhost"
        if i + 1 < args.count, !args[i + 1].hasPrefix("-") { host = args[i + 1] }
        var ports = ["firestore": 8080, "auth": 9099, "storage": 9199]
        if let j = args.firstIndex(of: "-emulatorPorts"), j + 1 < args.count {
            for pair in args[j + 1].split(separator: ",") {
                let kv = pair.split(separator: "=")
                if kv.count == 2, let port = Int(kv[1]) { ports[String(kv[0])] = port }
            }
        }
        return EmulatorLaunchConfig(host: host, firestorePort: ports["firestore"]!, authPort: ports["auth"]!, storagePort: ports["storage"]!)
    }
}
#endif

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
