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

    func signOut() {
        isAuthenticated = false
        userEmail = nil
        route = .login
    }
}

