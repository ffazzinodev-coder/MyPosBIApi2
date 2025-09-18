import Foundation
import SwiftUI

/// Service for transforming quarter hour totals data into daily sales format
/// Maintains compatibility with existing SalesDataService and UI components
@MainActor
class QuarterHourToSalesTransformer: ObservableObject {
    
    // MARK: - Main Transformation Methods
    
    /// Transform quarter hour data to daily sales format (compatible with daily_sales_cache_bylocref)
    func transformQuarterHourToSalesFormat(
        quarterHourData: [String: QuarterHourTotalsResponse],
        date: Date,
        locationNames: [String: String] = [:]
    ) async -> [String: Any] {
        
        print("🔄 [QH_TRANSFORM] Starting transformation of \(quarterHourData.count) quarter hour responses")
        let startTime = CFAbsoluteTimeGetCurrent()
        
        var dailyTotals: [[String: Any]] = []
        var totalSales = 0.0
        var totalTickets = 0
        var totalTax = 0.0
        var locationsWithSales = 0
        
        for (locRef, response) in quarterHourData {
            let locationData = await transformLocationQuarterHourData(
                locRef: locRef,
                response: response,
                locationName: locationNames[locRef] ?? locRef
            )
            
            if locationData.salesAmount > 0 {
                locationsWithSales += 1
            }
            
            totalSales += locationData.salesAmount
            totalTickets += locationData.ticketCount
            totalTax += locationData.totalTax
            
            dailyTotals.append([
                "locRef": locationData.locRef,
                "locationName": locationData.locationName,
                "salesAmount": locationData.salesAmount,
                "ticketCount": locationData.ticketCount,
                "totalTax": locationData.totalTax,
                "quarterHourBreakdown": locationData.quarterHourBreakdown,
                "orderTypeBreakdown": locationData.orderTypeBreakdown
            ])
        }
        
        let dateString = DateFormatter.dateString(from: date)
        
        let apiResponse: [String: Any] = [
            "businessDate": dateString,
            "totalSales": totalSales,
            "totalTickets": totalTickets,
            "totalTax": totalTax,
            "locationCount": quarterHourData.count,
            "locationsWithSales": locationsWithSales,
            "dataSource": "getOrderTypeQuarterHourTotals",
            "transformedAt": ISO8601DateFormatter().string(from: Date()),
            "dailyTotals": dailyTotals
        ]
        
        let totalTime = CFAbsoluteTimeGetCurrent() - startTime
        print("🔄 [QH_TRANSFORM] ✅ Transformation completed in \(String(format: "%.3f", totalTime))s")
        print("🔄 [QH_TRANSFORM] Results: €\(String(format: "%.2f", totalSales)) across \(totalTickets) tickets in \(locationsWithSales) locations")
        
        return apiResponse
    }
    
    /// Transform quarter hour data for a single location
    private func transformLocationQuarterHourData(
        locRef: String,
        response: QuarterHourTotalsResponse,
        locationName: String
    ) async -> LocationQuarterHourData {
        
        var totalSales = 0.0
        var totalTickets = 0
        var quarterHourBreakdown: [[String: Any]] = []
        var orderTypeBreakdown: [String: Double] = [:]
        
        // Process all revenue centers and quarter hours
        for revenueCenter in response.revenueCenters {
            for quarterHour in revenueCenter.quarterHours {
                
                // Calculate quarter hour totals
                let quarterHourSales = quarterHour.orderTypes.reduce(0.0) { $0 + $1.netSlsTtl }
                let quarterHourTickets = quarterHour.orderTypes.reduce(0) { $0 + $1.chkClsdCnt }
                
                totalSales += quarterHourSales
                totalTickets += quarterHourTickets
                
                // Store quarter hour breakdown for detailed analysis
                if quarterHourSales > 0 {
                    quarterHourBreakdown.append([
                        "qtrHrNum": quarterHour.qtrHrNum,
                        "busHrNum": quarterHour.busHrNum,
                        "dpName": quarterHour.dpName ?? "",
                        "sales": quarterHourSales,
                        "tickets": quarterHourTickets,
                        "rvcNum": revenueCenter.rvcNum
                    ])
                }
                
                // Aggregate order types
                for orderType in quarterHour.orderTypes {
                    let key = "OrderType_\(orderType.otNum)"
                    orderTypeBreakdown[key] = (orderTypeBreakdown[key] ?? 0) + orderType.netSlsTtl
                }
            }
        }
        
        return LocationQuarterHourData(
            locRef: locRef,
            locationName: locationName,
            salesAmount: totalSales,
            ticketCount: totalTickets,
            totalTax: 0.0, // Quarter hour data doesn't provide tax breakdown
            quarterHourBreakdown: quarterHourBreakdown,
            orderTypeBreakdown: orderTypeBreakdown
        )
    }
    
    // MARK: - Compatibility with SalesDataService format
    
    /// Transform quarter hour data to location sales format (for SalesDataService integration)
    func transformQuarterHourToLocationSales(
        quarterHourData: [String: QuarterHourTotalsResponse],
        locationNames: [String: String] = [:]
    ) async -> [String: (sales: Double, ticketCount: Int, totalTax: Double)] {
        
        print("🔄 [QH_TRANSFORM] Converting to location sales format for \(quarterHourData.count) locations")
        
        var locationSales: [String: (sales: Double, ticketCount: Int, totalTax: Double)] = [:]
        
        for (locRef, response) in quarterHourData {
            let locationData = await transformLocationQuarterHourData(
                locRef: locRef,
                response: response,
                locationName: locationNames[locRef] ?? locRef
            )
            
            locationSales[locRef] = (
                sales: locationData.salesAmount,
                ticketCount: locationData.ticketCount,
                totalTax: locationData.totalTax
            )
        }
        
        let totalSales = locationSales.values.reduce(0) { $0 + $1.sales }
        let totalTickets = locationSales.values.reduce(0) { $0 + $1.ticketCount }
        let locationsWithSales = locationSales.filter { $0.value.sales > 0 }.count
        
        print("🔄 [QH_TRANSFORM] ✅ Location sales format: €\(String(format: "%.2f", totalSales)) across \(totalTickets) tickets in \(locationsWithSales) locations")
        
        return locationSales
    }
    
    // MARK: - Data Validation
    
    /// Validate quarter hour totals against expected business rules
    func validateQuarterHourData(
        quarterHourData: [String: QuarterHourTotalsResponse]
    ) -> QuarterHourValidationResult {
        
        var totalSales = 0.0
        var totalTickets = 0
        var locationsProcessed = 0
        var validationWarnings: [String] = []
        var validationErrors: [String] = []
        
        for (locRef, response) in quarterHourData {
            locationsProcessed += 1
            
            // Validate response structure
            if response.revenueCenters.isEmpty {
                validationWarnings.append("Location \(locRef) has no revenue centers")
                continue
            }
            
            var locationSales = 0.0
            var locationTickets = 0
            
            for revenueCenter in response.revenueCenters {
                if revenueCenter.quarterHours.isEmpty {
                    validationWarnings.append("Location \(locRef) revenue center \(revenueCenter.rvcNum) has no quarter hours")
                    continue
                }
                
                for quarterHour in revenueCenter.quarterHours {
                    if quarterHour.orderTypes.isEmpty {
                        // This might be normal for quiet periods, so just track it
                        continue
                    }
                    
                    for orderType in quarterHour.orderTypes {
                        // Validate data consistency
                        if orderType.netSlsTtl < 0 && (orderType.transCnclTtl ?? 0) <= 0 {
                            validationErrors.append("Location \(locRef) has negative sales without cancellations")
                        }
                        
                        if orderType.chkClsdCnt < 0 {
                            validationErrors.append("Location \(locRef) has negative closed checks count")
                        }
                        
                        locationSales += orderType.netSlsTtl
                        locationTickets += orderType.chkClsdCnt
                    }
                }
            }
            
            totalSales += locationSales
            totalTickets += locationTickets
        }
        
        return QuarterHourValidationResult(
            isValid: validationErrors.isEmpty,
            totalSales: totalSales,
            totalTickets: totalTickets,
            locationsProcessed: locationsProcessed,
            warnings: validationWarnings,
            errors: validationErrors
        )
    }
    
    // MARK: - Advanced Analytics
    
    /// Extract hourly trends from quarter hour data (for charts and analysis)
    func extractHourlyTrends(
        quarterHourData: [String: QuarterHourTotalsResponse]
    ) -> [HourlyTrendData] {
        
        var hourlyMap: [Int: HourlyTrendData] = [:]
        
        for (locRef, response) in quarterHourData {
            for revenueCenter in response.revenueCenters {
                for quarterHour in revenueCenter.quarterHours {
                    let hour = quarterHour.busHrNum
                    let sales = quarterHour.orderTypes.reduce(0.0) { $0 + $1.netSlsTtl }
                    let tickets = quarterHour.orderTypes.reduce(0) { $0 + $1.chkClsdCnt }
                    
                    if var existing = hourlyMap[hour] {
                        existing.totalSales += sales
                        existing.totalTickets += tickets
                        existing.locationCount = max(existing.locationCount, 1)
                        hourlyMap[hour] = existing
                    } else {
                        hourlyMap[hour] = HourlyTrendData(
                            hour: hour,
                            totalSales: sales,
                            totalTickets: tickets,
                            locationCount: sales > 0 ? 1 : 0
                        )
                    }
                }
            }
        }
        
        return Array(hourlyMap.values).sorted { $0.hour < $1.hour }
    }
}

// MARK: - Data Models

/// Transformed location data from quarter hour response
struct LocationQuarterHourData {
    let locRef: String
    let locationName: String
    let salesAmount: Double
    let ticketCount: Int
    let totalTax: Double
    let quarterHourBreakdown: [[String: Any]]
    let orderTypeBreakdown: [String: Double]
}

/// Validation result for quarter hour data
struct QuarterHourValidationResult {
    let isValid: Bool
    let totalSales: Double
    let totalTickets: Int
    let locationsProcessed: Int
    let warnings: [String]
    let errors: [String]
    
    var hasWarnings: Bool {
        return !warnings.isEmpty
    }
    
    var validationSummary: String {
        if isValid && !hasWarnings {
            return "✅ All data valid"
        } else if isValid && hasWarnings {
            return "⚠️ Valid with \(warnings.count) warnings"
        } else {
            return "❌ \(errors.count) validation errors"
        }
    }
}

/// Hourly trend data extracted from quarter hour totals
struct HourlyTrendData {
    let hour: Int
    var totalSales: Double
    var totalTickets: Int
    var locationCount: Int
    
    var averageSalesPerLocation: Double {
        guard locationCount > 0 else { return 0 }
        return totalSales / Double(locationCount)
    }
    
    var averageTicketValue: Double {
        guard totalTickets > 0 else { return 0 }
        return totalSales / Double(totalTickets)
    }
    
    var formattedHour: String {
        return String(format: "%02d:00", hour)
    }
}

// MARK: - Helper Extensions (reuse existing dateString from LocalTicketCacheService)

// MARK: - Performance Metrics

/// Metrics for monitoring quarter hour transformation performance
struct QuarterHourTransformationMetrics {
    let executionTime: TimeInterval
    let locationsProcessed: Int
    let totalQuarterHours: Int
    let totalOrderTypes: Int
    let transformationAccuracy: Double
    
    func logMetrics() {
        print("📊 [QH_TRANSFORM_METRICS] Execution: \(String(format: "%.3f", executionTime))s")
        print("📊 [QH_TRANSFORM_METRICS] Locations: \(locationsProcessed)")
        print("📊 [QH_TRANSFORM_METRICS] Quarter Hours: \(totalQuarterHours)")
        print("📊 [QH_TRANSFORM_METRICS] Order Types: \(totalOrderTypes)")
        print("📊 [QH_TRANSFORM_METRICS] Accuracy: \(String(format: "%.1f", transformationAccuracy * 100))%")
    }
}