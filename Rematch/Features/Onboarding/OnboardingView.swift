//
//  OnboardingView.swift
//  Rematch
//
//  Onboarding flow with Firebase Auth (M1)
//

import SwiftUI
import FirebaseAuth
import AuthenticationServices
import Observation

struct OnboardingView: View {
    @State private var step = OnboardingStep.welcome
    @ObservedObject var environment: AppEnvironment
    @State private var avatarConfig: AvatarConfig = AvatarConfig()
    
    var body: some View {
        NavigationStack {
            switch step {
            case .welcome:
                WelcomeView(step: $step)
            case .auth:
                AuthView(step: $step, environment: environment)
            case .avatar:
                AvatarBuilderView(step: $step, avatarConfig: $avatarConfig, environment: environment)
            case .userTag:
                UserTagView(step: $step, avatarConfig: avatarConfig, environment: environment)
            case .done:
                OnboardingCompleteView()
            }
        }
    }
}

// MARK: - Onboarding Steps

enum OnboardingStep {
    case welcome
    case auth
    case avatar
    case userTag
    case done
}

// MARK: - Welcome View

struct WelcomeView: View {
    @Binding var step: OnboardingStep
    
    var body: some View {
        VStack(spacing: 32) {
            DinoAvatarView(config: AvatarConfig(), size: 120)
            
            Text("Welcome to Rematch!")
                .font(.largeTitle)
                .fontWeight(.bold)
            
            Text("Keep score. Stay extinct-ion free.")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            
            Spacer()
            
            Button("Get Started") {
                step = .auth
            }
            .font(.headline)
            .foregroundColor(.white)
            .padding(.horizontal, 32)
            .padding(.vertical, 16)
            .background(Color.accentColor)
            .cornerRadius(12)
            
            Spacer()
        }
        .padding()
    }
}

// MARK: - Auth View

struct AuthView: View {
    @Binding var step: OnboardingStep
    @State private var email = ""
    @State private var password = ""
    @State private var isSignUp = false
    @State private var errorMessage: String?
    @State private var isLoading = false
    
    let environment: AppEnvironment
    
    // Sign in with Apple state
    @State private var appleNonce: String? = nil
    
    var body: some View {
        VStack(spacing: 24) {
            Text(isSignUp ? "Create Account" : "Sign In")
                .font(.title2)
                .fontWeight(.bold)
            
            VStack(spacing: 16) {
                TextField("Email", text: $email)
                    .autocapitalization(.none)
                    .keyboardType(.emailAddress)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                
                SecureField("Password", text: $password)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                
                if let errorMessage = errorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }
            
            Button(action: {
                Task { await handleAuth() }
            }) {
                HStack {
                    if isLoading {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Text(isSignUp ? "Create Account" : "Sign In")
                    }
                }
                .font(.headline)
                .foregroundColor(.white)
                .padding(.horizontal, 32)
                .padding(.vertical, 16)
                .background(Color.accentColor)
                .cornerRadius(12)
            }
            .disabled(isLoading || email.isEmpty || password.isEmpty)
            
            Button(action: {
                isSignUp.toggle()
                errorMessage = nil
            }) {
                Text(isSignUp ? "Already have an account? Sign In" : "Don't have an account? Sign Up")
                    .font(.subheadline)
                    .foregroundColor(.accentColor)
            }
            
            Divider()
            
            // Sign in with Apple button - full implementation
            SignInWithAppleButton(.signIn,
                                  onRequest: { request in
                handleAppleSignInRequest(request)
            },
                                  onCompletion: handleAppleSignInCompletion)
            .font(.headline)
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
            .padding(.vertical, 16)
            .background(Color.black)
            .cornerRadius(12)
            
            Spacer()
        }
        .padding()
    }
    
    private func handleAuth() async {
        isLoading = true
        errorMessage = nil
        
        do {
            let uid: String
            
            if isSignUp {
                uid = try await environment.authState.createAccountWithEmail(
                    email: email,
                    password: password
                )
            } else {
                uid = try await environment.authState.signInWithEmail(
                    email: email,
                    password: password
                )
            }
            
            // Proceed to avatar step
            step = .avatar
            
        } catch let authError as AuthError {
            errorMessage = authError.errorDescription ?? "Authentication failed"
        } catch {
            errorMessage = error.localizedDescription
        }
        
        isLoading = false
    }
    
    // MARK: - Sign in with Apple
    
    private func handleAppleSignInRequest(_ request: ASAuthorizationAppleIDRequest) {
        // Generate and store raw nonce
        appleNonce = environment.authState.generateNonce()
        
        // Configure request with scopes and hashed nonce
        request.requestedScopes = [.email, .fullName]
        if let rawNonce = appleNonce {
            request.nonce = environment.authState.hashNonce(rawNonce)
        }
    }
    
    private func handleAppleSignInCompletion(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            guard let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                errorMessage = "Invalid credential from Apple"
                return
            }
            
            // Get identity token and decode to String
            guard let identityToken = appleIDCredential.identityToken,
                  let idTokenString = String(data: identityToken, encoding: .utf8) else {
                errorMessage = "Failed to decode identity token"
                return
            }
            
            // Get raw nonce and create Firebase credential
            guard let rawNonce = appleNonce else {
                errorMessage = "Missing nonce for Firebase credential"
                return
            }
            
            let credential = environment.authState.createAppleCredential(
                idToken: idTokenString,
                rawNonce: rawNonce
            )
            
            // Sign in to Firebase
            Task {
                await handleAppleFirebaseSignIn(credential: credential, fullName: appleIDCredential.fullName)
            }
            
        case .failure(let error):
            errorMessage = error.localizedDescription
        }
    }
    
    private func handleAppleFirebaseSignIn(credential: OAuthCredential, fullName: PersonNameComponents?) {
        isLoading = true
        errorMessage = nil
        
        Task {
            do {
                let result = try await Auth.auth().signIn(with: credential)
                let uid = result.user.uid
                
                // Proceed to avatar step (Apple only sends fullName on first sign-in)
                step = .avatar
                
            } catch let authError as AuthError {
                errorMessage = authError.errorDescription ?? "Apple sign-in failed"
            } catch let error as AuthErrorCode {
                errorMessage = AuthError(fromAuthCode: error).errorDescription ?? "Apple sign-in failed"
            } catch {
                errorMessage = error.localizedDescription
            }
            
            isLoading = false
        }
    }
}

// MARK: - Avatar Builder View

struct AvatarBuilderView: View {
    @Binding var step: OnboardingStep
    @Binding var avatarConfig: AvatarConfig
    
    let environment: AppEnvironment
    
    var body: some View {
        VStack(spacing: 24) {
            Text("Build Your Dino")
                .font(.title2)
                .fontWeight(.bold)
            
            DinoAvatarView(config: avatarConfig, size: 150)
            
            Form {
                Section("Species") {
                    Picker("Species", selection: $avatarConfig.species) {
                        Text("Raptor").tag(DinoSpecies.raptor)
                        Text("Triceratops").tag(DinoSpecies.triceratops)
                        Text("T. rex").tag(DinoSpecies.trex)
                        Text("Pterodactyl").tag(DinoSpecies.pterodactyl)
                    }
                }
                
                Section("Expression") {
                    Picker("Expression", selection: $avatarConfig.expression) {
                        Text("Happy").tag(DinoExpression.happy)
                        Text("Smug").tag(DinoExpression.smug)
                        Text("Shocked").tag(DinoExpression.shocked)
                        Text("Sad").tag(DinoExpression.sad)
                        Text("Determined").tag(DinoExpression.determined)
                        Text("Sleepy").tag(DinoExpression.sleepy)
                    }
                }
                
                Section("Outfit") {
                    Picker("Outfit", selection: $avatarConfig.outfit) {
                        Text("None").tag(nil as String?)
                        Text("Party Hat").tag("party hat")
                        Text("Sunglasses").tag("sunglasses")
                        Text("Bowtie").tag("bowtie")
                        Text("Chef Hat").tag("chef hat")
                        Text("Headphones").tag("headphones")
                        Text("Cape").tag("cape")
                        Text("Crown").tag("crown")
                        Text("Scarf").tag("scarf")
                    }
                }
            }
            
            Button("Continue") {
                step = .userTag
            }
            .font(.headline)
            .foregroundColor(.white)
            .padding(.horizontal, 32)
            .padding(.vertical, 16)
            .background(Color.accentColor)
            .cornerRadius(12)
        }
        .padding()
    }
}

// MARK: - User Tag View

struct UserTagView: View {
    @Binding var step: OnboardingStep
    let avatarConfig: AvatarConfig
    
    let environment: AppEnvironment
    
    @State private var displayName = ""
    @State private var userTag = ""
    @State private var isTagAvailable: Bool?
    @State private var isLoading = false
    @State private var error: String?
    
    var body: some View {
        VStack(spacing: 24) {
            Text("Claim Your User Tag")
                .font(.title2)
                .fontWeight(.bold)
            
            DinoAvatarView(config: avatarConfig, size: 100)
            
            VStack(spacing: 16) {
                TextField("Display Name", text: $displayName)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                
                TextField("User Tag (e.g., raptor_player)", text: $userTag)
                    .autocapitalization(.none)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                
                if let available = isTagAvailable {
                    Text(available ? "✓ Tag available" : "✗ Tag taken")
                        .font(.caption)
                        .foregroundColor(available ? .green : .red)
                }
                
                if let error = error {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                }
            }
            
            Button(action: {
                Task { await claimTag() }
            }) {
                HStack {
                    if isLoading {
                        ProgressView()
                            .progressViewStyle(CircularProgressViewStyle(tint: .white))
                    } else {
                        Text("Complete Setup")
                    }
                }
                .font(.headline)
                .foregroundColor(.white)
                .padding(.horizontal, 32)
                .padding(.vertical, 16)
                .background(Color.accentColor)
                .cornerRadius(12)
            }
            .disabled(isLoading || displayName.isEmpty || userTag.isEmpty || isTagAvailable != true)
        }
        .padding()
    }
    
    private func claimTag() async {
        isLoading = true
        error = nil
        
        do {
            let uid = environment.authState.currentUid ?? ""
            
            try await environment.userRepository.claimUserTag(
                uid: uid,
                displayName: displayName,
                userTag: userTag,
                avatar: avatarConfig
            )
            
            step = .done
            
        } catch {
            self.error = error.localizedDescription
        }
        
        isLoading = false
    }
    
    private func checkTagAvailability() async {
        guard userTag.count >= 3 else {
            isTagAvailable = nil
            return
        }
        
        do {
            let available = try await environment.userRepository.isUserTagAvailable(userTag)
            isTagAvailable = available
        } catch {
            isTagAvailable = false
        }
    }
}

// MARK: - Onboarding Complete View

struct OnboardingCompleteView: View {
    var body: some View {
        VStack(spacing: 24) {
            DinoAvatarView(config: AvatarConfig(), size: 100)
            
            Text("You're all set!")
                .font(.title2)
                .fontWeight(.bold)
            
            Text("Start by adding a friend or creating your first match.")
                .font(.body)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            
            Button("Go to Home") {
                // Navigate to main app
            }
            .font(.headline)
            .foregroundColor(.white)
            .padding(.horizontal, 32)
            .padding(.vertical, 16)
            .background(Color.accentColor)
            .cornerRadius(12)
        }
        .padding()
    }
}

// MARK: - Preview

#Preview {
    OnboardingView(environment: AppEnvironment(useInMemory: true))
}
