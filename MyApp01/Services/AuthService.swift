import Foundation
import AuthenticationServices
import UIKit
#if canImport(CryptoKit)
import CryptoKit
#endif
#if canImport(Supabase)
import Supabase
#endif
#if canImport(GoogleSignIn)
import GoogleSignIn
#endif

enum AuthError: Error, LocalizedError {
    case invalidCredentials
    case cancelled
    case unknown
    case emailRequired
    case weakPassword
    case emailAlreadyRegistered
    case userNotFound
    case invalidEmail

    var errorDescription: String? {
        switch self {
        case .invalidCredentials: return "Credenziali non valide"
        case .cancelled: return "Operazione annullata"
        case .unknown: return "Errore sconosciuto"
        case .emailRequired: return "Inserisci un'email valida"
        case .weakPassword: return "La password è troppo debole"
        case .emailAlreadyRegistered: return "Email già registrata"
        case .userNotFound: return "Utente non trovato"
        case .invalidEmail: return "Formato email non valido"
        }
    }
}

final class AuthService: NSObject {
    static let shared = AuthService()

    // Email/password auth via Supabase
    func signInWithEmail(email: String, password: String) async throws {
        guard !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !password.isEmpty else { throw AuthError.invalidCredentials }
        #if canImport(Supabase)
        do {
            let client = SupabaseManager.shared.client
            _ = try await client.auth.signIn(email: email, password: password)
            // Optionally wait a tick for currentUser to populate
            try? await Task.sleep(nanoseconds: 150_000_000)
        } catch {
            throw mapAuthError(error)
        }
        #else
        throw AuthError.unknown
        #endif
    }

    // Email/password sign-up (registration)
    func signUp(email: String, password: String) async throws {
        let mail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !mail.isEmpty else { throw AuthError.emailRequired }
        guard password.count >= 6 else { throw AuthError.weakPassword }
        #if canImport(Supabase)
        do {
            let client = SupabaseManager.shared.client
            _ = try await client.auth.signUp(email: mail, password: password)
        } catch {
            throw mapAuthError(error)
        }
        #else
        throw AuthError.unknown
        #endif
    }

    // Request password reset email
    func resetPassword(email: String, redirectTo: URL? = nil) async throws {
        let mail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !mail.isEmpty else { throw AuthError.emailRequired }
        #if canImport(Supabase)
        do {
            let client = SupabaseManager.shared.client
            try await client.auth.resetPasswordForEmail(mail, redirectTo: redirectTo)
        } catch {
            throw mapAuthError(error)
        }
        #else
        throw AuthError.unknown
        #endif
    }

    // Map common GoTrue/Supabase errors to user-friendly ones
    private func mapAuthError(_ error: Error) -> Error {
        let ns = error as NSError
        let msg = ns.localizedDescription.lowercased()
        if msg.contains("invalid login") || msg.contains("invalid credentials") { return AuthError.invalidCredentials }
        if msg.contains("invalid email") { return AuthError.invalidEmail }
        if msg.contains("user not found") { return AuthError.userNotFound }
        if msg.contains("email already registered") || msg.contains("user already registered") { return AuthError.emailAlreadyRegistered }
        if msg.contains("password should be at least") || msg.contains("weak password") { return AuthError.weakPassword }
        return error
    }

    #if canImport(Supabase)
    // MARK: - Real Apple Sign In -> Supabase
    func signInWithApple() async throws -> String? {
        let rawNonce = Self.randomNonce()
        let hashed = Self.sha256(rawNonce)

        return try await withCheckedThrowingContinuation { continuation in
            Self.startAppleSignIn(nonce: hashed) { result in
                switch result {
                case .success(let authorization):
                    guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                          let tokenData = credential.identityToken,
                          let idToken = String(data: tokenData, encoding: .utf8) else {
                        continuation.resume(throwing: AuthError.unknown)
                        return
                    }
                    Task {
                        do {
                            let client = SupabaseManager.shared.client
                            let creds = OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: rawNonce)
                            _ = try await client.auth.signInWithIdToken(credentials: creds)
                            continuation.resume(returning: credential.email)
                        } catch {
                            continuation.resume(throwing: error)
                        }
                    }
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }
        }
    }
    #endif

    // MARK: - Password reset helpers (Supabase Swift 2.31.2)
    func updatePassword(_ newPassword: String) async throws {
        #if canImport(Supabase)
        // Supabase Swift 2.31.x exposes `update(user:)` with `UserAttributes`
        try await SupabaseManager.shared.client.auth.update(user: .init(password: newPassword))
        #else
        throw AuthError.unknown
        #endif
    }

    // MARK: - Google Sign In -> Supabase
    @MainActor
    func signInWithGoogle() async throws -> String? {
        #if canImport(GoogleSignIn)
        // Find a presenter
        guard let windowScene = await UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let presenter = await windowScene.windows.first?.rootViewController else {
            throw AuthError.unknown
        }
        
        // Start Google flow - now guaranteed to be on main thread
        let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
        
        guard let idToken = result.user.idToken?.tokenString else { throw AuthError.unknown }
        let accessToken = result.user.accessToken.tokenString
        // Exchange with Supabase
        #if canImport(Supabase)
        let creds = OpenIDConnectCredentials(provider: .google, idToken: idToken, accessToken: accessToken)
        _ = try await SupabaseManager.shared.client.auth.signInWithIdToken(credentials: creds)
        #endif
        return result.user.profile?.email
        #else
        throw AuthError.unknown
        #endif
    }
    // MARK: - Debug checks
    func debugCheckGoogleConfiguration() {
        #if canImport(GoogleSignIn)
        let bundle = Bundle.main
        let gid = bundle.object(forInfoDictionaryKey: "GIDClientID") as? String
        let urlTypes = (bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]) ?? []
        let schemes: [String] = urlTypes.flatMap { ($0["CFBundleURLSchemes"] as? [String]) ?? [] }

        // If app is already configured via Info.plist, consider it OK and exit quietly.
        if let gid, !gid.isEmpty, schemes.contains(where: { $0.hasPrefix("com.googleusercontent.apps.") }) {
            print("✅ [GOOGLE] Config OK (GIDClientID present, URL scheme registered)")
            return
        }

        // Fallback: search for client_…plist in bundle to help diagnose
        let allPlists = bundle.paths(forResourcesOfType: "plist", inDirectory: nil)
        let googlePlists = allPlists.filter { $0.hasSuffix(".apps.googleusercontent.com.plist") }
        if googlePlists.isEmpty {
            print("⚠️ [GOOGLE] Google plist not found in app bundle. Ensure it's added to target → Copy Bundle Resources, or set GIDClientID + URL scheme in Info.plist.")
        } else {
            print("🔎 [GOOGLE] Found Google plist(s): \(googlePlists.map { URL(fileURLWithPath: $0).lastPathComponent })")
        }
        #else
        print("⚠️ [GOOGLE] GoogleSignIn SDK not found in target — cannot run config checks")
        #endif
    }
}

// MARK: - Sign in with Apple helpers (Result passed back to SwiftUI)
extension AuthService: ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    typealias AppleCompletion = (Result<ASAuthorization, Error>) -> Void

    private static var completion: AppleCompletion?

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        // Fallback to the first available window
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first ?? UIWindow()
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        Self.completion?(.success(authorization))
        Self.completion = nil
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        Self.completion?(.failure(error))
        Self.completion = nil
    }

    static func startAppleSignIn(nonce: String? = nil, completion: @escaping AppleCompletion) {
        Self.completion = completion
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.fullName, .email]
        if let nonce { request.nonce = nonce }

        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = AuthService.shared
        controller.presentationContextProvider = AuthService.shared
        controller.performRequests()
    }
}

// MARK: - Nonce helpers
extension AuthService {
    static func randomNonce(length: Int = 32) -> String {
        precondition(length > 0)
        let charset: [Character] = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var result = ""
        var remaining = length

        while remaining > 0 {
            var randoms = [UInt8](repeating: 0, count: 16)
            let errorCode = SecRandomCopyBytes(kSecRandomDefault, randoms.count, &randoms)
            if errorCode != errSecSuccess { fatalError("Unable to generate nonce. SecRandomCopyBytes failed.") }
            randoms.forEach { random in
                if remaining == 0 { return }
                if random < charset.count { result.append(charset[Int(random)]) ; remaining -= 1 }
            }
        }
        return result
    }

    static func sha256(_ input: String) -> String {
        let data = Data(input.utf8)
        #if canImport(CryptoKit)
        let hashed = SHA256.hash(data: data)
        return hashed.compactMap { String(format: "%02x", $0) }.joined()
        #else
        // Fallback simple hash (not cryptographically secure). Prefer CryptoKit on iOS 13+.
        return data.base64EncodedString()
        #endif
    }
}
