import Foundation
import SwiftUI

/// Service for transforming quarter hour totals into order type aggregated data
/// Ensures 100% compatibility with existing OrderTypeAggregated model and OrderTypeDailySalesCard
@MainActor
class QuarterHourToOrderTypeTransformer: ObservableObject {
    
    // MARK: - Singleton Instance
    
    static let shared = QuarterHourToOrderTypeTransformer()
    
    private init() {}
    
    // MARK: - Main Transformation Methods
    
    /// Transform quarter hour data to OrderTypeAggregated array (100% compatible with existing Order Type Card)
    func transformQuarterHourToOrderTypes(
        quarterHourData: [String: QuarterHourTotalsResponse],
        orderTypeMappingService: OrderTypeMappingService?
    ) async -> [OrderTypeAggregated] {
        
        print("🔢 [QH_ORDER_TYPES] Starting quarter hour → order types transformation for \(quarterHourData.count) locations")
        let startTime = CFAbsoluteTimeGetCurrent()
        
        var orderTypeMap: [String: OrderTypeAggregated] = [:]
        var totalProcessedOrderTypes = 0
        
        // Process all locations and aggregate by order type
        for (locRef, response) in quarterHourData {
            for revenueCenter in response.revenueCenters {
                for quarterHour in revenueCenter.quarterHours {
                    for orderType in quarterHour.orderTypes {
                        totalProcessedOrderTypes += 1
                        
                        // Map otNum to display name using existing service
                        let orderTypeName = getMappedOrderTypeName(
                            for: orderType.otNum,
                            orderTypeMappingService: orderTypeMappingService
                        )
                        
                        // Aggregate order type data
                        if var existing = orderTypeMap[orderTypeName] {
                            existing.totalSales += orderType.netSlsTtl
                            existing.ticketCount += orderType.chkClsdCnt
                            existing.locationBreakdown[locRef] = 
                                (existing.locationBreakdown[locRef] ?? 0) + orderType.netSlsTtl
                            orderTypeMap[orderTypeName] = existing
                        } else {
                            orderTypeMap[orderTypeName] = OrderTypeAggregated(
                                orderType: orderTypeName,
                                totalSales: orderType.netSlsTtl,
                                ticketCount: orderType.chkClsdCnt,
                                locationBreakdown: [locRef: orderType.netSlsTtl]
                            )
                        }
                    }
                }
            }
        }
        
        // Convert to sorted array (highest sales first, matching existing behavior)
        let sortedOrderTypes = Array(orderTypeMap.values).sorted { $0.totalSales > $1.totalSales }
        
        let totalTime = CFAbsoluteTimeGetCurrent() - startTime
        let totalSales = sortedOrderTypes.reduce(0) { $0 + $1.totalSales }
        let totalTickets = sortedOrderTypes.reduce(0) { $0 + $1.ticketCount }
        
        print("🔢 [QH_ORDER_TYPES] ✅ Transformation completed in \(String(format: "%.3f", totalTime))s")
        print("🔢 [QH_ORDER_TYPES] Results: \(sortedOrderTypes.count) order types, €\(String(format: "%.2f", totalSales)) total, \(totalTickets) tickets")
        print("🔢 [QH_ORDER_TYPES] Processed \(totalProcessedOrderTypes) individual order type records")
        
        if !sortedOrderTypes.isEmpty {
            let topOrderTypes = sortedOrderTypes.prefix(3).map { "\($0.orderType): €\(String(format: "%.0f", $0.totalSales))" }
            print("🔢 [QH_ORDER_TYPES] Top order types: \(topOrderTypes.joined(separator: ", "))")
        }
        
        return sortedOrderTypes
    }
    
    /// Transform quarter hour cache records to order types
    func transformQuarterHourCacheToOrderTypes(
        cacheRecords: [QuarterHourCacheRecord],
        orderTypeMappingService: OrderTypeMappingService?
    ) async -> [OrderTypeAggregated] {
        
        print("🔢 [QH_ORDER_TYPES] Transforming \(cacheRecords.count) cache records to order types")
        
        var quarterHourData: [String: QuarterHourTotalsResponse] = [:]
        
        // Convert cache records back to QuarterHourTotalsResponse
        for record in cacheRecords {
            guard let apiResponse = record.apiResponse else {
                print("⚠️ [QH_ORDER_TYPES] Skipping record \(record.locRef) - no API response data")
                continue
            }
            
            do {
                let responseData = try JSONSerialization.data(withJSONObject: apiResponse)
                let response = try JSONDecoder().decode(QuarterHourTotalsResponse.self, from: responseData)
                quarterHourData[record.locRef] = response
            } catch {
                print("❌ [QH_ORDER_TYPES] Error decoding cache record for \(record.locRef): \(error)")
            }
        }
        
        return await transformQuarterHourToOrderTypes(
            quarterHourData: quarterHourData,
            orderTypeMappingService: orderTypeMappingService
        )
    }
    
    // MARK: - Advanced Order Type Analysis
    
    /// Transform with detailed breakdown including quarter hour timing
    func transformQuarterHourToOrderTypesWithTiming(
        quarterHourData: [String: QuarterHourTotalsResponse],
        orderTypeMappingService: OrderTypeMappingService?
    ) async -> [OrderTypeAggregatedWithTiming] {
        
        var orderTypeMap: [String: OrderTypeAggregatedWithTiming] = [:]
        
        for (locRef, response) in quarterHourData {
            for revenueCenter in response.revenueCenters {
                for quarterHour in revenueCenter.quarterHours {
                    let hour = quarterHour.busHrNum
                    
                    for orderType in quarterHour.orderTypes {
                        let orderTypeName = getMappedOrderTypeName(
                            for: orderType.otNum,
                            orderTypeMappingService: orderTypeMappingService
                        )
                        
                        if var existing = orderTypeMap[orderTypeName] {
                            existing.totalSales += orderType.netSlsTtl
                            existing.ticketCount += orderType.chkClsdCnt
                            existing.locationBreakdown[locRef] = 
                                (existing.locationBreakdown[locRef] ?? 0) + orderType.netSlsTtl
                            existing.hourlyBreakdown[hour] = 
                                (existing.hourlyBreakdown[hour] ?? 0) + orderType.netSlsTtl
                            orderTypeMap[orderTypeName] = existing
                        } else {
                            orderTypeMap[orderTypeName] = OrderTypeAggregatedWithTiming(
                                orderType: orderTypeName,
                                totalSales: orderType.netSlsTtl,
                                ticketCount: orderType.chkClsdCnt,
                                locationBreakdown: [locRef: orderType.netSlsTtl],
                                hourlyBreakdown: [hour: orderType.netSlsTtl]
                            )
                        }
                    }
                }
            }
        }
        
        return Array(orderTypeMap.values).sorted { $0.totalSales > $1.totalSales }
    }
    
    /// Transform with detailed order type metrics
    func transformQuarterHourToOrderTypeMetrics(
        quarterHourData: [String: QuarterHourTotalsResponse],
        orderTypeMappingService: OrderTypeMappingService?
    ) -> OrderTypeMetricsSummary {
        
        var orderTypeMap: [String: OrderTypeMetrics] = [:]
        var totalOrderTypeRecords = 0
        var totalCancellations = 0.0
        var totalTax = 0.0
        
        for (locRef, response) in quarterHourData {
            for revenueCenter in response.revenueCenters {
                for quarterHour in revenueCenter.quarterHours {
                    for orderType in quarterHour.orderTypes {
                        totalOrderTypeRecords += 1
                        
                        let orderTypeName = getMappedOrderTypeName(
                            for: orderType.otNum,
                            orderTypeMappingService: orderTypeMappingService
                        )
                        
                        let cancellations = orderType.transCnclTtl ?? 0.0
                        let tax = orderType.taxColTtl ?? 0.0
                        
                        totalCancellations += cancellations
                        totalTax += tax
                        
                        if var existing = orderTypeMap[orderTypeName] {
                            existing.totalSales += orderType.netSlsTtl
                            existing.totalTickets += orderType.chkClsdCnt
                            existing.totalCancellations += cancellations
                            existing.totalTax += tax
                            existing.locationCount = max(existing.locationCount, 1)
                            orderTypeMap[orderTypeName] = existing
                        } else {
                            orderTypeMap[orderTypeName] = OrderTypeMetrics(
                                orderType: orderTypeName,
                                totalSales: orderType.netSlsTtl,
                                totalTickets: orderType.chkClsdCnt,
                                totalCancellations: cancellations,
                                totalTax: tax,
                                locationCount: orderType.netSlsTtl > 0 ? 1 : 0
                            )
                        }
                    }
                }
            }
        }
        
        let orderTypeMetrics = Array(orderTypeMap.values).sorted { $0.totalSales > $1.totalSales }
        let totalSales = orderTypeMetrics.reduce(0) { $0 + $1.totalSales }
        let totalTickets = orderTypeMetrics.reduce(0) { $0 + $1.totalTickets }
        
        return OrderTypeMetricsSummary(
            orderTypeMetrics: orderTypeMetrics,
            totalSales: totalSales,
            totalTickets: totalTickets,
            totalCancellations: totalCancellations,
            totalTax: totalTax,
            totalOrderTypeRecords: totalOrderTypeRecords,
            uniqueOrderTypes: orderTypeMetrics.count
        )
    }
    
    // MARK: - Validation and Quality Checks
    
    /// Validate order type transformation accuracy
    func validateOrderTypeTransformation(
        originalQuarterHourData: [String: QuarterHourTotalsResponse],
        transformedOrderTypes: [OrderTypeAggregated]
    ) -> OrderTypeTransformationValidation {
        
        // Calculate original totals
        let originalTotalSales = originalQuarterHourData.values.reduce(0.0) { locationTotal, response in
            response.revenueCenters.reduce(locationTotal) { rvcTotal, rvc in
                rvc.quarterHours.reduce(rvcTotal) { qhTotal, qh in
                    qhTotal + qh.orderTypes.reduce(0.0) { $0 + $1.netSlsTtl }
                }
            }
        }
        
        let originalTotalTickets = originalQuarterHourData.values.reduce(0) { locationTotal, response in
            response.revenueCenters.reduce(locationTotal) { rvcTotal, rvc in
                rvc.quarterHours.reduce(rvcTotal) { qhTotal, qh in
                    qhTotal + qh.orderTypes.reduce(0) { $0 + $1.chkClsdCnt }
                }
            }
        }
        
        // Calculate transformed totals
        let transformedTotalSales = transformedOrderTypes.reduce(0.0) { $0 + $1.totalSales }
        let transformedTotalTickets = transformedOrderTypes.reduce(0) { $0 + $1.ticketCount }
        
        // Calculate variances
        let salesVariance = abs(originalTotalSales - transformedTotalSales)
        let ticketsVariance = abs(originalTotalTickets - transformedTotalTickets)
        
        let salesPercentageVariance = originalTotalSales > 0 ? (salesVariance / originalTotalSales) * 100 : 0
        let ticketsPercentageVariance = originalTotalTickets > 0 ? (Double(ticketsVariance) / Double(originalTotalTickets)) * 100 : 0
        
        let isAccurate = salesPercentageVariance < 0.01 && ticketsPercentageVariance < 0.01
        
        return OrderTypeTransformationValidation(
            isAccurate: isAccurate,
            originalTotalSales: originalTotalSales,
            transformedTotalSales: transformedTotalSales,
            salesVariance: salesVariance,
            salesPercentageVariance: salesPercentageVariance,
            originalTotalTickets: originalTotalTickets,
            transformedTotalTickets: transformedTotalTickets,
            ticketsVariance: ticketsVariance,
            ticketsPercentageVariance: ticketsPercentageVariance,
            orderTypesProcessed: transformedOrderTypes.count
        )
    }
    
    // MARK: - Helper Methods
    
    /// Get mapped order type name (reusing existing logic from GuestCheckToSalesTransformer)
    private func getMappedOrderTypeName(
        for orderTypeNum: Int,
        orderTypeMappingService: OrderTypeMappingService?
    ) -> String {
        guard let mappingService = orderTypeMappingService else {
            return "Order Type \(orderTypeNum)"
        }
        
        // Look for matching mapping and return the GROUP (not the full displayName)
        if let mapping = mappingService.mappings.first(where: { $0.orderTypeNum == orderTypeNum }) {
            // Use orderTypeGroup instead of displayName to get "Kiosk", "HD", "Drive", etc.
            let finalName = mapping.orderTypeGroup.isEmpty ? mapping.orderTypeName : mapping.orderTypeGroup
            return finalName
        } else {
            return "Order Type \(orderTypeNum)"
        }
    }
}

// MARK: - Extended Data Models

/// Enhanced order type aggregated data with timing information
struct OrderTypeAggregatedWithTiming {
    let orderType: String
    var totalSales: Double
    var ticketCount: Int
    var locationBreakdown: [String: Double]
    var hourlyBreakdown: [Int: Double] // hour -> sales
    
    var peakHour: Int? {
        return hourlyBreakdown.max { $0.value < $1.value }?.key
    }
    
    var averageHourlySales: Double {
        guard !hourlyBreakdown.isEmpty else { return 0 }
        return totalSales / Double(hourlyBreakdown.count)
    }
}

/// Detailed order type metrics
struct OrderTypeMetrics {
    let orderType: String
    var totalSales: Double
    var totalTickets: Int
    var totalCancellations: Double
    var totalTax: Double
    var locationCount: Int
    
    var averageTicketValue: Double {
        guard totalTickets > 0 else { return 0 }
        return totalSales / Double(totalTickets)
    }
    
    var cancellationRate: Double {
        guard totalSales > 0 else { return 0 }
        return (totalCancellations / totalSales) * 100
    }
    
    var averageSalesPerLocation: Double {
        guard locationCount > 0 else { return 0 }
        return totalSales / Double(locationCount)
    }
}

/// Summary of all order type metrics
struct OrderTypeMetricsSummary {
    let orderTypeMetrics: [OrderTypeMetrics]
    let totalSales: Double
    let totalTickets: Int
    let totalCancellations: Double
    let totalTax: Double
    let totalOrderTypeRecords: Int
    let uniqueOrderTypes: Int
    
    var overallAverageTicketValue: Double {
        guard totalTickets > 0 else { return 0 }
        return totalSales / Double(totalTickets)
    }
    
    var overallCancellationRate: Double {
        guard totalSales > 0 else { return 0 }
        return (totalCancellations / totalSales) * 100
    }
    
    var topOrderType: OrderTypeMetrics? {
        return orderTypeMetrics.first
    }
}

/// Validation result for order type transformation
struct OrderTypeTransformationValidation {
    let isAccurate: Bool
    let originalTotalSales: Double
    let transformedTotalSales: Double
    let salesVariance: Double
    let salesPercentageVariance: Double
    let originalTotalTickets: Int
    let transformedTotalTickets: Int
    let ticketsVariance: Int
    let ticketsPercentageVariance: Double
    let orderTypesProcessed: Int
    
    var validationSummary: String {
        if isAccurate {
            return "✅ Accurate transformation (sales: \(String(format: "%.4f", salesPercentageVariance))%, tickets: \(String(format: "%.4f", ticketsPercentageVariance))%)"
        } else {
            return "⚠️ High variance detected (sales: \(String(format: "%.2f", salesPercentageVariance))%, tickets: \(String(format: "%.2f", ticketsPercentageVariance))%)"
        }
    }
    
    var detailedSummary: String {
        return """
        Sales - Original: €\(String(format: "%.2f", originalTotalSales)), Transformed: €\(String(format: "%.2f", transformedTotalSales))
        Sales Variance: €\(String(format: "%.2f", salesVariance)) (\(String(format: "%.4f", salesPercentageVariance))%)
        Tickets - Original: \(originalTotalTickets), Transformed: \(transformedTotalTickets)
        Tickets Variance: \(ticketsVariance) (\(String(format: "%.4f", ticketsPercentageVariance))%)
        Order Types Processed: \(orderTypesProcessed)
        Status: \(isAccurate ? "✅ Accurate" : "⚠️ Needs Review")
        """
    }
}