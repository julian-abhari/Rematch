//
//  AuthStepView.swift
//  Rematch
//
//  Account step: Sign in with Apple + email/password (sign up or sign in).
//

import SwiftUI
import FirebaseAuth
import AuthenticationServices

struct AuthStepView: View {
    let environment: AppEnvironment
    @Binding var mode: AuthMode
    @Binding var suggestedName: String
    /// Called after a successful auth. `true` = the account already finished onboarding.
    let onAuthenticated: (_ alreadyComplete: Bool) -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var showEmailForm = false
    @State private var email = ""
    @State private var password = ""
    @State private var errorMessage: String?
    @State private var isLoading = false
    @State private var appleNonce: String?
    @State private var successTick = 0
    @State private var errorTick = 0
    @State private var emailTouched = false
    @State private var passwordTouched = false
    @FocusState private var focus: Field?
    private enum Field { case email, password }

    private var isSignUp: Bool { mode == .signUp }
    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var emailValid: Bool {
        trimmedEmail.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]{2,}$"#, options: .regularExpression) != nil
    }
    private var passwordValid: Bool { password.count >= 6 }
    private var canSubmit: Bool { emailValid && passwordValid && !isLoading }

    var body: some View {
        StepScaffold(
            title: isSignUp ? "Create your account" : "Welcome back",
            subtitle: isSignUp ? "Takes about a minute. No spam, ever." : "Sign in to pick up where you left off."
        ) {
            content
        } actions: {
            if showEmailForm {
                Button { Task { await handleEmailAuth() } } label: {
                    PillLabel(title: isSignUp ? "Create account" : "Sign in", loading: isLoading)
                }
                .buttonStyle(.pill)
                .disabled(!canSubmit)
            }
            Button {
                withAnimation(.snappy) { mode = isSignUp ? .signIn : .signUp; errorMessage = nil }
            } label: {
                Text(isSignUp ? "Already have an account? **Sign in**" : "New here? **Create an account**")
            }
            .buttonStyle(TextLinkStyle())
        }
        .sensoryFeedback(.success, trigger: successTick)
        .sensoryFeedback(.error, trigger: errorTick)
        .onAppear {
            #if DEBUG
            if DebugLaunch.has("-authEmail") { showEmailForm = true }
            if DebugLaunch.has("-authError") { showEmailForm = true; email = "maya@"; emailTouched = true; errorMessage = AuthError.wrongPassword.errorDescription }
            #endif
        }
    }

    // MARK: Content

    private var content: some View {
        VStack(spacing: 16) {
            SignInWithAppleButton(isSignUp ? .signUp : .signIn,
                                  onRequest: handleAppleSignInRequest,
                                  onCompletion: handleAppleSignInCompletion)
                .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
                .frame(height: PillButtonStyle.height)
                .clipShape(Capsule(style: .continuous))
                .shadow(color: .black.opacity(0.15), radius: 12, y: 6)
                .disabled(isLoading)

            if !showEmailForm {
                HStack(spacing: 12) {
                    Rectangle().fill(.primary.opacity(0.12)).frame(height: 1)
                    Text("or").font(.system(.footnote, design: .rounded)).foregroundStyle(.secondary)
                    Rectangle().fill(.primary.opacity(0.12)).frame(height: 1)
                }
                Button {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { showEmailForm = true }
                    focus = .email
                } label: {
                    Label("Continue with email", systemImage: "envelope.fill")
                }
                .buttonStyle(OutlinePillStyle())
            } else {
                emailForm.transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            if let errorMessage, !showEmailForm {
                InlineMessage(text: errorMessage)
            }
        }
    }

    private var emailForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Rectangle().fill(.primary.opacity(0.12)).frame(height: 1)
                Text("or use email").font(.system(.footnote, design: .rounded)).foregroundStyle(.secondary)
                Rectangle().fill(.primary.opacity(0.12)).frame(height: 1)
            }

            VStack(alignment: .leading, spacing: 8) {
                TextField("Email", text: $email)
                    .keyboardType(.emailAddress)
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .focused($focus, equals: .email)
                    .onSubmit { focus = .password }
                    .fieldChrome(focused: focus == .email, invalid: emailTouched && !emailValid && !email.isEmpty)
                if emailTouched && !emailValid && !email.isEmpty {
                    InlineMessage(text: "Enter a valid email address.")
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SecureField("Password", text: $password)
                    .textContentType(isSignUp ? .newPassword : .password)
                    .submitLabel(.go)
                    .focused($focus, equals: .password)
                    .onSubmit { if canSubmit { Task { await handleEmailAuth() } } }
                    .fieldChrome(focused: focus == .password, invalid: passwordTouched && !passwordValid && !password.isEmpty)
                if isSignUp && !password.isEmpty && !passwordValid {
                    InlineMessage(text: "At least 6 characters.", tint: .orange, icon: "info.circle.fill")
                } else if isSignUp {
                    Text("At least 6 characters.")
                        .font(.system(.footnote, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }

            if let errorMessage { InlineMessage(text: errorMessage) }
        }
        .animation(.snappy, value: errorMessage)
        .onChange(of: focus) { old, _ in
            if old == .email { emailTouched = true }
            if old == .password { passwordTouched = true }
        }
    }

    // MARK: Email auth

    private func handleEmailAuth() async {
        emailTouched = true; passwordTouched = true
        guard canSubmit else { return }
        focus = nil
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let uid: String
            if isSignUp {
                uid = try await environment.authProvider.createUserWithEmail(email: trimmedEmail, password: password, displayName: nil)
            } else {
                uid = try await environment.authProvider.signInWithEmail(email: trimmedEmail, password: password)
            }
            await finishAuth(uid: uid, checkExisting: !isSignUp)
        } catch let authError as AuthError {
            fail(authError.errorDescription ?? "Authentication failed")
        } catch {
            fail(error.localizedDescription)
        }
    }

    /// Sign-in to an account that already finished onboarding goes straight to Home;
    /// everything else continues to the profile step.
    private func finishAuth(uid: String, checkExisting: Bool) async {
        var complete = false
        if checkExisting, let user = try? await environment.userRepository.getUser(uid: uid) {
            complete = user.onboardingComplete
        }
        environment.refreshAuth()
        successTick += 1
        onAuthenticated(complete)
    }

    private func fail(_ message: String) {
        withAnimation(.snappy) { errorMessage = message }
        errorTick += 1
    }

    // MARK: Sign in with Apple

    private func handleAppleSignInRequest(_ request: ASAuthorizationAppleIDRequest) {
        appleNonce = environment.authProvider.generateNonce()
        request.requestedScopes = [.email, .fullName]
        if let rawNonce = appleNonce {
            request.nonce = environment.authProvider.hashNonce(rawNonce)
        }
    }

    private func handleAppleSignInCompletion(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            guard let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                fail("Invalid credential from Apple"); return
            }
            guard let identityToken = appleIDCredential.identityToken,
                  let idTokenString = String(data: identityToken, encoding: .utf8) else {
                fail("Failed to decode identity token"); return
            }
            guard let rawNonce = appleNonce else {
                fail("Missing nonce for Firebase credential"); return
            }
            let credential = environment.authProvider.createAppleCredential(idToken: idTokenString, rawNonce: rawNonce)
            Task { await handleAppleFirebaseSignIn(credential: credential, fullName: appleIDCredential.fullName) }

        case .failure(let error):
            // User cancelled: no message
            if let authorizationError = error as? ASAuthorizationError, authorizationError.code == .canceled { return }
            fail(error.localizedDescription)
        }
    }

    private func handleAppleFirebaseSignIn(credential: OAuthCredential, fullName: PersonNameComponents?) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let result = try await Auth.auth().signIn(with: credential)

            // Apple only sends fullName on first sign-in
            if let name = fullName, let givenName = name.givenName,
               !givenName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let displayName = "\(givenName) \(name.familyName ?? "")".trimmingCharacters(in: .whitespacesAndNewlines)
                suggestedName = displayName
                guard let user = Auth.auth().currentUser else {
                    throw AuthError.unknown(NSError(domain: "Auth", code: -1, userInfo: [NSLocalizedDescriptionKey: "No user after sign-in"]))
                }
                let profileChangeRequest = user.createProfileChangeRequest()
                profileChangeRequest.displayName = displayName
                try await profileChangeRequest.commitChanges()
            } else if let existing = result.user.displayName, !existing.isEmpty {
                suggestedName = existing
            }

            await finishAuth(uid: result.user.uid, checkExisting: true)
        } catch let authError as AuthError {
            if case .unknown(let nsError) = authError, (nsError as NSError).code == 1002 { return }
            fail(authError.errorDescription ?? "Apple sign-in failed")
        } catch {
            fail(error.localizedDescription)
        }
    }
}
