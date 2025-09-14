import Foundation
import SwiftUI

final class AppState: ObservableObject {
    enum Route {
        case welcome
        case login
        case home
    }

    @Published var route: Route = .welcome
    @Published var isAuthenticated: Bool = false
    @Published var userEmail: String? = nil
    // Password recovery flow
    @Published var recoveryCode: String? = nil
    @Published var showRecoverySheet: Bool = false

    func signOut() {
        isAuthenticated = false
        userEmail = nil
        route = .login
    }
}
