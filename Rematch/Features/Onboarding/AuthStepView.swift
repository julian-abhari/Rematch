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
            title: isSignUp ? "Create Your Account" : "Welcome Back",
            subtitle: isSignUp ? "Takes about a minute." : "Sign in to pick up where you left off."
        ) {
            content
        } actions: {
            if showEmailForm {
                Button { Task { await handleEmailAuth() } } label: {
                    ActionLabel(isSignUp ? "Create Account" : "Sign In", loading: isLoading)
                }
                .primaryAction()
                .disabled(!canSubmit)
            }
            Button {
                withAnimation(.snappy) { mode = isSignUp ? .signIn : .signUp; errorMessage = nil }
            } label: {
                Text(isSignUp ? "Already have an account? **Sign in**" : "New here? **Create an account**")
                    .frame(minHeight: 44)
            }
            .buttonStyle(.borderless)
            .font(.subheadline)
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

    @ViewBuilder private var content: some View {
        Section {
            SignInWithAppleButton(isSignUp ? .signUp : .signIn,
                                  onRequest: handleAppleSignInRequest,
                                  onCompletion: handleAppleSignInCompletion)
                .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
                .frame(height: 50)
                .disabled(isLoading)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        } footer: {
            if let errorMessage, !showEmailForm { InlineMessage(text: errorMessage) }
        }

        if !showEmailForm {
            Section {
                Button {
                    withAnimation(.snappy) { showEmailForm = true }
                    focus = .email
                } label: {
                    Label("Continue with Email", systemImage: "envelope")
                }
            }
        } else {
            emailForm
        }
    }

    @ViewBuilder private var emailForm: some View {
        Section {
            TextField("Email", text: $email)
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.next)
                .focused($focus, equals: .email)
                .onSubmit { focus = .password }
        } header: {
            Text("Email")
        } footer: {
            if emailTouched && !emailValid && !email.isEmpty {
                InlineMessage(text: "Enter a valid email address.")
            }
        }
        .onChange(of: focus) { old, _ in
            if old == .email { emailTouched = true }
            if old == .password { passwordTouched = true }
        }

        Section {
            SecureField("Password", text: $password)
                .textContentType(isSignUp ? .newPassword : .password)
                .submitLabel(.go)
                .focused($focus, equals: .password)
                .onSubmit { if canSubmit { Task { await handleEmailAuth() } } }
        } header: {
            Text("Password")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if isSignUp {
                    if !password.isEmpty && !passwordValid {
                        InlineMessage(text: "At least 6 characters.", tint: Brand.warning, icon: "info.circle.fill")
                    } else {
                        Text("At least 6 characters.")
                    }
                }
                if let errorMessage { InlineMessage(text: errorMessage) }
            }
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
            let result = try await environment.authProvider.signInWithApple(credential: credential, fullName: fullName)
            if let name = result.suggestedName { suggestedName = name }
            await finishAuth(uid: result.uid, checkExisting: true)
        } catch let authError as AuthError {
            if case .unknown(let nsError) = authError, (nsError as NSError).code == 1002 { return }
            fail(authError.errorDescription ?? "Apple sign-in failed")
        } catch {
            fail(error.localizedDescription)
        }
    }
}
