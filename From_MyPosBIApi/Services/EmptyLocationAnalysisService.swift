import Foundation
import Supabase

/// Service for managing empty location analysis data
/// Tracks locations that are active in master data but have no sales data
@MainActor
class EmptyLocationAnalysisService: ObservableObject {
    private let supabase = SupabaseConfig.createClient()
    
    /// Clear existing analysis data for a specific date and organization
    func clearExistingAnalysis(
        orgIdentifier: String,
        businessDate: Date
    ) async throws {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let dateString = dateFormatter.string(from: businessDate)
        
        try await supabase
            .from("empty_locations_analysis")
            .delete()
            .eq("org_identifier", value: orgIdentifier)
            .eq("business_date", value: dateString)
            .execute()
        
        print("🧹 [EMPTY_LOCATIONS] Cleared existing analysis for \(orgIdentifier) on \(dateString)")
    }
    
    /// Save empty location analysis results
    func saveEmptyLocations(
        emptyLocations: [EmptyLocationEntry],
        orgIdentifier: String,
        businessDate: Date
    ) async throws {
        guard !emptyLocations.isEmpty else {
            print("ℹ️ [EMPTY_LOCATIONS] No empty locations to save for \(orgIdentifier)")
            return
        }
        
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let dateString = dateFormatter.string(from: businessDate)
        
        // Convert to insertion format
        let insertData = emptyLocations.map { location in
            EmptyLocationInsertData(
                business_date: dateString,
                org_identifier: orgIdentifier,
                loc_ref: location.locRef,
                location_name: location.locationName
            )
        }
        
        try await supabase
            .from("empty_locations_analysis")
            .insert(insertData)
            .execute()
        
        print("💾 [EMPTY_LOCATIONS] ✅ Saved \(emptyLocations.count) empty locations for \(orgIdentifier) on \(dateString)")
    }
    
    /// Get empty locations for a specific date and organization
    func getEmptyLocations(
        orgIdentifier: String,
        businessDate: Date
    ) async throws -> [EmptyLocationAnalysisData] {
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd"
        let dateString = dateFormatter.string(from: businessDate)
        
        let result: [EmptyLocationAnalysisData] = try await supabase
            .from("empty_locations_analysis")
            .select()
            .eq("org_identifier", value: orgIdentifier)
            .eq("business_date", value: dateString)
            .order("loc_ref")
            .execute()
            .value
        
        return result
    }
    
    /// Get summary statistics for empty locations
    func getEmptyLocationsSummary(
        orgIdentifier: String,
        businessDate: Date
    ) async throws -> EmptyLocationsSummary {
        let emptyLocations = try await getEmptyLocations(
            orgIdentifier: orgIdentifier,
            businessDate: businessDate
        )
        
        return EmptyLocationsSummary(
            totalEmptyLocations: emptyLocations.count,
            businessDate: businessDate,
            orgIdentifier: orgIdentifier,
            lastAnalysis: emptyLocations.first?.extractionTimestamp
        )
    }
    
    /// Get dynamic blacklist based on empty_locations_summary view
    /// Returns location references that exceed the specified threshold
    func getDynamicBlacklist(
        orgIdentifier: String,
        threshold: Int
    ) async throws -> [String] {
        let result: [DynamicBlacklistLocation] = try await supabase
            .from("empty_locations_summary")
            .select("loc_ref, empty_days_count")
            .eq("org_identifier", value: orgIdentifier)
            .gte("empty_days_count", value: threshold)
            .order("empty_days_count", ascending: false)
            .execute()
            .value
        
        let blacklistedLocRefs = result.map { $0.locRef }
        
        print("🚫 [DYNAMIC_BLACKLIST] Found \(blacklistedLocRefs.count) locations to blacklist (threshold: >\(threshold) empty days)")
        if !blacklistedLocRefs.isEmpty {
            let examples = Array(blacklistedLocRefs.prefix(5))
            print("🚫 [DYNAMIC_BLACKLIST] Examples: \(examples.joined(separator: ", "))")
        }
        
        return blacklistedLocRefs
    }
}

// MARK: - Data Models

/// Represents an empty location entry for analysis
struct EmptyLocationEntry {
    let locRef: String
    let locationName: String?
}

/// Data structure for Supabase insertion
private struct EmptyLocationInsertData: Codable {
    let business_date: String
    let org_identifier: String
    let loc_ref: String
    let location_name: String?
}

/// Data structure for Supabase query results
struct EmptyLocationAnalysisData: Codable, Identifiable {
    let id: String
    let businessDate: String
    let orgIdentifier: String
    let locRef: String
    let locationName: String?
    let extractionTimestamp: String
    let createdAt: String
    
    enum CodingKeys: String, CodingKey {
        case id
        case businessDate = "business_date"
        case orgIdentifier = "org_identifier"
        case locRef = "loc_ref"
        case locationName = "location_name"
        case extractionTimestamp = "extraction_timestamp"
        case createdAt = "created_at"
    }
}

/// Summary statistics for empty locations analysis
struct EmptyLocationsSummary {
    let totalEmptyLocations: Int
    let businessDate: Date
    let orgIdentifier: String
    let lastAnalysis: String?
}

/// Data structure for dynamic blacklist query results
private struct DynamicBlacklistLocation: Codable {
    let locRef: String
    let emptyDaysCount: Int
    
    enum CodingKeys: String, CodingKey {
        case locRef = "loc_ref"
        case emptyDaysCount = "empty_days_count"
    }
}