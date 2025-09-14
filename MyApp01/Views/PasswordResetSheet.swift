import SwiftUI
#if canImport(Supabase)
import Supabase
#endif

struct PasswordResetSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\..dismiss) private var dismiss

    @State private var password1: String = ""
    @State private var password2: String = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var infoMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Nuova password") {
                    SecureField("Nuova password", text: $password1)
                    SecureField("Conferma password", text: $password2)
                }
                if let infoMessage { Text(infoMessage).foregroundColor(.green) }
                if let errorMessage { Text(errorMessage).foregroundColor(.red) }
            }
            .navigationTitle("Reimposta Password")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annulla") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isWorking ? "…" : "Salva") {
                        Task { await completeReset() }
                    }.disabled(isWorking || password1.isEmpty || password1 != password2)
                }
            }
        }
        .onAppear { errorMessage = nil; infoMessage = nil }
    }

    private func completeReset() async {
        guard let code = appState.recoveryCode else { return }
        guard password1 == password2, password1.count >= 6 else {
            errorMessage = "Controlla la password"
            return
        }
        errorMessage = nil
        infoMessage = nil
        isWorking = true
        defer { isWorking = false }
        do {
            #if canImport(Supabase)
            // 1) Scambia il code per una sessione di recupero
            _ = try await SupabaseManager.shared.client.auth.exchangeCodeForSession(authCode: code)
            // 2) Aggiorna la password con la SDK 2.31.2
            try await AuthService.shared.updatePassword(password1)
            infoMessage = "Password aggiornata con successo"
            try? await Task.sleep(nanoseconds: 600_000_000)
            appState.showRecoverySheet = false
            appState.recoveryCode = nil
            #else
            errorMessage = "SDK Supabase non disponibile"
            #endif
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
