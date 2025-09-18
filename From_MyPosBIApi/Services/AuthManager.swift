import Foundation
import SwiftUI
import Supabase
import GoogleSignIn
import AuthenticationServices

@MainActor
class AuthManager: ObservableObject {
    @Published var isAuthenticated = false
    @Published var currentUser: User?
    @Published var isLoading = false
    @Published var errorMessage: String?
    
    private let supabase = SupabaseConfig.createClient()
    
    func initialize() async {
        do {
            let session = try await supabase.auth.session
            currentUser = session.user
            isAuthenticated = true
        } catch {
            print("Error initializing auth: \(error)")
            isAuthenticated = false
        }
    }
    
    func signInWithGoogle() async {
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let presentingViewController = windowScene.windows.first?.rootViewController else {
            errorMessage = "Impossibile trovare view controller"
            return
        }
        
        isLoading = true
        errorMessage = nil
        
        do {
            print("🔍 Iniziando autenticazione Google...")
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presentingViewController)
            
            print("✅ Google Sign-In completato con successo")
            print("📧 Email utente: \(result.user.profile?.email ?? "Non disponibile")")
            
            guard let idToken = result.user.idToken?.tokenString else {
                errorMessage = "Errore nell'ottenere il token Google - ID Token mancante"
                print("❌ ID Token mancante")
                isLoading = false
                return
            }
            
            let accessToken = result.user.accessToken.tokenString
            print("🔑 Token ottenuti - ID Token: \(idToken.prefix(20))..., Access Token: \(accessToken.prefix(20))...")
            
            print("🔄 Tentativo di autenticazione con Supabase...")
            let session = try await supabase.auth.signInWithIdToken(
                credentials: .init(
                    provider: .google,
                    idToken: idToken,
                    accessToken: accessToken
                )
            )
            
            print("✅ Autenticazione Supabase completata con successo")
            print("👤 User ID: \(session.user.id)")
            print("📧 User Email: \(session.user.email ?? "Non disponibile")")
            
            currentUser = session.user
            isAuthenticated = true
            isLoading = false
            
        } catch {
            print("❌ Errore durante l'autenticazione Google: \(error)")
            print("🔍 Tipo di errore: \(type(of: error))")
            
            isLoading = false
            
            // Verifica se l'utente ha annullato Google Sign-In
            if let gidError = error as? GIDSignInError {
                switch gidError.code {
                case .canceled:
                    // L'utente ha annullato, non mostrare errore
                    print("🔍 [GOOGLE_AUTH] User canceled Google Sign-In")
                    return
                default:
                    errorMessage = "Errore durante l'autenticazione Google: \(gidError.localizedDescription)"
                }
            } else if let authError = error as? AuthError {
                print("🔍 Codice errore Supabase: \(authError)")
                errorMessage = "Errore Supabase: \(authError.localizedDescription)"
            } else {
                // Per altri tipi di errori, controlla se contiene "cancel" nella descrizione
                let errorDescription = error.localizedDescription.lowercased()
                if errorDescription.contains("cancel") || errorDescription.contains("annull") {
                    print("🔍 [GOOGLE_AUTH] User likely canceled Google Sign-In (generic cancellation)")
                    return
                }
                errorMessage = "Errore durante l'autenticazione Google: \(error.localizedDescription)"
            }
        }
    }
    
    func signInWithApple(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .success(let authorization):
            if let appleIDCredential = authorization.credential as? ASAuthorizationAppleIDCredential {
                isLoading = true
                errorMessage = nil
                
                do {
                    guard let identityToken = appleIDCredential.identityToken,
                          let identityTokenString = String(data: identityToken, encoding: .utf8) else {
                        errorMessage = "Impossibile ottenere il token di identità Apple"
                        isLoading = false
                        return
                    }
                    
                    let session = try await supabase.auth.signInWithIdToken(
                        credentials: .init(
                            provider: .apple,
                            idToken: identityTokenString
                        )
                    )
                    
                    currentUser = session.user
                    isAuthenticated = true
                    isLoading = false
                    
                } catch {
                    errorMessage = "Errore durante l'autenticazione Apple: \(error.localizedDescription)"
                    isLoading = false
                }
            }
        case .failure(let error):
            isLoading = false
            // Verifica se l'utente ha annullato (non mostrare errore in questo caso)
            if let authError = error as? ASAuthorizationError {
                switch authError.code {
                case .canceled:
                    // L'utente ha annullato, non mostrare errore
                    print("🍎 [APPLE_AUTH] User canceled Apple Sign-In")
                    return
                case .unknown:
                    errorMessage = "Errore sconosciuto durante l'autenticazione Apple"
                case .invalidResponse:
                    errorMessage = "Risposta non valida da Apple"
                case .notHandled:
                    errorMessage = "Autenticazione Apple non gestita"
                case .failed:
                    errorMessage = "Autenticazione Apple fallita"
                @unknown default:
                    errorMessage = "Errore imprevisto durante l'autenticazione Apple"
                }
            } else {
                errorMessage = "Errore nell'autenticazione Apple: \(error.localizedDescription)"
            }
        }
    }
    
    // Metodo per attivare manualmente Apple Sign-In senza usare SignInWithAppleButton
    func signInWithAppleManual() async {
        isLoading = true
        errorMessage = nil
        
        let appleIDProvider = ASAuthorizationAppleIDProvider()
        let request = appleIDProvider.createRequest()
        request.requestedScopes = [.fullName, .email]
        
        let authorizationController = ASAuthorizationController(authorizationRequests: [request])
        
        // Creiamo un delegate temporaneo per gestire la risposta
        let coordinator = AppleSignInCoordinator { [weak self] result in
            Task { @MainActor in
                await self?.signInWithApple(result)
                // Il loading state è già gestito in signInWithApple
            }
        }
        
        authorizationController.delegate = coordinator
        authorizationController.presentationContextProvider = coordinator
        authorizationController.performRequests()
        
        // Mantieni il coordinator in vita durante la richiesta
        coordinator.retainSelf()
    }
    
    func signOut() async {
        isLoading = true
        
        do {
            // Clear all services before signing out
            print("🧹 [AUTH_MANAGER] Starting logout process - clearing all services")
            await clearAllServices()
            
            // Sign out from Supabase
            try await supabase.auth.signOut()
            currentUser = nil
            isAuthenticated = false
            
            print("🧹 [AUTH_MANAGER] ✅ Logout completed successfully")
        } catch {
            errorMessage = "Errore durante il logout: \(error.localizedDescription)"
            print("🧹 [AUTH_MANAGER] ❌ Error during logout: \(error.localizedDescription)")
        }
        
        isLoading = false
    }
    
    // MARK: - Service Cleanup
    
    // References to active service instances
    private var activeConfigurationService: BIAPIConfigurationService?
    private var activeOrderTypeService: OrderTypeService?
    private var activeOrderTypeMappingService: OrderTypeMappingService?
    
    /// Set the active service instances that need to be cleared on logout
    func setActiveServices(
        configurationService: BIAPIConfigurationService,
        orderTypeService: OrderTypeService,
        orderTypeMappingService: OrderTypeMappingService
    ) {
        self.activeConfigurationService = configurationService
        self.activeOrderTypeService = orderTypeService
        self.activeOrderTypeMappingService = orderTypeMappingService
        print("🧹 [AUTH_MANAGER] Active service references set for cleanup")
    }
    
    /// Clear all services state and data (for logout) - SAFE VERSION
    private func clearAllServices() async {
        print("🧹 [AUTH_MANAGER] Clearing all ACTIVE services state and data")
        
        // Clear the ACTIVE BIAPIConfigurationService
        if let configService = activeConfigurationService {
            configService.clearAllConfigurations()
            print("🧹 [AUTH_MANAGER] ✅ Active configuration service cleared")
        } else {
            print("🧹 [AUTH_MANAGER] ⚠️ No active configuration service reference found")
        }
        
        // Clear the ACTIVE OrderTypeService
        if let orderTypeService = activeOrderTypeService {
            await orderTypeService.clearAllOrderTypes()
            print("🧹 [AUTH_MANAGER] ✅ Active order type service cleared")
        } else {
            print("🧹 [AUTH_MANAGER] ⚠️ No active order type service reference found")
        }
        
        // Clear the ACTIVE OrderTypeMappingService
        if let mappingService = activeOrderTypeMappingService {
            mappingService.clearMappings()
            print("🧹 [AUTH_MANAGER] ✅ Active order type mapping service cleared")
        } else {
            print("🧹 [AUTH_MANAGER] ⚠️ No active order type mapping service reference found")
        }
        
        // Clear TicketDataService and its dependencies (LOCAL STATE ONLY - NO CACHE CLEARING)
        let tokenService = BIAPITokenService()
        let ticketService = TicketDataService(tokenService: tokenService)
        
        // Only clear local state, preserve all Supabase cache data
        ticketService.clearLocalStateOnly()
        print("🧹 [AUTH_MANAGER] ✅ Ticket data service local state cleared (cache preserved)")
        
        print("🧹 [AUTH_MANAGER] ✅ All ACTIVE services cleared successfully (cache data preserved)")
    }
}

// MARK: - Apple Sign-In Coordinator
class AppleSignInCoordinator: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private let completion: (Result<ASAuthorization, Error>) -> Void
    private var strongSelf: AppleSignInCoordinator?
    
    init(completion: @escaping (Result<ASAuthorization, Error>) -> Void) {
        self.completion = completion
        super.init()
    }
    
    func retainSelf() {
        strongSelf = self
    }
    
    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = windowScene.windows.first else {
            fatalError("No window available for presentation")
        }
        return window
    }
    
    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        completion(.success(authorization))
        strongSelf = nil // Rilascia il riferimento
    }
    
    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        completion(.failure(error))
        strongSelf = nil // Rilascia il riferimento
    }
}