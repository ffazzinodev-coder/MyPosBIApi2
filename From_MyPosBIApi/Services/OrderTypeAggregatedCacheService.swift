import Foundation
import Supabase
import SwiftUI

/// Service for managing aggregated OrderType cache in Supabase
/// Pre-processes and stores OrderType data for ultra-fast retrieval
@MainActor
class OrderTypeAggregatedCacheService: ObservableObject {
    private let supabase: SupabaseClient
    
    init(supabase: SupabaseClient) {
        self.supabase = supabase
    }
    
    // MARK: - Write Operations
    
    /// Salva dati OrderType aggregati in cache Supabase
    func saveOrderTypeAggregatedData(
        extractedOrderTypes: [OrderTypeAggregated],
        orgIdentifier: String,
        businessDate: Date,
        configurationId: UUID,
        dataSource: OrderTypeDataSource = .guestChecks,
        orderTypeMappingService: OrderTypeMappingService?
    ) async -> Bool {
        
        print("💾 [ORDER_TYPE_AGG_CACHE] Starting save for \(extractedOrderTypes.count) order types")
        print("💾 [ORDER_TYPE_AGG_CACHE] Org: \(orgIdentifier), Date: \(dateString(from: businessDate)), Config: \(configurationId)")
        
        guard !extractedOrderTypes.isEmpty else {
            print("⚠️ [ORDER_TYPE_AGG_CACHE] No order types to save")
            return true
        }
        
        do {
            // Converti OrderTypeAggregated in cache records
            let cacheRecords = convertOrderTypesToCacheRecords(
                orderTypes: extractedOrderTypes,
                orgIdentifier: orgIdentifier,
                businessDate: businessDate,
                configurationId: configurationId,
                dataSource: dataSource,
                orderTypeMappingService: orderTypeMappingService
            )
            
            print("💾 [ORDER_TYPE_AGG_CACHE] Converted to \(cacheRecords.count) cache records")
            
            // Batch upsert in Supabase
            let success = await batchUpsertCacheRecords(cacheRecords)
            
            if success {
                print("✅ [ORDER_TYPE_AGG_CACHE] Successfully saved \(cacheRecords.count) records")
            } else {
                print("❌ [ORDER_TYPE_AGG_CACHE] Failed to save records")
            }
            
            return success
            
        } catch {
            print("❌ [ORDER_TYPE_AGG_CACHE] Error saving aggregated data: \(error)")
            return false
        }
    }
    
    /// Batch upsert di cache records in Supabase
    private func batchUpsertCacheRecords(_ records: [OrderTypeAggregatedCacheRecord]) async -> Bool {
        do {
            // Prima elimina i record esistenti per questa data/config per evitare stale data
            _ = await clearCacheForDate(
                orgIdentifier: records.first?.orgIdentifier ?? "",
                businessDate: records.first?.businessDate ?? Date(),
                configurationId: records.first?.configurationId ?? UUID()
            )
            
            // Poi inserisce i nuovi record
            try await supabase
                .from("order_type_aggregated_cache")
                .insert(records)
                .execute()
            
            return true
            
        } catch {
            print("❌ [ORDER_TYPE_AGG_CACHE] Batch upsert failed: \(error)")
            print("❌ [ORDER_TYPE_AGG_CACHE] Error details: \(error.localizedDescription)")
            return false
        }
    }
    
    // MARK: - Read Operations
    
    /// Recupera dati OrderType aggregati dalla cache
    func getOrderTypeAggregatedData(
        orgIdentifier: String,
        businessDate: Date,
        configurationId: UUID,
        locationFilter: String? = nil
    ) async -> [OrderTypeAggregated] {
        
        print("📖 [ORDER_TYPE_AGG_CACHE] Loading cached data for org: \(orgIdentifier), date: \(dateString(from: businessDate))")
        if let filter = locationFilter {
            print("📖 [ORDER_TYPE_AGG_CACHE] 📍 With location filter: \(filter)")
        }
        
        do {
            let response: [OrderTypeAggregatedCacheRecord] = try await supabase
                .from("order_type_aggregated_cache")
                .select()
                .eq("org_identifier", value: orgIdentifier)
                .eq("business_date", value: dateString(from: businessDate))
                .eq("configuration_id", value: configurationId)
                .order("total_sales", ascending: false) // Order by sales DESC
                .execute()
                .value
            
            print("📖 [ORDER_TYPE_AGG_CACHE] Retrieved \(response.count) cached records")
            
            // Converti in OrderTypeAggregated e applica location filter se necessario
            var orderTypes = response.map { record in
                record.toOrderTypeAggregated()
            }
            
            // Applica location filter se specificato
            if let locationFilter = locationFilter {
                print("📖 [ORDER_TYPE_AGG_CACHE] Applying location filter: \(locationFilter)")
                orderTypes = applyLocationFilter(orderTypes, locationFilter: locationFilter)
                print("📖 [ORDER_TYPE_AGG_CACHE] After filter: \(orderTypes.count) order types")
            }
            
            return orderTypes
            
        } catch {
            print("❌ [ORDER_TYPE_AGG_CACHE] Error loading cached data: \(error)")
            return []
        }
    }
    
    /// Recupera dati per un range di date (per chart a 7 giorni)
    func getOrderTypeAggregatedDataRange(
        orgIdentifier: String,
        startDate: Date,
        endDate: Date,
        configurationId: UUID
    ) async -> [Date: [OrderTypeAggregated]] {
        
        print("📊 [ORDER_TYPE_AGG_CACHE] Loading date range: \(dateString(from: startDate)) to \(dateString(from: endDate))")
        
        do {
            let response: [OrderTypeAggregatedCacheRecord] = try await supabase
                .from("order_type_aggregated_cache")
                .select()
                .eq("org_identifier", value: orgIdentifier)
                .eq("configuration_id", value: configurationId)
                .gte("business_date", value: dateString(from: startDate))
                .lte("business_date", value: dateString(from: endDate))
                .order("business_date", ascending: true)
                .order("total_sales", ascending: false)
                .execute()
                .value
            
            // Raggruppa per data
            var resultsByDate: [Date: [OrderTypeAggregated]] = [:]
            
            for record in response {
                let orderType = record.toOrderTypeAggregated()
                if resultsByDate[record.businessDate] == nil {
                    resultsByDate[record.businessDate] = []
                }
                resultsByDate[record.businessDate]?.append(orderType)
            }
            
            print("📊 [ORDER_TYPE_AGG_CACHE] Retrieved data for \(resultsByDate.count) dates")
            return resultsByDate
            
        } catch {
            print("❌ [ORDER_TYPE_AGG_CACHE] Error loading date range: \(error)")
            return [:]
        }
    }
    
    // MARK: - Cache Management
    
    /// Elimina cache per una data specifica
    func clearCacheForDate(
        orgIdentifier: String,
        businessDate: Date,
        configurationId: UUID
    ) async -> Bool {
        
        do {
            try await supabase
                .from("order_type_aggregated_cache")
                .delete()
                .eq("org_identifier", value: orgIdentifier)
                .eq("business_date", value: dateString(from: businessDate))
                .eq("configuration_id", value: configurationId)
                .execute()
            
            print("🗑️ [ORDER_TYPE_AGG_CACHE] Cleared cache for date: \(dateString(from: businessDate))")
            return true
            
        } catch {
            print("❌ [ORDER_TYPE_AGG_CACHE] Error clearing cache: \(error)")
            return false
        }
    }
    
    /// Elimina tutta la cache per una configurazione
    func clearAllCacheForConfiguration(configurationId: UUID) async -> Bool {
        do {
            try await supabase
                .from("order_type_aggregated_cache")
                .delete()
                .eq("configuration_id", value: configurationId)
                .execute()
            
            print("🗑️ [ORDER_TYPE_AGG_CACHE] Cleared all cache for configuration: \(configurationId)")
            return true
            
        } catch {
            print("❌ [ORDER_TYPE_AGG_CACHE] Error clearing configuration cache: \(error)")
            return false
        }
    }
    
    // MARK: - Helper Methods
    
    /// Converte OrderTypeAggregated in cache records
    private func convertOrderTypesToCacheRecords(
        orderTypes: [OrderTypeAggregated],
        orgIdentifier: String,
        businessDate: Date,
        configurationId: UUID,
        dataSource: OrderTypeDataSource,
        orderTypeMappingService: OrderTypeMappingService?
    ) -> [OrderTypeAggregatedCacheRecord] {
        
        return orderTypes.compactMap { orderType in
            // Trova l'orderTypeNum dal mapping service
            let orderTypeNum = findOrderTypeNum(
                for: orderType.orderType,
                orderTypeMappingService: orderTypeMappingService
            )
            
            return OrderTypeAggregatedCacheRecord(
                orgIdentifier: orgIdentifier,
                businessDate: businessDate,
                configurationId: configurationId,
                orderTypeName: orderType.orderType,
                orderTypeNum: orderTypeNum,
                totalSales: orderType.totalSales,
                ticketCount: orderType.ticketCount,
                locationBreakdown: orderType.locationBreakdown,
                dataSource: dataSource.rawValue
            )
        }
    }
    
    /// Trova l'orderTypeNum dal nome mappato
    private func findOrderTypeNum(
        for orderTypeName: String,
        orderTypeMappingService: OrderTypeMappingService?
    ) -> Int {
        guard let mappingService = orderTypeMappingService else {
            // Se non c'è mapping service, estrae il numero dal nome "Order Type 123"
            if orderTypeName.hasPrefix("Order Type "), let num = Int(String(orderTypeName.dropFirst(11))) {
                return num
            }
            return 0
        }
        
        // Cerca il mapping per orderTypeGroup che corrisponde al nome
        if let mapping = mappingService.mappings.first(where: { mapping in
            let groupName = mapping.orderTypeGroup.isEmpty ? mapping.orderTypeName : mapping.orderTypeGroup
            return groupName == orderTypeName
        }) {
            return mapping.orderTypeNum
        }
        
        // Fallback: estrae il numero dal nome se possibile
        if orderTypeName.hasPrefix("Order Type "), let num = Int(String(orderTypeName.dropFirst(11))) {
            return num
        }
        
        return 0
    }
    
    /// Applica filtro location ai dati OrderType
    private func applyLocationFilter(_ orderTypes: [OrderTypeAggregated], locationFilter: String) -> [OrderTypeAggregated] {
        return orderTypes.compactMap { orderType in
            // Filtra il locationBreakdown per includere solo la location richiesta
            let filteredBreakdown = orderType.locationBreakdown.filter { $0.key == locationFilter }
            
            guard !filteredBreakdown.isEmpty else {
                return nil // Questa location non ha vendite per questo order type
            }
            
            // Calcola totali solo per la location filtrata
            let filteredSales = filteredBreakdown.values.reduce(0, +)
            
            // Nota: ticketCount non è filtrato perché non abbiamo breakdown per tickets
            // Questo è un limite del current data model, potremmo aggiungere ticket_breakdown_jsonb in futuro
            
            return OrderTypeAggregated(
                orderType: orderType.orderType,
                totalSales: filteredSales,
                ticketCount: orderType.ticketCount, // Manteniamo il totale originale
                locationBreakdown: filteredBreakdown
            )
        }.filter { $0.totalSales > 0 } // Rimuovi order types con 0 sales
    }
    
    /// Converte Date in string formato yyyy-MM-dd
    private func dateString(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

// MARK: - Cache Statistics and Monitoring

extension OrderTypeAggregatedCacheService {
    /// Ottieni statistiche cache per monitoring
    func getCacheStatistics(orgIdentifier: String, configurationId: UUID) async -> CacheStatistics? {
        do {
            // Query per contare record e ottenere date range
            let response: [OrderTypeAggregatedCacheRecord] = try await supabase
                .from("order_type_aggregated_cache")
                .select("business_date, created_at")
                .eq("org_identifier", value: orgIdentifier)
                .eq("configuration_id", value: configurationId)
                .execute()
                .value
            
            guard !response.isEmpty else { return nil }
            
            let dates = response.map { $0.businessDate }
            let earliestDate = dates.min()
            let latestDate = dates.max()
            
            return CacheStatistics(
                totalRecords: response.count,
                uniqueDates: Set(dates).count,
                earliestDate: earliestDate,
                latestDate: latestDate,
                lastUpdated: response.map { $0.createdAt }.max()
            )
            
        } catch {
            print("❌ [ORDER_TYPE_AGG_CACHE] Error getting statistics: \(error)")
            return nil
        }
    }
}

// MARK: - Supporting Models

struct CacheStatistics {
    let totalRecords: Int
    let uniqueDates: Int
    let earliestDate: Date?
    let latestDate: Date?
    let lastUpdated: Date?
}