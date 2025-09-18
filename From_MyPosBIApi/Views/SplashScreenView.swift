import SwiftUI

struct SplashScreenView: View {
    @StateObject private var initManager = AppInitializationManager()
    @State private var logoScale: CGFloat = 0.8
    @State private var logoOpacity: Double = 0.0
    @State private var circuitOpacity: Double = 0.0
    @State private var glowScale: CGFloat = 1.0
    @State private var showProgress = false
    
    // Custom colors secondo le specifiche
    private let backgroundColor = Color(red: 10/255, green: 10/255, blue: 26/255) // #0A0A1A
    private let cyanColor = Color(red: 0, green: 1.0, blue: 1.0) // #00FFFF
    private let lightGray = Color(red: 187/255, green: 187/255, blue: 187/255) // #BBBBBB
    private let progressTrackColor = Color(red: 51/255, green: 51/255, blue: 51/255) // #333333
    
    var body: some View {
        ZStack {
            // Sfondo principale scuro
            backgroundColor
                .ignoresSafeArea()
            
            // Background pattern circuitboard/neural network
            backgroundPattern
                .opacity(circuitOpacity)
            
            VStack(spacing: 0) {
                Spacer()
                
                // Icona centrale con cerchio glow
                centralIcon
                    .scaleEffect(logoScale)
                    .opacity(logoOpacity)
                
                // Titolo app
                Text("MyPosBIApi")
                    .font(.system(size: 34, weight: .bold, design: .default))
                    .foregroundColor(.white)
                    .padding(.top, 28)
                    .opacity(logoOpacity)
                
                // Sottotitolo
                Text("Data-Driven Decisions")
                    .font(.system(size: 17, weight: .regular, design: .default))
                    .foregroundColor(lightGray)
                    .padding(.top, 10)
                    .opacity(logoOpacity)
                
                Spacer()
                
                // Progress section
                if showProgress {
                    VStack(spacing: 10) {
                        // Progress bar custom
                        customProgressBar
                        
                        // Status text
                        Text("Initializing...")
                            .font(.system(size: 14, weight: .regular, design: .default))
                            .foregroundColor(Color(red: 170/255, green: 170/255, blue: 170/255))
                    }
                    .padding(.horizontal, 40)
                    .padding(.bottom, 70)
                    .opacity(logoOpacity)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
        }
        .onAppear {
            startInitialization()
        }
        .fullScreenCover(isPresented: $initManager.isAppReady) {
            ContentView()
        }
    }
    
    // MARK: - Background Pattern
    private var backgroundPattern: some View {
        ZStack {
            // Circuit pattern con linee e nodi
            ForEach(0..<8, id: \.self) { i in
                Circle()
                    .fill(cyanColor.opacity(0.1))
                    .frame(width: CGFloat(20 + i * 15), height: CGFloat(20 + i * 15))
                    .position(
                        x: CGFloat.random(in: 50...350),
                        y: CGFloat.random(in: 100...700)
                    )
            }
            
            // Linee connettive
            ForEach(0..<12, id: \.self) { i in
                Rectangle()
                    .fill(cyanColor.opacity(0.05))
                    .frame(width: CGFloat.random(in: 80...200), height: 1)
                    .rotationEffect(.degrees(Double.random(in: 0...360)))
                    .position(
                        x: CGFloat.random(in: 50...350),
                        y: CGFloat.random(in: 100...700)
                    )
            }
        }
    }
    
    // MARK: - Central Icon
    private var centralIcon: some View {
        ZStack {
            // Cerchio glow esterno
            Circle()
                .stroke(
                    LinearGradient(
                        colors: [cyanColor.opacity(0.7), cyanColor.opacity(0.2)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 2
                )
                .frame(width: 190, height: 190)
                .shadow(color: cyanColor.opacity(0.5), radius: 15, x: 0, y: 0)
                .scaleEffect(glowScale)
            
            // Background interno del cerchio
            Circle()
                .fill(
                    RadialGradient(
                        colors: [backgroundColor.opacity(0.8), backgroundColor],
                        center: .center,
                        startRadius: 20,
                        endRadius: 90
                    )
                )
                .frame(width: 180, height: 180)
            
            // Network icon interno
            networkIcon
                .frame(width: 110, height: 110)
        }
        .onAppear {
            // Animazione pulsante del glow
            withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                glowScale = 1.05
            }
        }
    }
    
    // MARK: - Network Icon
    private var networkIcon: some View {
        ZStack {
            // Nodi del network
            let nodes: [(CGFloat, CGFloat)] = [
                (0, -30), (25, -15), (25, 15), (0, 30),
                (-25, 15), (-25, -15), (0, 0), (40, 0),
                (-40, 0), (20, -25), (-20, -25), (20, 25), (-20, 25)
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
                    .frame(width: index == 6 ? 8 : 5, height: index == 6 ? 8 : 5)
                    .position(x: 55 + position.0, y: 55 + position.1)
            }
        }
    }
    
    // MARK: - Custom Progress Bar
    private var customProgressBar: some View {
        ZStack(alignment: .leading) {
            // Background track
            RoundedRectangle(cornerRadius: 3)
                .fill(progressTrackColor)
                .frame(width: 220, height: 5)
            
            // Progress fill
            RoundedRectangle(cornerRadius: 3)
                .fill(cyanColor)
                .frame(width: 220 * initManager.initializationProgress, height: 5)
                .animation(.easeInOut(duration: 0.3), value: initManager.initializationProgress)
        }
    }
    
    // MARK: - Initialization
    private func startInitialization() {
        // Animazione background pattern
        withAnimation(.easeOut(duration: 1.0)) {
            circuitOpacity = 1.0
        }
        
        // Animazione logo entrance
        withAnimation(.easeOut(duration: 0.8).delay(0.2)) {
            logoScale = 1.0
            logoOpacity = 1.0
        }
        
        // Mostra progress dopo un momento
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
            withAnimation(.easeInOut(duration: 0.4)) {
                showProgress = true
            }
        }
        
        // Start app initialization
        Task {
            await initManager.initializeApp()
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

#Preview {
    SplashScreenView()
}
