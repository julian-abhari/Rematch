//
//  AuthErrorMapping.swift
//  Rematch
//
//  Firebase-free auth error type and the single mapping function used by every
//  Firebase Auth call. Works on NSError shape only so it can be tested with swiftc
//  (see Tools/run-auth-tests.sh).
//
//  Firebase SDK 13.x error shape (verified in FirebaseAuth/Utilities/AuthErrorUtils.swift):
//  - Known server errors arrive as domain "FIRAuthErrorDomain" with a public code
//    (17006 operationNotAllowed, ...) and userInfo["FIRAuthErrorUserInfoNameKey"] = "ERROR_...".
//  - Server messages the SDK does not know (e.g. CONFIGURATION_NOT_FOUND) arrive as
//    FIRAuthErrorDomain 17999 (internalError). NSUnderlyingError is a
//    "FIRAuthInternalErrorDomain" error whose userInfo["FIRAuthErrorUserInfoDeserializedResponseKey"]
//    is the server's error dictionary, e.g. ["message": "CONFIGURATION_NOT_FOUND", "code": 400].
//

import Foundation

enum AuthError: LocalizedError {
    case invalidEmail
    case weakPassword
    case emailAlreadyInUse
    case wrongPassword
    case userNotFound
    case operationNotAllowed
    case configurationNotFound
    case networkError
    case requiresRecentLogin
    case invalidCredential
    case tooManyRequests
    case userDisabled
    case notImplemented(String)
    case unknown(Error)

    var errorDescription: String? {
        switch self {
        case .invalidEmail: "The email address is badly formatted."
        case .weakPassword: "The password is too weak. Please use at least 6 characters."
        case .emailAlreadyInUse: "This email is already registered. Try signing in instead."
        case .wrongPassword: "Incorrect password. Please try again."
        case .userNotFound: "No account found for this email. Create an account first."
        case .operationNotAllowed, .configurationNotFound: "This sign-in method is not set up yet."
        case .networkError: "Network error. Please check your connection and try again."
        case .requiresRecentLogin: "For security, please confirm it's you and try again."
        case .invalidCredential: "Email or password is incorrect."
        case .tooManyRequests: "Too many attempts. Please wait a few minutes and try again."
        case .userDisabled: "This account has been disabled. Contact support if you think this is a mistake."
        case .notImplemented(let message): message
        case .unknown(let error): "Sign-in failed (error \(AuthError.codeLabel(for: error))). Please try again."
        }
    }

    // MARK: - Shared mapping

    static let firebaseDomain = "FIRAuthErrorDomain"
    private static let nameKey = "FIRAuthErrorUserInfoNameKey"

    /// The one place Firebase Auth errors become AuthError. Call from every Auth call site.
    static func map(_ error: Error) -> AuthError {
        if let already = error as? AuthError { return already }
        let ns = error as NSError
        debugLog(ns)

        if ns.domain == firebaseDomain {
            // Server messages the SDK has no public code for hide inside internalError
            if containsServerMessage("CONFIGURATION_NOT_FOUND", in: ns) { return .configurationNotFound }
            if containsServerMessage("OPERATION_NOT_ALLOWED", in: ns) { return .operationNotAllowed }
            switch ns.code {
            case 17004: return .invalidCredential
            case 17005: return .userDisabled
            case 17006: return .operationNotAllowed
            case 17007: return .emailAlreadyInUse
            case 17008: return .invalidEmail
            case 17009: return .wrongPassword
            case 17010: return .tooManyRequests
            case 17011: return .userNotFound
            case 17014: return .requiresRecentLogin
            case 17020: return .networkError
            case 17026: return .weakPassword
            default: break
            }
        }
        return .unknown(error)
    }

    /// Short code for user-facing text: the SDK's error name when present, else domain-less number.
    static func codeLabel(for error: Error) -> String {
        let ns = error as NSError
        if let name = ns.userInfo[nameKey] as? String { return "\(ns.code), \(name)" }
        return "\(ns.code)"
    }

    /// Depth-limited scan of userInfo (strings, dictionaries, Data, underlying errors) for a server message.
    private static func containsServerMessage(_ message: String, in error: NSError, depth: Int = 0) -> Bool {
        guard depth < 4 else { return false }
        for (key, value) in error.userInfo {
            if key == NSUnderlyingErrorKey, let inner = value as? NSError {
                if containsServerMessage(message, in: inner, depth: depth + 1) { return true }
            } else if valueContains(message, value, depth: depth) {
                return true
            }
        }
        return false
    }

    private static func valueContains(_ message: String, _ value: Any, depth: Int) -> Bool {
        switch value {
        case let s as String: return s.contains(message)
        case let d as Data: return String(decoding: d.prefix(4096), as: UTF8.self).contains(message)
        case let dict as [AnyHashable: Any]:
            return dict.values.contains { valueContains(message, $0, depth: depth) }
        case let arr as [Any]:
            return arr.contains { valueContains(message, $0, depth: depth) }
        case let e as NSError where depth < 4:
            return containsServerMessage(message, in: e, depth: depth + 1)
        default: return false
        }
    }

    /// DEBUG only. Logs error identity, never userInfo values wholesale (could hold email) or credentials.
    private static func debugLog(_ ns: NSError) {
        #if DEBUG
        let name = ns.userInfo[nameKey] as? String ?? "-"
        var line = "[Auth] domain=\(ns.domain) code=\(ns.code) name=\(name)"
        var inner = ns.userInfo[NSUnderlyingErrorKey] as? NSError
        while let e = inner {
            line += " underlying=(domain=\(e.domain) code=\(e.code))"
            if let resp = e.userInfo["FIRAuthErrorUserInfoDeserializedResponseKey"] as? [AnyHashable: Any],
               let msg = resp["message"] as? String {
                line += " serverMessage=\(msg)"
            }
            inner = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        print(line)
        #endif
    }
}
