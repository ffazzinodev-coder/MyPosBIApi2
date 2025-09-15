import SwiftUI
import AuthenticationServices
import GoogleSignInSwift

struct LoginView: View {
    @EnvironmentObject var authManager: AuthManager
    @State private var isAnimating = false
    @State private var showingError = false
    @State private var logoScale: CGFloat = 0.8
    @State private var logoOpacity: Double = 0.0
    @State private var glowScale: CGFloat = 1.0
    @State private var circuitOpacity: Double = 0.0
    @State private var buttonScale: CGFloat = 0.9
    
    // Colors matching splash screen
    private let backgroundColor = Color(red: 10/255, green: 10/255, blue: 26/255) // #0A0A1A
    private let cyanColor = Color(red: 0, green: 1.0, blue: 1.0) // #00FFFF
    private let lightGray = Color(red: 187/255, green: 187/255, blue: 187/255) // #BBBBBB
    private let darkCard = Color(red: 25/255, green: 25/255, blue: 40/255) // #191928
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Background scuro come splash screen
                backgroundColor
                    .ignoresSafeArea()
                
                // Background pattern circuitboard sottile
                backgroundPattern
                    .opacity(circuitOpacity * 0.3)
                
                ScrollView {
                    VStack(spacing: 0) {
                        // Hero Section
                        VStack(spacing: 40) {
                            Spacer(minLength: 50)
                            
                            // Logo Section con network icon come splash screen
                            VStack(spacing: 30) {
                                // Network icon centrale
                                centralNetworkIcon
                                    .scaleEffect(logoScale)
                                    .opacity(logoOpacity)
                                
                                // App Title matching splash screen
                                VStack(spacing: 12) {
                                    Text("MyPosBIApi")
                                        .font(.system(size: 34, weight: .bold, design: .default))
                                        .foregroundColor(.white)
                                        .opacity(logoOpacity)
                                    
                                    Text("Data-Driven Decisions")
                                        .font(.system(size: 17, weight: .regular, design: .default))
                                        .foregroundColor(lightGray)
                                        .opacity(logoOpacity)
                                }
                                
                                // Welcome message
                                Text("Accedi al tuo account")
                                    .font(.system(size: 18, weight: .medium))
                                    .foregroundColor(lightGray.opacity(0.8))
                                    .padding(.top, 20)
                                    .opacity(logoOpacity)
                            }
                            
                            Spacer(minLength: 30)
                        }
                        .frame(minHeight: geometry.size.height * 0.45)
                        
                        // Authentication Section con design tech
                        VStack(spacing: 24) {
                            // Sign-in buttons container
                            VStack(spacing: 20) {
                                // Google Sign-In Button con stile tech/cyber
                                Button(action: {
                                    HapticManager.impact(.medium)
                                    Task {
                                        await authManager.signInWithGoogle()
                                    }
                                }) {
                                    HStack(spacing: 16) {
                                        // Google icon con glow effect
                                        ZStack {
                                            Circle()
                                                .fill(cyanColor.opacity(0.1))
                                                .frame(width: 32, height: 32)
                                                .overlay(
                                                    Circle()
                                                        .stroke(cyanColor.opacity(0.3), lineWidth: 1)
                                                )
                                            
                                            Image(systemName: "globe")
                                                .font(.system(size: 16, weight: .medium))
                                                .foregroundColor(cyanColor)
                                        }
                                        
                                        Text("Continua con Google")
                                            .font(.system(size: 17, weight: .semibold))
                                            .foregroundColor(.white)
                                        
                                        Spacer()
                                        
                                        // Freccia con glow
                                        Image(systemName: "arrow.right")
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundColor(cyanColor.opacity(0.7))
                                    }
                                    .frame(height: 64)
                                    .frame(maxWidth: .infinity)
                                    .padding(.horizontal, 24)
                                    .background(
                                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                                            .fill(darkCard)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                                    .stroke(
                                                        LinearGradient(
                                                            colors: [cyanColor.opacity(0.3), cyanColor.opacity(0.1)],
                                                            startPoint: .topLeading,
                                                            endPoint: .bottomTrailing
                                                        ),
                                                        lineWidth: 1
                                                    )
                                            )
                                            .shadow(color: cyanColor.opacity(0.1), radius: 10, x: 0, y: 5)
                                    )
                                }
                                .buttonStyle(TechButtonStyle())
                                .disabled(authManager.isLoading)
                                .accessibility(label: Text("Accedi con Google"))
                                .accessibility(hint: Text("Tocca per accedere utilizzando il tuo account Google"))
                                
                                // Apple Sign-In Button con stile tech - Button personalizzato
                                Button(action: {
                                    HapticManager.impact(.medium)
                                    Task {
                                        await authManager.signInWithAppleManual()
                                    }
                                }) {
                                    HStack(spacing: 16) {
                                        // Apple icon con glow effect
                                        ZStack {
                                            Circle()
                                                .fill(cyanColor.opacity(0.1))
                                                .frame(width: 32, height: 32)
                                                .overlay(
                                                    Circle()
                                                        .stroke(cyanColor.opacity(0.3), lineWidth: 1)
                                                )
                                            
                                            Image(systemName: "applelogo")
                                                .font(.system(size: 16, weight: .medium))
                                                .foregroundColor(cyanColor)
                                        }
                                        
                                        Text("Continua con Apple")
                                            .font(.system(size: 17, weight: .semibold))
                                            .foregroundColor(.white)
                                        
                                        Spacer()
                                        
                                        // Freccia con glow
                                        Image(systemName: "arrow.right")
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundColor(cyanColor.opacity(0.7))
                                    }
                                    .frame(height: 64)
                                    .frame(maxWidth: .infinity)
                                    .padding(.horizontal, 24)
                                    .background(
                                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                                            .fill(darkCard)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 20, style: .continuous)
                                                    .stroke(
                                                        LinearGradient(
                                                            colors: [cyanColor.opacity(0.3), cyanColor.opacity(0.1)],
                                                            startPoint: .topLeading,
                                                            endPoint: .bottomTrailing
                                                        ),
                                                        lineWidth: 1
                                                    )
                                            )
                                            .shadow(color: cyanColor.opacity(0.1), radius: 10, x: 0, y: 5)
                                    )
                                }
                                .buttonStyle(TechButtonStyle())
                                .disabled(authManager.isLoading)
                                .accessibility(label: Text("Accedi con Apple"))
                                .accessibility(hint: Text("Tocca per accedere utilizzando il tuo Apple ID"))
                            }
                            .padding(.horizontal, 32)
                            .scaleEffect(buttonScale)
                            .opacity(isAnimating ? 1.0 : 0.0)
                            
                            // Loading and Error States con stile tech
                            VStack(spacing: 16) {
                                // Tech Loading State
                                if authManager.isLoading {
                                    VStack(spacing: 20) {
                                        TechLoadingIndicator()
                                        
                                        Text("Accesso in corso...")
                                            .font(.system(size: 16, weight: .medium))
                                            .foregroundColor(lightGray)
                                    }
                                    .padding(.top, 30)
                                    .transition(.scale.combined(with: .opacity))
                                }
                                
                                // Tech Error State
                                if let errorMessage = authManager.errorMessage {
                                    TechErrorBanner(message: errorMessage) {
                                        withAnimation(.spring()) {
                                            authManager.errorMessage = nil
                                        }
                                    }
                                    .transition(.move(edge: .top).combined(with: .opacity))
                                }
                            }
                            
                            Spacer(minLength: 30)
                            
                            // Terms and Conditions con stile tech
                            VStack(spacing: 12) {
                                Text("Accedendo accetti i nostri")
                                    .font(.system(size: 14, weight: .regular))
                                    .foregroundColor(lightGray.opacity(0.7))
                                
                                Button("Termini e Condizioni") {
                                    HapticManager.impact(.light)
                                    // Handle terms action
                                }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(cyanColor)
                                .accessibility(label: Text("Visualizza termini e condizioni"))
                            }
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                            .padding(.bottom, 40)
                            .opacity(isAnimating ? 1.0 : 0.0)
                        }
                    }
                }
            }
        }
        .onAppear {
            startLoginAnimations()
        }
        .onChange(of: authManager.errorMessage) { oldValue, errorMessage in
            if errorMessage != nil {
                withAnimation(.spring()) {
                    showingError = true
                }
                HapticManager.notification(.error)
            }
        }
    }
    
    // MARK: - Background Pattern (circuit board)
    private var backgroundPattern: some View {
        ZStack {
            // Circuit pattern con linee e nodi
            ForEach(0..<6, id: \.self) { i in
                Circle()
                    .fill(cyanColor.opacity(0.05))
                    .frame(width: CGFloat(15 + i * 12), height: CGFloat(15 + i * 12))
                    .position(
                        x: CGFloat.random(in: 50...350),
                        y: CGFloat.random(in: 100...700)
                    )
            }
            
            // Linee connettive
            ForEach(0..<8, id: \.self) { i in
                Rectangle()
                    .fill(cyanColor.opacity(0.03))
                    .frame(width: CGFloat.random(in: 60...150), height: 1)
                    .rotationEffect(.degrees(Double.random(in: 0...360)))
                    .position(
                        x: CGFloat.random(in: 50...350),
                        y: CGFloat.random(in: 100...700)
                    )
            }
        }
    }
    
    // MARK: - Central Network Icon (matching splash screen)
    private var centralNetworkIcon: some View {
        ZStack {
            // Cerchio glow esterno
            Circle()
                .stroke(
                    LinearGradient(
                        colors: [cyanColor.opacity(0.6), cyanColor.opacity(0.2)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 2
                )
                .frame(width: 130, height: 130)
                .shadow(color: cyanColor.opacity(0.3), radius: 10, x: 0, y: 0)
                .scaleEffect(glowScale)
            
            // Background interno del cerchio
            Circle()
                .fill(
                    RadialGradient(
                        colors: [backgroundColor.opacity(0.8), backgroundColor],
                        center: .center,
                        startRadius: 15,
                        endRadius: 60
                    )
                )
                .frame(width: 120, height: 120)
            
            // Network icon interno
            networkIcon
                .frame(width: 80, height: 80)
        }
        .onAppear {
            // Animazione pulsante del glow
            withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                glowScale = 1.03
            }
        }
    }
    
    // MARK: - Network Icon
    private var networkIcon: some View {
        ZStack {
            // Nodi del network
            let nodes: [(CGFloat, CGFloat)] = [
                (0, -25), (20, -12), (20, 12), (0, 25),
                (-20, 12), (-20, -12), (0, 0), (30, 0),
                (-30, 0), (15, -20), (-15, -20), (15, 20), (-15, 20)
            ]
            
            // Connessioni (linee)
            ForEach(0..<nodes.count, id: \.self) { i in
                ForEach((i+1)..<nodes.count, id: \.self) { j in
                    if shouldConnect(i, j) {
                        Path { path in
                            path.move(to: CGPoint(x: nodes[i].0, y: nodes[i].1))
                            path.addLine(to: CGPoint(x: nodes[j].0, y: nodes[j].1))
                        }
                        .stroke(Color.white.opacity(0.6), lineWidth: 1)
                    }
                }
            }
            
            // Nodi (punti)
            ForEach(Array(nodes.enumerated()), id: \.offset) { index, position in
                Circle()
                    .fill(Color.white)
                    .frame(width: index == 6 ? 6 : 4, height: index == 6 ? 6 : 4)
                    .position(x: 40 + position.0, y: 40 + position.1)
            }
        }
    }
    
    // MARK: - Animation Functions
    private func startLoginAnimations() {
        // Animazione background pattern
        withAnimation(.easeOut(duration: 1.2)) {
            circuitOpacity = 1.0
        }
        
        // Animazione logo entrance
        withAnimation(.easeOut(duration: 1.0).delay(0.3)) {
            logoScale = 1.0
            logoOpacity = 1.0
        }
        
        // Animazione buttons
        withAnimation(.easeOut(duration: 0.8).delay(0.6)) {
            buttonScale = 1.0
            isAnimating = true
        }
    }
    
    // MARK: - Helper Functions
    private func shouldConnect(_ i: Int, _ j: Int) -> Bool {
        // Logica per connettere solo alcuni nodi (network più realistico)
        let connections: Set<Set<Int>> = [
            Set([0, 1]), Set([1, 2]), Set([2, 3]), Set([3, 4]),
            Set([4, 5]), Set([5, 0]), Set([6, 0]), Set([6, 2]),
            Set([6, 4]), Set([7, 1]), Set([7, 2]), Set([8, 4]),
            Set([8, 5]), Set([9, 0]), Set([9, 1]), Set([10, 5]),
            Set([10, 0]), Set([11, 2]), Set([11, 3]), Set([12, 3]),
            Set([12, 4])
        ]
        return connections.contains(Set([i, j]))
    }
}

// MARK: - Tech Button Style
struct TechButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .brightness(configuration.isPressed ? -0.1 : 0.0)
            .animation(.easeInOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Tech Loading Indicator
struct TechLoadingIndicator: View {
    @State private var rotation = 0.0
    @State private var pulseScale: CGFloat = 1.0
    
    private let cyanColor = Color(red: 0, green: 1.0, blue: 1.0)
    
    var body: some View {
        ZStack {
            // Outer rotating ring
            Circle()
                .stroke(
                    AngularGradient(
                        colors: [cyanColor.opacity(0.0), cyanColor.opacity(0.8), cyanColor.opacity(0.0)],
                        center: .center,
                        startAngle: .degrees(0),
                        endAngle: .degrees(360)
                    ),
                    lineWidth: 3
                )
                .frame(width: 40, height: 40)
                .rotationEffect(.degrees(rotation))
            
            // Inner pulsing circle
            Circle()
                .fill(cyanColor.opacity(0.2))
                .frame(width: 12, height: 12)
                .scaleEffect(pulseScale)
            
            // Center dot
            Circle()
                .fill(cyanColor)
                .frame(width: 4, height: 4)
        }
        .onAppear {
            withAnimation(.linear(duration: 1.5).repeatForever(autoreverses: false)) {
                rotation = 360
            }
            
            withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) {
                pulseScale = 1.3
            }
        }
    }
}

// MARK: - Tech Error Banner
struct TechErrorBanner: View {
    let message: String
    let onDismiss: () -> Void
    
    private let cyanColor = Color(red: 0, green: 1.0, blue: 1.0)
    private let darkCard = Color(red: 25/255, green: 25/255, blue: 40/255)
    private let errorRed = Color(red: 1.0, green: 0.3, blue: 0.3)
    
    var body: some View {
        HStack(spacing: 16) {
            // Error icon con glow
            ZStack {
                Circle()
                    .fill(errorRed.opacity(0.1))
                    .frame(width: 32, height: 32)
                    .overlay(
                        Circle()
                            .stroke(errorRed.opacity(0.3), lineWidth: 1)
                    )
                
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(errorRed)
                    .font(.system(size: 14, weight: .medium))
            }
            
            Text(message)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.white)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            
            Spacer()
            
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .foregroundColor(cyanColor.opacity(0.7))
                    .font(.system(size: 14, weight: .medium))
            }
            .accessibility(label: Text("Chiudi errore"))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(darkCard)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(errorRed.opacity(0.3), lineWidth: 1)
                )
        )
        .padding(.horizontal, 32)
        .shadow(color: errorRed.opacity(0.1), radius: 10, x: 0, y: 5)
    }
}

// MARK: - Haptic Feedback Manager
struct HapticManager {
    static func impact(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        let impactFeedback = UIImpactFeedbackGenerator(style: style)
        impactFeedback.impactOccurred()
    }
    
    static func notification(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        let notificationFeedback = UINotificationFeedbackGenerator()
        notificationFeedback.notificationOccurred(type)
    }
}

