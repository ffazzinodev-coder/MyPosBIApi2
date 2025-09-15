import SwiftUI
#if canImport(GoogleSignIn)
import GoogleSignIn
#endif

@main
struct MyApp01App: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .task {
                    #if DEBUG
                    AuthService.shared.debugCheckGoogleConfiguration()
                    #endif
                    // Configure Google Sign-In from Info.plist if available
                    #if canImport(GoogleSignIn)
                    if let clientID = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String, !clientID.isEmpty {
                        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
                    }
                    #endif
                }
                .onOpenURL { url in
                    // Let GoogleSignIn process its callback first
                    #if canImport(GoogleSignIn)
                    if GIDSignIn.sharedInstance.handle(url) {
                        return
                    }
                    #endif
                    handleDeepLink(url)
                }
        }
    }

    private func handleDeepLink(_ url: URL) {
        // Expecting scheme like myapp01://auth-callback?type=recovery&code=...
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let query = comps.queryItems ?? []
        let type = query.first(where: { $0.name == "type" })?.value
        let code = query.first(where: { $0.name == "code" })?.value
        if type == "recovery", let code {
            appState.recoveryCode = code
            appState.showRecoverySheet = true
        }
    }
}
