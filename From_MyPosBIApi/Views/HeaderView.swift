import SwiftUI
import Supabase

struct HeaderView: View {
    let user: User?
    let activeConfiguration: BIAPIConfiguration?
    let authManager: AuthManager
    let configurationService: BIAPIConfigurationService
    @Binding var showingConfigMenu: Bool
    @State private var showingLogoutAlert = false
    
    var body: some View {
        VStack(spacing: 0) {
            // Top header with user info and config
            HStack(alignment: .center, spacing: DesignSystem.Spacing.lg) {
                // User Avatar and Info (Clickable for logout)
                Button(action: {
                    showingLogoutAlert = true
                }) {
                    HStack(spacing: DesignSystem.Spacing.md) {
                        // User Avatar
                        Group {
                            if let user = user,
                               let avatarUrl = user.userMetadata["avatar_url"]?.stringValue,
                               let url = URL(string: avatarUrl) {
                                // Avatar da Supabase Auth
                                AsyncImage(url: url) { image in
                                    image
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                } placeholder: {
                                    // Fallback con iniziali durante il caricamento
                                    Circle()
                                        .fill(
                                            LinearGradient(
                                                gradient: Gradient(colors: [
                                                    Color.accentColor.opacity(0.8),
                                                    Color.accentColor
                                                ]),
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .overlay(
                                            Text(userInitials)
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundColor(.white)
                                        )
                                }
                                .frame(width: DesignSystem.Layout.avatarSize, height: DesignSystem.Layout.avatarSize)
                                .clipShape(Circle())
                            } else {
                                // Fallback con iniziali se non c'è avatar
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            gradient: Gradient(colors: [
                                                Color.accentColor.opacity(0.8),
                                                Color.accentColor
                                            ]),
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: DesignSystem.Layout.avatarSize, height: DesignSystem.Layout.avatarSize)
                                    .overlay(
                                        Text(userInitials)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(.white)
                                    )
                            }
                        }
                        
                        // User name and greeting
                        VStack(alignment: .leading, spacing: DesignSystem.Spacing.xxs) {
                            Text(greeting)
                                .font(DesignSystem.Typography.labelLarge)
                                .foregroundColor(.secondary)
                            
                            Text(displayName)
                                .font(DesignSystem.Typography.headlineSmall)
                                .foregroundColor(.primary)
                        }
                        
                        // Small logout icon hint
                        Image(systemName: "power")
                            .font(.system(size: DesignSystem.Layout.smallIconSize, weight: .medium))
                            .foregroundColor(.secondary)
                            .opacity(0.6)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Account")
                .accessibilityHint("Double tap to logout")
                
                Spacer()
                
                // Active Configuration Badge (Clickable for switching)
                if let config = activeConfiguration {
                    ActiveConfigBadge(
                        configuration: config,
                        showingMenu: $showingConfigMenu
                    )
                } else {
                    NoConfigBadge()
                }
            }
            .padding(.horizontal, DesignSystem.Spacing.lg)
            .padding(.vertical, DesignSystem.Spacing.md)
            
            // Subtle divider
            Rectangle()
                .fill(Color(.systemGray5))
                .frame(height: 0.5)
                .opacity(0.6)
        }
        .background(Color(.systemBackground))
        .alert("Logout", isPresented: $showingLogoutAlert) {
            Button("Cancel", role: .cancel) { }
            Button("Logout", role: .destructive) {
                Task {
                    await authManager.signOut()
                }
            }
        } message: {
            Text("Are you sure you want to logout?")
        }
    }
    
    // MARK: - Computed Properties
    
    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        
        switch hour {
        case 5..<12:
            return "Good morning"
        case 12..<17:
            return "Good afternoon"
        case 17..<21:
            return "Good evening"
        default:
            return "Good evening"
        }
    }
    
    private var displayName: String {
        if let email = user?.email {
            // Extract first part of email before @
            let components = email.components(separatedBy: "@")
            if let firstPart = components.first, !firstPart.isEmpty {
                return firstPart.capitalized
            }
        }
        return "User"
    }
    
    private var userInitials: String {
        if let email = user?.email {
            let components = email.components(separatedBy: "@")
            if let firstPart = components.first, !firstPart.isEmpty {
                let nameComponents = firstPart.components(separatedBy: ".")
                if nameComponents.count >= 2 {
                    let firstInitial = String(nameComponents[0].prefix(1)).uppercased()
                    let lastInitial = String(nameComponents[1].prefix(1)).uppercased()
                    return firstInitial + lastInitial
                } else {
                    return String(firstPart.prefix(2)).uppercased()
                }
            }
        }
        return "U"
    }
}

// MARK: - Active Configuration Badge

struct ActiveConfigBadge: View {
    let configuration: BIAPIConfiguration
    @Binding var showingMenu: Bool
    
    var body: some View {
        Button(action: {
            // Haptic feedback per migliorare l'esperienza utente
            let impactFeedback = UIImpactFeedbackGenerator(style: .light)
            impactFeedback.impactOccurred()
            
            withAnimation(DesignSystem.Animation.spring) {
                showingMenu.toggle()
            }
        }) {
            HStack(spacing: DesignSystem.Spacing.xs) {
                StatusIndicator(isActive: true, color: .green)
                
                Text(configuration.configurationName)
                    .font(DesignSystem.Typography.labelLarge)
                    .foregroundColor(.primary)
                
                // Icona dropdown per indicare che è cliccabile
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.secondary)
                    .rotationEffect(.degrees(showingMenu ? 180 : 0))
                    .animation(DesignSystem.Animation.quick, value: showingMenu)
            }
        }
        .buttonStyle(.plain)
        .badgeStyle(backgroundColor: .green)
        .accessibilityLabel("Configuration selector")
        .accessibilityHint("Double tap to show configuration options")
        .accessibilityValue("Currently selected: \(configuration.configurationName)")
    }
}

// MARK: - No Configuration Badge

struct NoConfigBadge: View {
    var body: some View {
        HStack(spacing: DesignSystem.Spacing.xs) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: DesignSystem.Layout.smallIconSize - 2))
                .foregroundColor(.orange)
            
            Text("No Config")
                .font(DesignSystem.Typography.labelLarge)
                .foregroundColor(.primary)
        }
        .badgeStyle(backgroundColor: .orange)
    }
}

// MARK: - Configuration Menu

struct ConfigurationMenu: View {
    let configuration: BIAPIConfiguration
    let configurationService: BIAPIConfigurationService
    @Binding var showingMenu: Bool
    
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.md) {
            // Header minimale
            HStack {
                Text("Switch Configuration")
                    .font(DesignSystem.Typography.headlineSmall)
                    .foregroundColor(.primary)
                
                Spacer()
                
                Button(action: {
                    showingMenu = false
                }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, DesignSystem.Spacing.lg)
            .padding(.vertical, DesignSystem.Spacing.sm)
            
            // Configuration List - solo le configurazioni
            VStack(spacing: DesignSystem.Spacing.xs) {
                ForEach(configurationService.configurations) { config in
                    Button(action: {
                        Task {
                            await activateConfiguration(config)
                        }
                    }) {
                        HStack(spacing: DesignSystem.Spacing.md) {
                            // Status indicator
                            Circle()
                                .fill(config.id == configuration.id ? Color.green : Color(.systemGray4))
                                .frame(width: 8, height: 8)
                            
                            // Configuration info
                            VStack(alignment: .leading, spacing: 2) {
                                Text(config.configurationName)
                                    .font(DesignSystem.Typography.bodyMedium)
                                    .foregroundColor(.primary)
                                    .lineLimit(1)
                                
                                Text(config.orgIdentifier)
                                    .font(DesignSystem.Typography.labelMedium)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            
                            Spacer()
                            
                            // Active indicator
                            if config.id == configuration.id {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.green)
                            }
                        }
                        .padding(.horizontal, DesignSystem.Spacing.lg)
                        .padding(.vertical, DesignSystem.Spacing.sm)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(width: 280)
    }
    
    private func activateConfiguration(_ config: BIAPIConfiguration) async {
        // Only activate if it's different from current
        if config.id != configuration.id {
            let _ = await configurationService.setActiveConfiguration(config)
            showingMenu = false
        }
    }
}



