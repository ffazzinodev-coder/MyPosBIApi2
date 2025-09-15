import SwiftUI

struct WelcomeView: View {
    var onContinue: () -> Void
    @State private var showButton = false

    var body: some View {
        ZStack {
            LinearGradient(
                gradient: Gradient(colors: [Color.purple.opacity(0.9), Color.blue.opacity(0.9)]),
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 24) {
                VStack(spacing: 12) {
                    Text("MyPos BIAPI")
                        .font(.system(size: 48, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .shadow(radius: 8)

                    Text("Business insights made simple and fast")
                        .font(.title3.weight(.medium))
                        .foregroundColor(.white.opacity(0.9))
                }

                HStack(spacing: 16) {
                    FeaturePill(icon: "chart.bar.fill", text: "KPI")
                    FeaturePill(icon: "bolt.fill", text: "Realtime")
                    FeaturePill(icon: "lock.fill", text: "Safe")
                }

                Spacer()

                if showButton {
                    Button(action: onContinue) {
                        Text("Start")
                            .font(.headline)
                            .foregroundColor(.white)
                            .padding(.horizontal, 32)
                            .padding(.vertical, 14)
                            .background(Color.white.opacity(0.2))
                            .background(.ultraThinMaterial)
                            .clipShape(Capsule())
                            .overlay(
                                Capsule().stroke(Color.white.opacity(0.5), lineWidth: 1)
                            )
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .padding(32)
        }
        .task {
            try? await Task.sleep(nanoseconds: 2_000_000_000) // 2s delay
            withAnimation(.spring()) { showButton = true }
        }
    }
}

private struct FeaturePill: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).imageScale(.small)
            Text(text)
                .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .foregroundColor(.white)
        .background(Color.white.opacity(0.15))
        .clipShape(Capsule())
    }
}

struct WelcomeView_Previews: PreviewProvider {
    static var previews: some View {
        WelcomeView(onContinue: {})
    }
}

