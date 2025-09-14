import SwiftUI

@main
struct MyApp01App: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .onOpenURL { url in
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
