import Foundation
import Supabase

/// Service for managing user profiles and roles
@MainActor
class UserProfileService: ObservableObject {
    @Published var currentProfile: UserProfile?
    @Published var isLoading = false
    @Published var errorMessage: String?
    
    private let supabase: SupabaseClient
    
    var supabaseClient: SupabaseClient {
        return supabase
    }
    
    init(supabase: SupabaseClient) {
        self.supabase = supabase
    }
    
    /// Load the current user's profile
    func loadCurrentUserProfile() async {
        print("🚀 [UserProfileService] loadCurrentUserProfile() called")
        isLoading = true
        errorMessage = nil
        
        do {
            // Check if we have a valid session first
            guard let session = try? await supabase.auth.session else {
                print("⚠️ [UserProfileService] No valid auth session available")
                errorMessage = "Auth session missing"
                isLoading = false
                return
            }
            
            let currentUser = session.user
            print("🔄 [UserProfileService] Loading profile for user: \(currentUser.id)")
            
            // Try to load the profile with retry mechanism
            var profile: UserProfile?
            var retryCount = 0
            let maxRetries = 3
            
            while profile == nil && retryCount < maxRetries {
                do {
                    print("🔍 [UserProfileService] Loading profile for user ID: \(currentUser.id)")
                    let response: [UserProfile] = try await supabase
                        .from("user_profiles")
                        .select()
                        .eq("user_id", value: currentUser.id)
                        .execute()
                        .value
                    
                    print("🔍 [UserProfileService] Query returned \(response.count) profiles")
                    
                    if let foundProfile = response.first {
                        profile = foundProfile
                        print("✅ [UserProfileService] Profile loaded: \(foundProfile.displayNameOrId), Admin: \(foundProfile.isAdmin), AdminRole: \(foundProfile.adminRole)")
                    } else {
                        print("⚠️ [UserProfileService] No profile found for user (attempt \(retryCount + 1)/\(maxRetries))")
                        
                        if retryCount == 0 {
                            // On first attempt, wait a bit for the trigger to create the profile
                            try await Task.sleep(nanoseconds: 1_000_000_000) // 1 second
                        } else {
                            // On subsequent attempts, try to create the profile manually
                            await createDefaultProfile(for: currentUser)
                            // Wait a bit before retrying
                            try await Task.sleep(nanoseconds: 500_000_000) // 0.5 seconds
                        }
                    }
                } catch {
                    print("⚠️ [UserProfileService] Error loading profile (attempt \(retryCount + 1)/\(maxRetries)): \(error.localizedDescription)")
                    
                    if retryCount == maxRetries - 1 {
                        // On last attempt, try to create the profile manually
                        await createDefaultProfile(for: currentUser)
                    } else {
                        // Wait before retrying
                        try await Task.sleep(nanoseconds: 500_000_000) // 0.5 seconds
                    }
                }
                
                retryCount += 1
            }
            
            // Final attempt to load the profile
            if profile == nil {
                let finalResponse: [UserProfile] = try await supabase
                    .from("user_profiles")
                    .select()
                    .eq("user_id", value: currentUser.id)
                    .execute()
                    .value
                
                if let finalProfile = finalResponse.first {
                    profile = finalProfile
                    print("✅ [UserProfileService] Profile loaded on final attempt: \(finalProfile.displayNameOrId)")
                }
            }
            
            currentProfile = profile
            
        } catch {
            print("❌ [UserProfileService] Error loading profile: \(error.localizedDescription)")
            if error.localizedDescription.contains("session") {
                errorMessage = "Auth session missing"
            } else {
                errorMessage = "Failed to load user profile: \(error.localizedDescription)"
            }
        }
        
        isLoading = false
    }
    
    /// Create a default profile for a user
    private func createDefaultProfile(for user: User) async {
        do {
            let newProfile = UserProfile(
                userId: user.id,
                adminRole: false,
                displayName: user.userMetadata["full_name"]?.stringValue ?? user.email
            )
            
            // Use upsert to handle the case where profile already exists
            let response: [UserProfile] = try await supabase
                .from("user_profiles")
                .upsert(newProfile, onConflict: "user_id")
                .select()
                .execute()
                .value
            
            if let createdProfile = response.first {
                currentProfile = createdProfile
                print("✅ [UserProfileService] Default profile created/updated: \(createdProfile.displayNameOrId)")
            }
            
        } catch {
            print("❌ [UserProfileService] Error creating default profile: \(error.localizedDescription)")
            
            // Don't set error message for duplicate key errors since the profile might already exist
            if !error.localizedDescription.contains("duplicate key") && 
               !error.localizedDescription.contains("already exists") {
                errorMessage = "Failed to create user profile: \(error.localizedDescription)"
            } else {
                print("ℹ️ [UserProfileService] Profile might already exist, this is expected")
            }
        }
    }
    
    /// Update the current user's profile
    func updateProfile(adminRole: Bool? = nil, displayName: String? = nil) async -> Bool {
        guard let currentProfile = currentProfile else {
            print("❌ [UserProfileService] No current profile to update")
            return false
        }
        
        isLoading = true
        errorMessage = nil
        
        do {
            var updates: [String: AnyJSON] = [:]
            
            if let adminRole = adminRole {
                updates["admin_role"] = try AnyJSON(adminRole)
            }
            
            if let displayName = displayName {
                updates["display_name"] = try AnyJSON(displayName)
            }
            
            guard !updates.isEmpty else {
                print("⚠️ [UserProfileService] No updates to apply")
                isLoading = false
                return true
            }
            
            print("🔄 [UserProfileService] Updating profile for user: \(currentProfile.id)")
            
            let response: [UserProfile] = try await supabase
                .from("user_profiles")
                .update(updates)
                .eq("user_id", value: currentProfile.id)
                .select()
                .execute()
                .value
            
            if let updatedProfile = response.first {
                self.currentProfile = updatedProfile
                print("✅ [UserProfileService] Profile updated successfully")
                isLoading = false
                return true
            } else {
                print("❌ [UserProfileService] No profile returned after update")
                errorMessage = "Failed to update profile"
                isLoading = false
                return false
            }
            
        } catch {
            print("❌ [UserProfileService] Error updating profile: \(error.localizedDescription)")
            errorMessage = "Failed to update profile: \(error.localizedDescription)"
            isLoading = false
            return false
        }
    }
    
    /// Check if the current user has admin privileges
    var isAdmin: Bool {
        let adminStatus = currentProfile?.isAdmin ?? false
        print("🔍 [UserProfileService] isAdmin check: currentProfile=\(currentProfile?.displayNameOrId ?? "nil"), adminStatus=\(adminStatus)")
        return adminStatus
    }
    
    /// Get the current user's display name
    var displayName: String {
        return currentProfile?.displayNameOrId ?? "Unknown User"
    }
    
    /// Clear the current profile (useful for logout)
    func clearProfile() {
        currentProfile = nil
        errorMessage = nil
    }
    
    /// Refresh the current user's profile
    func refreshProfile() async {
        await loadCurrentUserProfile()
    }
}

// MARK: - Convenience Extensions

extension UserProfileService {
    /// Check if user can perform admin actions
    func canPerformAdminAction() -> Bool {
        return isAdmin
    }
    
    /// Get user role description
    var roleDescription: String {
        return currentProfile?.roleDescription ?? "Unknown"
    }
    
    /// Get user role status
    var roleStatus: UserRoleStatus {
        return currentProfile?.roleStatus ?? .user
    }
}
