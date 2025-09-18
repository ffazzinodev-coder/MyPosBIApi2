import SwiftUI

struct OnboardingView: View {
    let configurationService: BIAPIConfigurationService
    let authManager: AuthManager
    let onDismiss: (() -> Void)?
    
    @Environment(\.dismiss) private var dismiss
    
    @StateObject private var onboardingData = OnboardingData()
    @State private var currentStep: OnboardingStep = .configuration
    @State private var isLoading = false
    @State private var errorMessage: String?
    
    // Animation states
    @State private var logoScale: CGFloat = 0.8
    @State private var logoOpacity: Double = 0.0
    @State private var glowScale: CGFloat = 1.0
    @State private var circuitOpacity: Double = 0.0
    @State private var contentOpacity: Double = 1.0 // Start visible to avoid white screen
    
    // Colors matching existing design system
    private let backgroundColor = Color(red: 10/255, green: 10/255, blue: 26/255) // #0A0A1A
    private let cyanColor = Color(red: 0, green: 1.0, blue: 1.0) // #00FFFF
    private let lightGray = Color(red: 187/255, green: 187/255, blue: 187/255) // #BBBBBB
    private let darkCard = Color(red: 25/255, green: 25/255, blue: 40/255) // #191928
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // Background
                backgroundColor
                    .ignoresSafeArea()
                
                // Background pattern
                backgroundPattern
                    .opacity(circuitOpacity * 0.3)
                
                VStack(spacing: 0) {
                    // Header with logo and progress
                    headerSection(geometry: geometry)
                        .opacity(contentOpacity)
                    
                    // Step content
                    stepContent
                        .opacity(contentOpacity)
                        .animation(.easeInOut(duration: 0.3), value: currentStep)
                    
                    // Navigation buttons
                    navigationSection
                        .opacity(contentOpacity)
                }
            }
        }
        .navigationBarHidden(true)
        .ignoresSafeArea()
        .onAppear {
            print("🎯 [ONBOARDING] OnboardingView appeared")
            startAnimations()
        }
        .alert("Error", isPresented: .constant(errorMessage != nil)) {
            Button("OK") {
                errorMessage = nil
            }
        } message: {
            Text(errorMessage ?? "")
        }
        .overlay {
            if isLoading {
                TechLoadingOverlay(message: "Setting up configuration...")
            }
        }
    }
    
    // MARK: - Header Section
    
    private func headerSection(geometry: GeometryProxy) -> some View {
        VStack(spacing: 20) {
            // Network icon header
            centralNetworkIcon
                .scaleEffect(logoScale)
                .opacity(logoOpacity)
            
            // Welcome text
            VStack(spacing: 8) {
                Text("Welcome to MyPosBIApi")
                    .font(.system(size: 24, weight: .bold, design: .default))
                    .foregroundColor(.white)
                
                Text("Let's set up your first configuration")
                    .font(.system(size: 14, weight: .regular, design: .default))
                    .foregroundColor(lightGray)
            }
            
            // Step progress indicator
            StepProgressView(
                currentStep: currentStep,
                cyanColor: cyanColor,
                darkCard: darkCard
            )
        }
        .padding(.horizontal, 32)
        .padding(.top, max(30, geometry.safeAreaInsets.top + 10))
    }
    
    // MARK: - Step Content
    
    @ViewBuilder
    private var stepContent: some View {
        ScrollView {
            VStack(spacing: 16) {
                switch currentStep {
                case .configuration:
                    Step1ConfigurationView(
                        data: onboardingData,
                        cyanColor: cyanColor,
                        lightGray: lightGray,
                        darkCard: darkCard
                    )
                    
                case .location:
                    Step2LocationView(
                        data: onboardingData,
                        cyanColor: cyanColor,
                        lightGray: lightGray,
                        darkCard: darkCard
                    )
                    
                case .validation:
                    Step3ValidationView(
                        data: onboardingData,
                        cyanColor: cyanColor,
                        lightGray: lightGray,
                        darkCard: darkCard,
                        onComplete: {
                            Task {
                                await completeOnboarding()
                            }
                        },
                        authManager: authManager
                    )
                }
            }
            .padding(.horizontal, 32)
            .padding(.top, 10)
            .padding(.bottom, 80) // Reduced space for navigation buttons
        }
    }
    
    // MARK: - Navigation Section
    
    private var navigationSection: some View {
        VStack(spacing: 12) {
            // Navigation buttons
            HStack(spacing: 16) {
                // Back button (only on step 2 and 3)
                if currentStep != .configuration {
                    Button(action: goToPreviousStep) {
                        HStack(spacing: 8) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 14, weight: .medium))
                            
                            Text("Back")
                                .fontWeight(.medium)
                        }
                        .foregroundColor(cyanColor)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(darkCard)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .stroke(cyanColor.opacity(0.3), lineWidth: 1)
                                )
                        )
                    }
                    .buttonStyle(TechButtonStyle())
                }
                
                Spacer()
                
                // Next/Complete button
                Button(action: {
                    if currentStep == .validation {
                        Task {
                            await completeOnboarding()
                        }
                    } else {
                        // Update errors before attempting to go to next step
                        updateValidationErrors()
                        if isCurrentStepValid() {
                            goToNextStep()
                        }
                    }
                }) {
                    HStack(spacing: 8) {
                        Text(currentStep == .validation ? "Complete Setup" : "Continue")
                            .fontWeight(.semibold)
                        
                        Image(systemName: currentStep == .validation ? "checkmark" : "chevron.right")
                            .font(.system(size: 14, weight: .medium))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(cyanColor)
                            .shadow(color: cyanColor.opacity(0.3), radius: 8, x: 0, y: 4)
                    )
                }
                .buttonStyle(TechButtonStyle())
                .disabled(!isCurrentStepValid() || isLoading)
                .opacity(isCurrentStepValid() ? 1.0 : 0.6)
            }
            
            // Skip Setup button
            Button("Skip Setup") {
                if let onDismiss = onDismiss {
                    onDismiss()
                } else {
                    dismiss()
                }
            }
            .font(.system(size: 14, weight: .medium))
            .foregroundColor(lightGray.opacity(0.7))
            .padding(.top, 8)
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 40)
        .background(
            LinearGradient(
                colors: [backgroundColor.opacity(0), backgroundColor],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }
    
    // MARK: - Background Pattern
    
    private var backgroundPattern: some View {
        ZStack {
            // Circuit pattern
            ForEach(0..<6, id: \.self) { i in
                Circle()
                    .fill(cyanColor.opacity(0.05))
                    .frame(width: CGFloat(15 + i * 12), height: CGFloat(15 + i * 12))
                    .position(
                        x: CGFloat.random(in: 50...350),
                        y: CGFloat.random(in: 100...700)
                    )
            }
            
            // Connecting lines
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
    
    // MARK: - Central Network Icon
    
    private var centralNetworkIcon: some View {
        ZStack {
            // Outer glow circle
            Circle()
                .stroke(
                    LinearGradient(
                        colors: [cyanColor.opacity(0.6), cyanColor.opacity(0.2)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 2
                )
                .frame(width: 100, height: 100)
                .shadow(color: cyanColor.opacity(0.3), radius: 8, x: 0, y: 0)
                .scaleEffect(glowScale)
            
            // Inner background circle
            Circle()
                .fill(
                    RadialGradient(
                        colors: [backgroundColor.opacity(0.8), backgroundColor],
                        center: .center,
                        startRadius: 10,
                        endRadius: 45
                    )
                )
                .frame(width: 90, height: 90)
            
            // Network icon
            networkIcon
                .frame(width: 60, height: 60)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                glowScale = 1.03
            }
        }
    }
    
    // MARK: - Network Icon
    
    private var networkIcon: some View {
        ZStack {
            let nodes: [(CGFloat, CGFloat)] = [
                (0, -20), (15, -10), (15, 10), (0, 20),
                (-15, 10), (-15, -10), (0, 0), (25, 0),
                (-25, 0), (12, -16), (-12, -16), (12, 16), (-12, 16)
            ]
            
            // Connections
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
            
            // Nodes
            ForEach(Array(nodes.enumerated()), id: \.offset) { index, position in
                Circle()
                    .fill(Color.white)
                    .frame(width: index == 6 ? 5 : 3, height: index == 6 ? 5 : 3)
                    .position(x: 30 + position.0, y: 30 + position.1)
            }
        }
    }
    
    // MARK: - Helper Functions
    
    private func shouldConnect(_ i: Int, _ j: Int) -> Bool {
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
    
    private func startAnimations() {
        withAnimation(.easeOut(duration: 1.2)) {
            circuitOpacity = 1.0
        }
        
        withAnimation(.easeOut(duration: 1.0).delay(0.3)) {
            logoScale = 1.0
            logoOpacity = 1.0
        }
        
        // contentOpacity starts at 1.0 to avoid white screen
        // No need to animate it
    }
    
    private func isCurrentStepValid() -> Bool {
        switch currentStep {
        case .configuration:
            return onboardingData.validateStep1().isValid
        case .location:
            return onboardingData.validateStep2().isValid
        case .validation:
            return onboardingData.validateStep1().isValid && 
                   onboardingData.validateStep2().isValid && 
                   onboardingData.testCompletedSuccessfully
        }
    }
    
    private func goToNextStep() {
        withAnimation(.easeInOut(duration: 0.3)) {
            if let nextStep = OnboardingStep(rawValue: currentStep.rawValue + 1) {
                currentStep = nextStep
                // Clear errors when moving to next step
                onboardingData.validationErrors = []
            }
        }
    }
    
    private func updateValidationErrors() {
        switch currentStep {
        case .configuration:
            let validation = onboardingData.validateStep1()
            onboardingData.validationErrors = validation.errors
        case .location:
            let validation = onboardingData.validateStep2()
            onboardingData.validationErrors = validation.errors
        case .validation:
            let step1 = onboardingData.validateStep1()
            let step2 = onboardingData.validateStep2()
            onboardingData.validationErrors = step1.errors + step2.errors
        }
    }
    
    private func goToPreviousStep() {
        withAnimation(.easeInOut(duration: 0.3)) {
            if let previousStep = OnboardingStep(rawValue: currentStep.rawValue - 1) {
                currentStep = previousStep
            }
        }
    }
    
    private func completeOnboarding() async {
        guard isCurrentStepValid() else { return }
        
        isLoading = true
        
        // If the test was already completed successfully, the configuration is already saved
        if onboardingData.testCompletedSuccessfully {
            print("🎯 [ONBOARDING] Test was already successful, configuration already saved")
            if let onDismiss = onDismiss {
                onDismiss()
            } else {
                dismiss()
            }
            isLoading = false
            return
        }
        
        // Otherwise, save the configuration now
        let userId = authManager.currentUser?.id.uuidString
        var configuration = onboardingData.toBIAPIConfiguration(userId: userId)
        
        // Check if this is the first configuration for this user
        let existingConfigurations = configurationService.configurations.filter { $0.userId == userId }
        if existingConfigurations.isEmpty {
            // This is the first configuration, set it as active
            configuration = BIAPIConfiguration(
                id: configuration.id,
                configurationName: configuration.configurationName,
                baseURL: configuration.baseURL,
                orgIdentifier: configuration.orgIdentifier,
                authURL: configuration.authURL,
                clientId: configuration.clientId,
                clientSecret: configuration.clientSecret,
                isActive: true, // Set as active since it's the first
                createdAt: configuration.createdAt,
                userId: configuration.userId,
                oracleUsername: configuration.oracleUsername,
                oraclePassword: configuration.oraclePassword,
                locRefBlacklist: configuration.locRefBlacklist,
                defaultLocRef: configuration.defaultLocRef,
                useQuarterHourForSales: configuration.useQuarterHourForSales
            )
            print("🎯 [ONBOARDING] First configuration for user, setting as active")
        }
        
        let success = await configurationService.saveConfiguration(configuration)
        
        if success {
            if let onDismiss = onDismiss {
                onDismiss()
            } else {
                dismiss()
            }
        } else {
            errorMessage = configurationService.errorMessage ?? "Failed to save configuration"
        }
        
        isLoading = false
    }
}

// MARK: - Step Progress View

struct StepProgressView: View {
    let currentStep: OnboardingStep
    let cyanColor: Color
    let darkCard: Color
    
    private let backgroundColor = Color(red: 10/255, green: 10/255, blue: 26/255) // #0A0A1A
    
    var body: some View {
        HStack(spacing: 0) {
            ForEach(OnboardingStep.allCases, id: \.rawValue) { step in
                HStack(spacing: 0) {
                    // Step circle
                    ZStack {
                        Circle()
                            .fill(step.rawValue <= currentStep.rawValue ? cyanColor : darkCard)
                            .frame(width: 32, height: 32)
                            .overlay(
                                Circle()
                                    .stroke(
                                        step.rawValue <= currentStep.rawValue ? cyanColor : Color.gray.opacity(0.3),
                                        lineWidth: 2
                                    )
                            )
                        
                        if step.rawValue < currentStep.rawValue {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(backgroundColor)
                        } else {
                            Text("\(step.rawValue)")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(step.rawValue <= currentStep.rawValue ? backgroundColor : Color.gray)
                        }
                    }
                    
                    // Connecting line
                    if step != OnboardingStep.allCases.last {
                        Rectangle()
                            .fill(step.rawValue < currentStep.rawValue ? cyanColor : Color.gray.opacity(0.3))
                            .frame(height: 2)
                            .animation(.easeInOut(duration: 0.3), value: currentStep)
                    }
                }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: currentStep)
    }
}

// MARK: - Tech Loading Overlay

struct TechLoadingOverlay: View {
    let message: String
    
    @State private var rotation = 0.0
    @State private var pulseScale: CGFloat = 1.0
    
    private let cyanColor = Color(red: 0, green: 1.0, blue: 1.0)
    private let backgroundColor = Color(red: 10/255, green: 10/255, blue: 26/255)
    
    var body: some View {
        ZStack {
            backgroundColor.opacity(0.9)
                .ignoresSafeArea()
            
            VStack(spacing: 20) {
                // Loading indicator
                ZStack {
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
                        .frame(width: 50, height: 50)
                        .rotationEffect(.degrees(rotation))
                    
                    Circle()
                        .fill(cyanColor.opacity(0.2))
                        .frame(width: 16, height: 16)
                        .scaleEffect(pulseScale)
                    
                    Circle()
                        .fill(cyanColor)
                        .frame(width: 6, height: 6)
                }
                
                Text(message)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.center)
            }
            .padding(32)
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