import Foundation
import Supabase

/// Centralized configuration for Supabase client
/// Reads configuration from Info.plist for security and maintainability
struct SupabaseConfig {
    
    /// Supabase project URL
    static let url: String = {
        guard let url = Bundle.main.infoDictionary?["SupabaseURL"] as? String else {
            fatalError("SupabaseURL not found in Info.plist. Please add it to your Info.plist file.")
        }
        return url
    }()
    
    /// Supabase anonymous key
    static let anonKey: String = {
        guard let key = Bundle.main.infoDictionary?["SupabaseAnonKey"] as? String else {
            fatalError("SupabaseAnonKey not found in Info.plist. Please add it to your Info.plist file.")
        }
        return key
    }()
    
    /// Creates a configured SupabaseClient instance
    static func createClient() -> SupabaseClient {
        return SupabaseClient(
            supabaseURL: URL(string: url)!,
            supabaseKey: anonKey
        )
    }
}
