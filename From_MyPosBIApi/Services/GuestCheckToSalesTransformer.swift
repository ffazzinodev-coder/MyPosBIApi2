import Foundation
import SwiftUI

/// Service for transforming guest check data into sales totals
/// Maintains compatibility with existing DailySalesData format while leveraging granular guest check information
@MainActor
class GuestCheckToSalesTransformer: ObservableObject {
    
    // MARK: - Data Models
    
    /// Location sales data extracted from guest checks
    struct LocationSalesData {
        let locRef: String
        let locationName: String
        let totalSales: Double
        let ticketCount: Int
        let totalTax: Double
        let lastUpdated: String
        let validTickets: [TicketDetail] // For detailed analysis
        let cancelledTickets: [TicketDetail] // For audit purposes
        
        // Additional analytics available from guest checks
        let averageTicketSize: Double
        let orderTypeBreakdown: [Int: Double] // otNum -> sales
        let hourlyBreakdown: [Int: Double] // hour -> sales
    }
    
    /// Sales validation result for data accuracy monitoring
    struct ValidationResult {
        let isValid: Bool
        let difference: Double
        let percentageDifference: Double
        let recommendation: ValidationRecommendation
    }
    
    enum ValidationRecommendation {
        case noAction
        case requiresInvestigation
        case rollbackToOriginal
    }
    
    // MARK: - Main Transformation Methods
    
    /// Transform guest check results to location sales format (compatible with existing SalesDataService)
    func transformGuestChecksToLocationSales(
        _ guestCheckResults: [String: Result<[TicketDetail], Error>],
        locationNames: [String: String] = [:],
        configuration: BIAPIConfiguration
    ) async -> [String: (sales: Double, ticketCount: Int, totalTax: Double)] {
        
        print("🔄 [GUEST_CHECK_TRANSFORM] Starting transformation for \(guestCheckResults.count) locations")
        let startTime = CFAbsoluteTimeGetCurrent()
        
        var locationSales: [String: (sales: Double, ticketCount: Int, totalTax: Double)] = [:]
        
        for (locRef, result) in guestCheckResults {
            switch result {
            case .success(let tickets):
                let salesData = await transformTicketsToSales(
                    tickets: tickets,
                    locRef: locRef,
                    locationName: locationNames[locRef] ?? locRef,
                    configuration: configuration
                )
                
                locationSales[locRef] = (
                    sales: salesData.totalSales,
                    ticketCount: salesData.ticketCount,
                    totalTax: salesData.totalTax
                )
                
            case .failure(let error):
                print("🔄 [GUEST_CHECK_TRANSFORM] Error for location \(locRef): \(error)")
                // Handle errors gracefully - use empty data
                locationSales[locRef] = (sales: 0, ticketCount: 0, totalTax: 0)
            }
        }
        
        let totalTime = CFAbsoluteTimeGetCurrent() - startTime
        let totalSales = locationSales.values.reduce(0) { $0 + $1.sales }
        let totalTickets = locationSales.values.reduce(0) { $0 + $1.ticketCount }
        let locationsWithSales = locationSales.filter { $0.value.sales > 0 }.count
        
        print("🔄 [GUEST_CHECK_TRANSFORM] ✅ Transformation completed in \(String(format: "%.3f", totalTime))s")
        print("🔄 [GUEST_CHECK_TRANSFORM] Results: \(totalSales)€ across \(totalTickets) tickets in \(locationsWithSales) locations")
        
        return locationSales
    }
    
    /// Transform detailed guest check results to enhanced location sales data
    func transformGuestChecksToDetailedSales(
        _ guestCheckResults: [String: Result<[TicketDetail], Error>],
        locationNames: [String: String] = [:],
        configuration: BIAPIConfiguration
    ) async -> [String: LocationSalesData] {
        
        var detailedSales: [String: LocationSalesData] = [:]
        
        for (locRef, result) in guestCheckResults {
            switch result {
            case .success(let tickets):
                let salesData = await transformTicketsToSales(
                    tickets: tickets,
                    locRef: locRef,
                    locationName: locationNames[locRef] ?? locRef,
                    configuration: configuration
                )
                
                detailedSales[locRef] = salesData
                
            case .failure(_):
                // Create empty sales data for failed locations
                detailedSales[locRef] = LocationSalesData(
                    locRef: locRef,
                    locationName: locationNames[locRef] ?? locRef,
                    totalSales: 0,
                    ticketCount: 0,
                    totalTax: 0,
                    lastUpdated: ISO8601DateFormatter().string(from: Date()),
                    validTickets: [],
                    cancelledTickets: [],
                    averageTicketSize: 0,
                    orderTypeBreakdown: [:],
                    hourlyBreakdown: [:]
                )
            }
        }
        
        return detailedSales
    }
    
    // MARK: - Private Transformation Methods
    
    /// Transform individual tickets to location sales data
    private func transformTicketsToSales(
        tickets: [TicketDetail],
        locRef: String,
        locationName: String,
        configuration: BIAPIConfiguration
    ) async -> LocationSalesData {
        
        // TicketDetail doesn't have cancelFlag, so we consider all tickets as valid
        // The filtering should be done at GuestCheck level before converting to TicketDetail
        let validTickets = tickets
        let cancelledTickets: [TicketDetail] = []
        
        // Calculate basic totals
        let totalSales = validTickets.reduce(0) { $0 + $1.chkTtl }
        let ticketCount = validTickets.count
        
        // Tax is zero for guest check data (tax calculation will be implemented later)
        let totalTax = 0.0
        
        // Calculate average ticket size
        let averageTicketSize = ticketCount > 0 ? totalSales / Double(ticketCount) : 0
        
        // Generate order type breakdown
        let orderTypeBreakdown = generateOrderTypeBreakdown(validTickets)
        
        // Generate hourly breakdown
        let hourlyBreakdown = generateHourlyBreakdown(validTickets)
        
        return LocationSalesData(
            locRef: locRef,
            locationName: locationName,
            totalSales: totalSales,
            ticketCount: ticketCount,
            totalTax: totalTax,
            lastUpdated: ISO8601DateFormatter().string(from: Date()),
            validTickets: validTickets,
            cancelledTickets: cancelledTickets,
            averageTicketSize: averageTicketSize,
            orderTypeBreakdown: orderTypeBreakdown,
            hourlyBreakdown: hourlyBreakdown
        )
    }
    
    
    /// Generate order type breakdown from tickets
    private func generateOrderTypeBreakdown(_ tickets: [TicketDetail]) -> [Int: Double] {
        var breakdown: [Int: Double] = [:]
        
        for ticket in tickets {
            let currentSales = breakdown[ticket.otNum] ?? 0
            breakdown[ticket.otNum] = currentSales + ticket.chkTtl
        }
        
        return breakdown
    }
    
    /// Generate hourly sales breakdown from tickets
    private func generateHourlyBreakdown(_ tickets: [TicketDetail]) -> [Int: Double] {
        var breakdown: [Int: Double] = [:]
        
        for ticket in tickets {
            if let hour = extractHourFromTicket(ticket) {
                let currentSales = breakdown[hour] ?? 0
                breakdown[hour] = currentSales + ticket.chkTtl
            }
        }
        
        return breakdown
    }
    
    /// Extract hour from ticket timestamp
    private func extractHourFromTicket(_ ticket: TicketDetail) -> Int? {
        let formatters = [
            "yyyy-MM-dd'T'HH:mm:ss",    // Format with T
            "yyyy-MM-dd HH:mm:ss",      // Format without T
            "dd/MM/yy HH:mm"            // Already formatted
        ]
        
        for format in formatters {
            let formatter = DateFormatter()
            formatter.dateFormat = format
            
            if let date = formatter.date(from: ticket.clsdLcl) {
                return Calendar.current.component(.hour, from: date)
            }
        }
        
        return nil
    }
    
    // MARK: - Order Type Extraction Methods
    
    /// Extract aggregated order type data from guest checks cache
    /// Used for real-time order type calculation without separate API calls
    func extractOrderTypeBreakdown(
        guestChecks: [String: [GuestCheck]], // Per location
        configuration: BIAPIConfiguration,
        orderTypeMappingService: OrderTypeMappingService?
    ) async -> [OrderTypeAggregated] {
        
        //print("🔄 [ORDER_TYPE_EXTRACT] Starting order type extraction from \(guestChecks.count) locations")
        let startTime = CFAbsoluteTimeGetCurrent()
        
        var orderTypeMap: [String: OrderTypeAggregated] = [:]
        var totalProcessedChecks = 0
        var totalValidChecks = 0
        
        // Aggregate all guest checks from all locations
        for (locRef, checks) in guestChecks {
            for check in checks {
                totalProcessedChecks += 1
                
                // Skip cancelled checks
                guard !check.cancelFlag else {
                    continue
                }
                
                totalValidChecks += 1
                
                // Get mapped order type name
                let orderTypeName = getMappedOrderTypeName(
                    for: check.otNum, 
                    orderTypeMappingService: orderTypeMappingService
                )
                
                // Aggregate order type data
                if var existing = orderTypeMap[orderTypeName] {
                    existing.totalSales += check.chkTtl
                    existing.ticketCount += 1
                    existing.locationBreakdown[locRef] = (existing.locationBreakdown[locRef] ?? 0) + check.chkTtl
                    orderTypeMap[orderTypeName] = existing
                } else {
                    orderTypeMap[orderTypeName] = OrderTypeAggregated(
                        orderType: orderTypeName,
                        totalSales: check.chkTtl,
                        ticketCount: 1,
                        locationBreakdown: [locRef: check.chkTtl]
                    )
                }
            }
        }
        
        // Convert to array and sort by sales (highest first)
        let sortedOrderTypes = Array(orderTypeMap.values).sorted { $0.totalSales > $1.totalSales }
        
        let _ = CFAbsoluteTimeGetCurrent() - startTime  // Total execution time for potential debugging
        let _ = sortedOrderTypes.reduce(0) { $0 + $1.totalSales }  // Total sales for potential validation
        
        //print("🔄 [ORDER_TYPE_EXTRACT] ✅ Extraction completed in \(String(format: "%.3f", totalTime))s")
        //print("🔄 [ORDER_TYPE_EXTRACT] Results: \(sortedOrderTypes.count) order types, \(totalSales)€ total, \(totalValidChecks)/\(totalProcessedChecks) valid checks")
        //print("🔄 [ORDER_TYPE_EXTRACT] Order types: \(sortedOrderTypes.prefix(5).map { "\($0.orderType): \($0.totalSales)€" })")
        
        return sortedOrderTypes
    }
    
    /// Get mapped order type name using OrderTypeMappingService
    private func getMappedOrderTypeName(
        for orderTypeNum: Int,
        orderTypeMappingService: OrderTypeMappingService?
    ) -> String {
        guard let mappingService = orderTypeMappingService else {
            return "Order Type \(orderTypeNum)"
        }
        
        // Look for matching mapping and return only the GROUP (not the full displayName)
        if let mapping = mappingService.mappings.first(where: { $0.orderTypeNum == orderTypeNum }) {
            // Use orderTypeGroup instead of displayName to get "Kiosk", "HD", "Drive", etc.
            return mapping.orderTypeGroup.isEmpty ? mapping.orderTypeName : mapping.orderTypeGroup
        } else {
            return "Order Type \(orderTypeNum)"
        }
    }
    
    // MARK: - Data Validation Methods
    
    /// Validate guest check totals against original operations totals (if available)
    func validateGuestCheckAccuracy(
        guestCheckTotals: [String: Double],
        originalTotals: [String: Double]? = nil,
        tolerance: Double = 0.05 // 5% tolerance
    ) -> [String: ValidationResult] {
        
        var validationResults: [String: ValidationResult] = [:]
        
        guard let originalTotals = originalTotals else {
            // No baseline to compare - assume valid
            for (locRef, _) in guestCheckTotals {
                validationResults[locRef] = ValidationResult(
                    isValid: true,
                    difference: 0,
                    percentageDifference: 0,
                    recommendation: .noAction
                )
            }
            return validationResults
        }
        
        for (locRef, guestCheckTotal) in guestCheckTotals {
            if let originalTotal = originalTotals[locRef] {
                let difference = abs(guestCheckTotal - originalTotal)
                let percentageDiff = difference / max(originalTotal, 1.0)
                
                let result = ValidationResult(
                    isValid: percentageDiff <= tolerance,
                    difference: difference,
                    percentageDifference: percentageDiff,
                    recommendation: determineRecommendation(percentageDiff: percentageDiff)
                )
                
                validationResults[locRef] = result
                
                if !result.isValid {
                    print("⚠️ [VALIDATION] \(locRef): GuestCheck=€\(String(format: "%.2f", guestCheckTotal)), Original=€\(String(format: "%.2f", originalTotal)), Diff=\(String(format: "%.1f", percentageDiff * 100))%")
                }
            }
        }
        
        return validationResults
    }
    
    /// Determine validation recommendation based on percentage difference
    private func determineRecommendation(percentageDiff: Double) -> ValidationRecommendation {
        switch percentageDiff {
        case 0...0.02: // 0-2%
            return .noAction
        case 0.02...0.10: // 2-10%
            return .requiresInvestigation
        default: // >10%
            return .rollbackToOriginal
        }
    }
    
    // MARK: - API Response Generation
    
    /// Generate API response in existing format for cache compatibility
    func generateCompatibleAPIResponse(
        locationSales: [String: (sales: Double, ticketCount: Int, totalTax: Double)],
        locationNames: [String: String],
        date: Date,
        dataSource: String = "getGuestChecks"
    ) -> [String: Any] {
        
        let dateString = DateFormatter.dateString(from: date)
        
        // Calculate aggregated totals
        let totalSales = locationSales.values.reduce(0) { $0 + $1.sales }
        let totalTickets = locationSales.values.reduce(0) { $0 + $1.ticketCount }
        let totalTax = locationSales.values.reduce(0) { $0 + $1.totalTax }
        let locationsWithSales = locationSales.filter { $0.value.sales > 0 }.count
        
        // Build API response structure compatible with existing cache format
        let apiResponse: [String: Any] = [
            "businessDate": dateString,
            "totalSales": totalSales,
            "totalTickets": totalTickets,
            "totalTax": totalTax,
            "locationCount": locationsWithSales,
            "locationsWithSales": locationsWithSales,
            "dataSource": dataSource, // Flag for monitoring
            "transformedAt": ISO8601DateFormatter().string(from: Date()),
            "dailyTotals": locationSales
                .filter { $0.value.sales > 0 }  // Only locations with sales > 0
                .map { (locRef, data) in
                    [
                        "locRef": locRef,
                        "locationName": locationNames[locRef] ?? "",
                        "salesAmount": data.sales,
                        "ticketCount": data.ticketCount,
                        "totalTax": data.totalTax
                    ]
                }
        ]
        
        return apiResponse
    }
}

// MARK: - Performance Metrics

/// Metrics for monitoring guest check transformation performance
struct GuestCheckTransformationMetrics {
    let executionTime: TimeInterval
    let locationsProcessed: Int
    let totalTickets: Int
    let transformationAccuracy: Double
    let cacheHitRate: Double
    let incrementalUpdateCount: Int
    
    func logMetrics() {
        print("📊 [TRANSFORMATION_METRICS] Execution: \(String(format: "%.3f", executionTime))s")
        print("📊 [TRANSFORMATION_METRICS] Locations: \(locationsProcessed)")
        print("📊 [TRANSFORMATION_METRICS] Tickets: \(totalTickets)")
        print("📊 [TRANSFORMATION_METRICS] Accuracy: \(String(format: "%.1f", transformationAccuracy * 100))%")
        print("📊 [TRANSFORMATION_METRICS] Cache Hit Rate: \(String(format: "%.1f", cacheHitRate * 100))%")
        print("📊 [TRANSFORMATION_METRICS] Incremental Updates: \(incrementalUpdateCount)")
    }
}

// MARK: - Helper Extensions
// Note: DateFormatter.dateString(from:) is defined in LocalTicketCacheService.swift