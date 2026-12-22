// Tests for AuthError.map. Built by Tools/run-auth-tests.sh against the real AuthErrorMapping.swift.
import Foundation

var failures = 0
func check(_ cond: Bool, _ name: String) {
    if cond { print("PASS \(name)") } else { print("FAIL \(name)"); failures += 1 }
}
func fb(_ code: Int, name: String? = nil, userInfo: [String: Any] = [:]) -> NSError {
    var ui = userInfo
    if let name { ui["FIRAuthErrorUserInfoNameKey"] = name }
    return NSError(domain: "FIRAuthErrorDomain", code: code, userInfo: ui)
}
/// Mirrors the SDK's shape for an unknown server message: internalError wrapping an internal-domain error.
func internalWith(serverMessage: String) -> NSError {
    let http = NSError(domain: "NSURLErrorDomain", code: -1011, userInfo: nil)
    let inner = NSError(domain: "FIRAuthInternalErrorDomain", code: 3, userInfo: [
        "FIRAuthErrorUserInfoDeserializedResponseKey": ["code": 400, "message": serverMessage] as [String: Any],
        NSUnderlyingErrorKey: http,
    ])
    return fb(17999, name: "ERROR_INTERNAL_ERROR", userInfo: [NSUnderlyingErrorKey: inner])
}
func isCase(_ e: AuthError, _ f: (AuthError) -> Bool) -> Bool { f(e) }

// Configuration missing
let cfg = AuthError.map(internalWith(serverMessage: "CONFIGURATION_NOT_FOUND"))
check(isCase(cfg) { if case .configurationNotFound = $0 { true } else { false } }, "CONFIGURATION_NOT_FOUND nested -> configurationNotFound")
check(cfg.errorDescription == "This sign-in method is not set up yet.", "configurationNotFound message")

// Raw response Data variant (unexpectedResponse path)
let dataErr = fb(17999, userInfo: [NSUnderlyingErrorKey: NSError(domain: "FIRAuthInternalErrorDomain", code: 2,
    userInfo: ["FIRAuthErrorUserInfoDataKey": Data("{\"error\":{\"message\":\"CONFIGURATION_NOT_FOUND\"}}".utf8)])])
check(isCase(AuthError.map(dataErr)) { if case .configurationNotFound = $0 { true } else { false } }, "CONFIGURATION_NOT_FOUND in Data")

// operationNotAllowed, by code and by nested message
let op = AuthError.map(fb(17006, name: "ERROR_OPERATION_NOT_ALLOWED"))
check(isCase(op) { if case .operationNotAllowed = $0 { true } else { false } }, "17006 -> operationNotAllowed")
check(op.errorDescription == "This sign-in method is not set up yet.", "operationNotAllowed message")
check(isCase(AuthError.map(internalWith(serverMessage: "OPERATION_NOT_ALLOWED"))) { if case .operationNotAllowed = $0 { true } else { false } }, "OPERATION_NOT_ALLOWED nested")

// Known codes
let table: [(Int, String, (AuthError) -> Bool)] = [
    (17004, "invalidCredential", { if case .invalidCredential = $0 { true } else { false } }),
    (17005, "userDisabled", { if case .userDisabled = $0 { true } else { false } }),
    (17007, "emailAlreadyInUse", { if case .emailAlreadyInUse = $0 { true } else { false } }),
    (17008, "invalidEmail", { if case .invalidEmail = $0 { true } else { false } }),
    (17009, "wrongPassword", { if case .wrongPassword = $0 { true } else { false } }),
    (17010, "tooManyRequests", { if case .tooManyRequests = $0 { true } else { false } }),
    (17011, "userNotFound", { if case .userNotFound = $0 { true } else { false } }),
    (17014, "requiresRecentLogin", { if case .requiresRecentLogin = $0 { true } else { false } }),
    (17020, "networkError", { if case .networkError = $0 { true } else { false } }),
    (17026, "weakPassword", { if case .weakPassword = $0 { true } else { false } }),
]
for (code, name, f) in table { check(f(AuthError.map(fb(code))), "\(code) -> \(name)") }

// Unknown: friendly message includes the code; original error preserved
let unk = AuthError.map(internalWith(serverMessage: "SOMETHING_ELSE"))
check(unk.errorDescription == "Sign-in failed (error 17999, ERROR_INTERNAL_ERROR). Please try again.", "unknown internalError message has code")
let apple = NSError(domain: "com.apple.AuthenticationServices.AuthorizationError", code: 1002)
if case .unknown(let e) = AuthError.map(apple) { check((e as NSError).code == 1002, "non-Firebase error preserved as unknown (Apple cancel 1002)") }
else { check(false, "non-Firebase error preserved as unknown") }
check(AuthError.map(NSError(domain: "FIRAuthErrorDomain", code: 17006)).errorDescription != nil, "no name key still works")

// Idempotent
check(isCase(AuthError.map(AuthError.wrongPassword)) { if case .wrongPassword = $0 { true } else { false } }, "AuthError passes through")

print(failures == 0 ? "ALL AUTH TESTS PASSED" : "\(failures) FAILED")
exit(failures == 0 ? 0 : 1)
