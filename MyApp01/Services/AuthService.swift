import Foundation
import AuthenticationServices
import UIKit
#if canImport(CryptoKit)
import CryptoKit
#endif
#if canImport(Supabase)
import Supabase
#endif

enum AuthError: Error, LocalizedError {
    case invalidCredentials
    case cancelled
    case unknown

    var errorDescription: String? {
        switch self {
        case .invalidCredentials: return "Credenziali non valide"
        case .cancelled: return "Operazione annullata"
        case .unknown: return "Errore sconosciuto"
        }
    }
}

final class AuthService: NSObject {
    static let shared = AuthService()

    // Placeholder email auth (replace with Supabase or your backend)
    func signInWithEmail(email: String, password: String) async throws {
        try await Task.sleep(nanoseconds: 600_000_000)
        guard !email.isEmpty, !password.isEmpty else { throw AuthError.invalidCredentials }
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
