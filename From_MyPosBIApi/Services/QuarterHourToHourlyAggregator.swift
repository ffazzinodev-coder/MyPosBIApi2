import Foundation
import SwiftUI

/// Service for aggregating quarter hour data into hourly format
/// Ensures 100% compatibility with existing HourlySalesChartView and HourlySalesData models
@MainActor
class QuarterHourToHourlyAggregator: ObservableObject {
    
    // MARK: - Singleton Instance
    
    static let shared = QuarterHourToHourlyAggregator()
    
    private init() {}
    
    // MARK: - Main Aggregation Methods
    
    /// Convert quarter hour data to HourlySalesData array (100% compatible with existing charts)
    func aggregateQuarterHourToHourly(
        quarterHourData: [String: QuarterHourTotalsResponse]
    ) -> [HourlySalesData] {
        
        print("🕒 [QH_HOURLY] Starting quarter hour → hourly aggregation for \(quarterHourData.count) locations")
        let startTime = CFAbsoluteTimeGetCurrent()
        
        var hourlyMap: [Int: Double] = [:]
        var totalQuarterHours = 0
        
        // Process all locations and aggregate by business hour
        for (locRef, response) in quarterHourData {
            for revenueCenter in response.revenueCenters {
                for quarterHour in revenueCenter.quarterHours {
                    totalQuarterHours += 1
                    
                    // Use busHrNum for direct hour mapping (from Oracle BIAPI documentation)
                    let hour = quarterHour.busHrNum
                    
                    // Aggregate all order type sales for this quarter hour
                    let quarterHourSales = quarterHour.orderTypes.reduce(0.0) { 
                        $0 + $1.netSlsTtl 
                    }
                    
                    // Add to hourly total
                    hourlyMap[hour, default: 0] += quarterHourSales
                }
            }
        }
        
        // Convert to HourlySalesData array (existing model)
        let hourlySalesData = hourlyMap.compactMap { hour, sales -> HourlySalesData? in
            guard sales > 0 else { return nil } // Only include hours with sales > 0
            return HourlySalesData(hour: hour, sales: sales)
        }.sorted { $0.hour < $1.hour }
        
        let totalTime = CFAbsoluteTimeGetCurrent() - startTime
        let totalSales = hourlySalesData.reduce(0) { $0 + $1.sales }
        
        print("🕒 [QH_HOURLY] ✅ Aggregation completed in \(String(format: "%.3f", totalTime))s")
        print("🕒 [QH_HOURLY] Results: \(hourlySalesData.count) hours, €\(String(format: "%.2f", totalSales)) total")
        print("🕒 [QH_HOURLY] Processed \(totalQuarterHours) quarter hours from \(quarterHourData.count) locations")
        
        if !hourlySalesData.isEmpty {
            let firstHour = hourlySalesData.first?.formattedHour ?? "N/A"
            let lastHour = hourlySalesData.last?.formattedHour ?? "N/A"
            print("🕒 [QH_HOURLY] Time range: \(firstHour) - \(lastHour)")
        }
        
        return hourlySalesData
    }
    
    /// Convert quarter hour data from cache records to hourly format
    func aggregateQuarterHourCacheToHourly(
        cacheRecords: [QuarterHourCacheRecord]
    ) async -> [HourlySalesData] {
        
        print("🕒 [QH_HOURLY] Aggregating \(cacheRecords.count) cache records to hourly format")
        
        var quarterHourData: [String: QuarterHourTotalsResponse] = [:]
        
        // Convert cache records back to QuarterHourTotalsResponse
        for record in cacheRecords {
            guard let apiResponse = record.apiResponse else {
                print("⚠️ [QH_HOURLY] Skipping record \(record.locRef) - no API response data")
                continue
            }
            
            do {
                let responseData = try JSONSerialization.data(withJSONObject: apiResponse)
                let response = try JSONDecoder().decode(QuarterHourTotalsResponse.self, from: responseData)
                quarterHourData[record.locRef] = response
            } catch {
                print("❌ [QH_HOURLY] Error decoding cache record for \(record.locRef): \(error)")
            }
        }
        
        return aggregateQuarterHourToHourly(quarterHourData: quarterHourData)
    }
    
    // MARK: - Advanced Aggregation Methods
    
    /// Aggregate with location breakdown (for detailed analysis)
    func aggregateQuarterHourToHourlyWithBreakdown(
        quarterHourData: [String: QuarterHourTotalsResponse]
    ) -> [HourlySalesDataWithBreakdown] {
        
        var hourlyMap: [Int: HourlySalesDataWithBreakdown] = [:]
        
        for (locRef, response) in quarterHourData {
            for revenueCenter in response.revenueCenters {
                for quarterHour in revenueCenter.quarterHours {
                    let hour = quarterHour.busHrNum
                    let quarterHourSales = quarterHour.orderTypes.reduce(0.0) { $0 + $1.netSlsTtl }
                    let quarterHourTickets = quarterHour.orderTypes.reduce(0) { $0 + $1.chkClsdCnt }
                    
                    if var existing = hourlyMap[hour] {
                        existing.sales += quarterHourSales
                        existing.ticketCount += quarterHourTickets
                        existing.locationBreakdown[locRef] = (existing.locationBreakdown[locRef] ?? 0) + quarterHourSales
                        hourlyMap[hour] = existing
                    } else {
                        hourlyMap[hour] = HourlySalesDataWithBreakdown(
                            hour: hour,
                            sales: quarterHourSales,
                            ticketCount: quarterHourTickets,
                            locationBreakdown: [locRef: quarterHourSales]
                        )
                    }
                }
            }
        }
        
        return Array(hourlyMap.values)
            .filter { $0.sales > 0 }
            .sorted { $0.hour < $1.hour }
    }
    
    /// Aggregate with order type breakdown per hour
    func aggregateQuarterHourToHourlyWithOrderTypes(
        quarterHourData: [String: QuarterHourTotalsResponse],
        orderTypeMappingService: OrderTypeMappingService? = nil
    ) -> [HourlySalesDataWithOrderTypes] {
        
        var hourlyMap: [Int: HourlySalesDataWithOrderTypes] = [:]
        
        for (locRef, response) in quarterHourData {
            for revenueCenter in response.revenueCenters {
                for quarterHour in revenueCenter.quarterHours {
                    let hour = quarterHour.busHrNum
                    
                    for orderType in quarterHour.orderTypes {
                        let orderTypeName = getMappedOrderTypeName(
                            for: orderType.otNum,
                            orderTypeMappingService: orderTypeMappingService
                        )
                        
                        if var existing = hourlyMap[hour] {
                            existing.sales += orderType.netSlsTtl
                            existing.ticketCount += orderType.chkClsdCnt
                            existing.orderTypeBreakdown[orderTypeName] = 
                                (existing.orderTypeBreakdown[orderTypeName] ?? 0) + orderType.netSlsTtl
                            hourlyMap[hour] = existing
                        } else {
                            hourlyMap[hour] = HourlySalesDataWithOrderTypes(
                                hour: hour,
                                sales: orderType.netSlsTtl,
                                ticketCount: orderType.chkClsdCnt,
                                orderTypeBreakdown: [orderTypeName: orderType.netSlsTtl]
                            )
                        }
                    }
                }
            }
        }
        
        return Array(hourlyMap.values)
            .filter { $0.sales > 0 }
            .sorted { $0.hour < $1.hour }
    }
    
    // MARK: - Quarter Hour Analysis
    
    /// Extract quarter hour details for advanced analysis
    func extractQuarterHourDetails(
        quarterHourData: [String: QuarterHourTotalsResponse]
    ) -> [QuarterHourDetail] {
        
        var details: [QuarterHourDetail] = []
        
        for (locRef, response) in quarterHourData {
            for revenueCenter in response.revenueCenters {
                for quarterHour in revenueCenter.quarterHours {
                    let quarterHourSales = quarterHour.orderTypes.reduce(0.0) { $0 + $1.netSlsTtl }
                    let quarterHourTickets = quarterHour.orderTypes.reduce(0) { $0 + $1.chkClsdCnt }
                    
                    if quarterHourSales > 0 {
                        details.append(QuarterHourDetail(
                            locRef: locRef,
                            rvcNum: revenueCenter.rvcNum,
                            qtrHrNum: quarterHour.qtrHrNum,
                            busHrNum: quarterHour.busHrNum,
                            dpName: quarterHour.dpName ?? "",
                            sales: quarterHourSales,
                            ticketCount: quarterHourTickets,
                            orderTypeCount: quarterHour.orderTypes.count
                        ))
                    }
                }
            }
        }
        
        return details.sorted { $0.busHrNum < $1.busHrNum || ($0.busHrNum == $1.busHrNum && $0.qtrHrNum < $1.qtrHrNum) }
    }
    
    // MARK: - Validation and Quality Checks
    
    /// Validate aggregation accuracy by comparing totals
    func validateHourlyAggregation(
        originalQuarterHourData: [String: QuarterHourTotalsResponse],
        aggregatedHourlyData: [HourlySalesData]
    ) -> HourlyAggregationValidation {
        
        // Calculate original totals
        let originalTotalSales = originalQuarterHourData.values.reduce(0.0) { locationTotal, response in
            let locationSales = response.revenueCenters.reduce(0.0) { rvcTotal, rvc in
                let rvcSales = rvc.quarterHours.reduce(0.0) { qhTotal, qh in
                    qhTotal + qh.orderTypes.reduce(0.0) { $0 + $1.netSlsTtl }
                }
                return rvcTotal + rvcSales
            }
            return locationTotal + locationSales
        }
        
        // Calculate aggregated totals
        let aggregatedTotalSales = aggregatedHourlyData.reduce(0.0) { $0 + $1.sales }
        
        // Calculate variance
        let variance = abs(originalTotalSales - aggregatedTotalSales)
        let percentageVariance = originalTotalSales > 0 ? (variance / originalTotalSales) * 100 : 0
        
        let isAccurate = percentageVariance < 0.01 // Less than 0.01% variance is considered accurate
        
        return HourlyAggregationValidation(
            isAccurate: isAccurate,
            originalTotal: originalTotalSales,
            aggregatedTotal: aggregatedTotalSales,
            variance: variance,
            percentageVariance: percentageVariance,
            hoursProcessed: aggregatedHourlyData.count
        )
    }
    
    // MARK: - Helper Methods
    
    /// Get mapped order type name (reusing existing logic)
    private func getMappedOrderTypeName(
        for orderTypeNum: Int,
        orderTypeMappingService: OrderTypeMappingService?
    ) -> String {
        guard let mappingService = orderTypeMappingService else {
            return "Order Type \(orderTypeNum)"
        }
        
        if let mapping = mappingService.mappings.first(where: { $0.orderTypeNum == orderTypeNum }) {
            return mapping.orderTypeGroup.isEmpty ? mapping.orderTypeName : mapping.orderTypeGroup
        }
        
        return "Order Type \(orderTypeNum)"
    }
}

// MARK: - Data Models

/// Extended hourly sales data with location breakdown
struct HourlySalesDataWithBreakdown {
    let hour: Int
    var sales: Double
    var ticketCount: Int
    var locationBreakdown: [String: Double]
    
    var formattedHour: String {
        return String(format: "%02d:00", hour)
    }
    
    var averagePerLocation: Double {
        guard !locationBreakdown.isEmpty else { return 0 }
        return sales / Double(locationBreakdown.count)
    }
}

/// Extended hourly sales data with order type breakdown
struct HourlySalesDataWithOrderTypes {
    let hour: Int
    var sales: Double
    var ticketCount: Int
    var orderTypeBreakdown: [String: Double]
    
    var formattedHour: String {
        return String(format: "%02d:00", hour)
    }
    
    var topOrderType: String {
        return orderTypeBreakdown.max { $0.value < $1.value }?.key ?? "N/A"
    }
}

/// Quarter hour detail for advanced analysis
struct QuarterHourDetail {
    let locRef: String
    let rvcNum: Int
    let qtrHrNum: Int
    let busHrNum: Int
    let dpName: String
    let sales: Double
    let ticketCount: Int
    let orderTypeCount: Int
    
    var formattedQuarterHour: String {
        let minutes = (qtrHrNum % 4) * 15
        return String(format: "%02d:%02d", busHrNum, minutes)
    }
    
    var averageTicketValue: Double {
        guard ticketCount > 0 else { return 0 }
        return sales / Double(ticketCount)
    }
}

/// Validation result for hourly aggregation accuracy
struct HourlyAggregationValidation {
    let isAccurate: Bool
    let originalTotal: Double
    let aggregatedTotal: Double
    let variance: Double
    let percentageVariance: Double
    let hoursProcessed: Int
    
    var validationSummary: String {
        if isAccurate {
            return "✅ Accurate aggregation (variance: \(String(format: "%.4f", percentageVariance))%)"
        } else {
            return "⚠️ High variance detected (\(String(format: "%.2f", percentageVariance))%)"
        }
    }
    
    var detailedSummary: String {
        return """
        Original Total: €\(String(format: "%.2f", originalTotal))
        Aggregated Total: €\(String(format: "%.2f", aggregatedTotal))
        Variance: €\(String(format: "%.2f", variance)) (\(String(format: "%.4f", percentageVariance))%)
        Hours Processed: \(hoursProcessed)
        Status: \(isAccurate ? "✅ Accurate" : "⚠️ Needs Review")
        """
    }
}