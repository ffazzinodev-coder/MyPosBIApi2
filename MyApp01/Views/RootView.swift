import SwiftUI

struct RootView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        ZStack {
            switch appState.route {
            case .welcome:
                WelcomeView(onContinue: { appState.route = .login })
            case .login:
                LoginView(onAuthenticated: { email in
                    appState.isAuthenticated = true
                    appState.userEmail = email
                    appState.route = .home
                })
            case .home:
                HomeView(onSignOut: { appState.signOut() })
            }
        }
        .sheet(isPresented: $appState.showRecoverySheet) {
            PasswordResetSheet()
                .environmentObject(appState)
        }
    }
}

struct RootView_Previews: PreviewProvider {
    static var previews: some View {
        RootView().environmentObject(AppState())
    }
}
