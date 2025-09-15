import SwiftUI
import AuthenticationServices
#if canImport(Supabase)
import Supabase
#endif

struct LoginView: View {
    var onAuthenticated: (String?) -> Void

    @State private var email = ""
    @State private var password = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var infoMessage: String?
    @State private var currentNonce: String? = nil

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                VStack(spacing: 8) {
                    Image(systemName: "hexagon.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(LinearGradient(colors: [.purple, .blue], startPoint: .top, endPoint: .bottom))
                    Text("Welcome")
                        .font(.largeTitle.bold())
                    Text("Accedi per continuare")
                        .foregroundColor(.secondary)
                }

                VStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Email").font(.caption).foregroundColor(.secondary)
                        TextField("name@company.it", text: $email)
                            .textContentType(.emailAddress)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(12)
                            .background(.ultraThinMaterial)
                            .cornerRadius(10)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Password").font(.caption).foregroundColor(.secondary)
                        SecureField("••••••••", text: $password)
                            .textContentType(.password)
                            .padding(12)
                            .background(.ultraThinMaterial)
                            .cornerRadius(10)
                    }

                    Button {
                        Task { await signInWithEmail() }
                    } label: {
                        HStack(spacing: 8) {
                            if isLoading { ProgressView().tint(.white) }
                            Image(systemName: "envelope.fill")
                            Text("Accedi con Email").bold()
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .cornerRadius(12)
                    }
                    .disabled(isLoading)

                    HStack {
                        Button("Create account") {
                            Task { await signUp() }
                        }
                        .disabled(isLoading)
                        Spacer()
                        Button("Forgot password") {
                            Task { await resetPassword() }
                        }
                        .disabled(isLoading)
                    }
                }
                .padding(20)
                .background(.thinMaterial)
                .cornerRadius(16)
                .shadow(color: .black.opacity(0.05), radius: 12, x: 0, y: 6)

                Separator(text: "Or")

                let isSimulator: Bool = {
                    #if targetEnvironment(simulator)
                    true
                    #else
                    false
                    #endif
                }()

                SignInWithAppleButton(.signIn) { request in
                    errorMessage = nil
                    let nonce = AuthService.randomNonce()
                    currentNonce = nonce
                    request.requestedScopes = [.fullName, .email]
                    request.nonce = AuthService.sha256(nonce)
                } onCompletion: { result in
                    guard !isSimulator else { return }
                    switch result {
                    case .success(let authorization):
                        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                              let tokenData = credential.identityToken,
                              let idToken = String(data: tokenData, encoding: .utf8),
                              let rawNonce = currentNonce else {
                            errorMessage = "Unable to sign in with Apple"
                            return
                        }
                        Task {
                            isLoading = true
                            defer { isLoading = false }
                            do {
                                #if canImport(Supabase)
                                let creds = OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: rawNonce)
                                _ = try await SupabaseManager.shared.client.auth.signInWithIdToken(credentials: creds)
                                onAuthenticated(credential.email)
                                #else
                                errorMessage = "SDK Supabase non presente nel target"
                                #endif
                            } catch {
                                errorMessage = error.localizedDescription
                            }
                        }
                    case .failure(let error):
                        errorMessage = error.localizedDescription
                    }
                }
                .signInWithAppleButtonStyle(.black)
                .frame(height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .disabled(isSimulator || isLoading)

                // Google Sign-In
                Button {
                    Task {
                        errorMessage = nil
                        isLoading = true
                        defer { isLoading = false }
                        do {
                            let email = try await AuthService.shared.signInWithGoogle()
                            onAuthenticated(email)
                        } catch {
                            errorMessage = error.localizedDescription
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if isLoading { ProgressView().tint(.white) }
                        Image(systemName: "g.circle.fill")
                        Text("Sign in with Google").bold()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.red)
                    .foregroundColor(.white)
                    .cornerRadius(12)
                }
                .disabled(isLoading)

                if isSimulator {
                    Text("Sign in with Apple is not supported on the simulator. Please try on a real device.")
                        .font(.footnote)
                        .foregroundColor(.secondary)

                    Button {
                        // Mock rapido per flusso UI durante lo sviluppo
                        onAuthenticated("apple-simulated@mock.local")
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.fill")
                            Text("Simula Login Apple (dev)").bold()
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.secondary.opacity(0.15))
                        .foregroundColor(.primary)
                        .cornerRadius(10)
                    }
                }

                if let infoMessage { Text(infoMessage).foregroundColor(.green).font(.footnote) }
                if let errorMessage { Text(errorMessage).foregroundColor(.red).font(.footnote) }

                Spacer(minLength: 20)
            }
            .padding(24)
        }
    }

    private func signInWithEmail() async {
        errorMessage = nil
        infoMessage = nil
        isLoading = true
        defer { isLoading = false }
        do {
            try await AuthService.shared.signInWithEmail(email: email, password: password)
            onAuthenticated(email)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func signUp() async {
        errorMessage = nil
        infoMessage = nil
        isLoading = true
        defer { isLoading = false }
        do {
            try await AuthService.shared.signUp(email: email, password: password)
            infoMessage = "Registrazione inviata. Controlla l'email per confermare."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func resetPassword() async {
        errorMessage = nil
        infoMessage = nil
        isLoading = true
        defer { isLoading = false }
        do {
            // Usa redirect configurabile da Info.plist (SUPABASE_REDIRECT_URL), altrimenti fallback al Site URL del progetto
            var redirectString = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_REDIRECT_URL") as? String
            // Ensure type=recovery param is present for deep link
            if let s = redirectString, !s.contains("type=") {
                if s.contains("?") { redirectString = s + "&type=recovery" } else { redirectString = s + "?type=recovery" }
            }
            let redirect = redirectString.flatMap { URL(string: $0) }
            try await AuthService.shared.resetPassword(email: email, redirectTo: redirect)
            infoMessage = "Email per reset inviata se l'account esiste."
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct Separator: View {
    let text: String
    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Rectangle().fill(Color.secondary.opacity(0.2)).frame(height: 1)
            Text(text)
                .font(.caption)
                .foregroundColor(.secondary)
            Rectangle().fill(Color.secondary.opacity(0.2)).frame(height: 1)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 4)
    }
}

struct LoginView_Previews: PreviewProvider {
    static var previews: some View {
        LoginView(onAuthenticated: { _ in })
    }
}
