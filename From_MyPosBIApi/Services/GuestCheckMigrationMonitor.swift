import Foundation
import SwiftUI

/// Comprehensive monitoring service for the getGuestChecks migration
/// Tracks performance, accuracy, and usage metrics during the transition period
@MainActor
class GuestCheckMigrationMonitor: ObservableObject {
    
    // MARK: - Published Properties
    
    @Published var migrationStats: MigrationStatistics = MigrationStatistics()
    @Published var performanceMetrics: PerformanceMetrics = PerformanceMetrics()
    @Published var validationResults: ValidationSummary = ValidationSummary()
    
    // MARK: - Data Models
    
    struct MigrationStatistics {
        var configurationsUsingGuestChecks: Int = 0
        var configurationsUsingOperations: Int = 0
        var totalAPICallsGuestChecks: Int = 0
        var totalAPICallsOperations: Int = 0
        var migrationStartDate: Date?
        var averageAccuracy: Double = 0.0
        
        var migrationPercentage: Double {
            let total = configurationsUsingGuestChecks + configurationsUsingOperations
            return total > 0 ? Double(configurationsUsingGuestChecks) / Double(total) * 100 : 0
        }
        
        var isFullyMigrated: Bool {
            return configurationsUsingOperations == 0 && configurationsUsingGuestChecks > 0
        }
    }
    
    struct PerformanceMetrics {
        var averageExecutionTimeGuestChecks: TimeInterval = 0
        var averageExecutionTimeOperations: TimeInterval = 0
        var cacheHitRateGuestChecks: Double = 0
        var cacheHitRateOperations: Double = 0
        var memoryUsageGuestChecks: Double = 0
        var memoryUsageOperations: Double = 0
        
        var performanceImprovement: Double {
            guard averageExecutionTimeOperations > 0 else { return 0 }
            let improvement = (averageExecutionTimeOperations - averageExecutionTimeGuestChecks) / averageExecutionTimeOperations
            return max(0, improvement * 100) // Return as percentage
        }
        
        var cacheEfficiencyImprovement: Double {
            return cacheHitRateGuestChecks - cacheHitRateOperations
        }
    }
    
    struct ValidationSummary {
        var totalValidations: Int = 0
        var accurateValidations: Int = 0
        var validationsRequiringInvestigation: Int = 0
        var validationsRequiringRollback: Int = 0
        var lastValidationDate: Date?
        
        var accuracyPercentage: Double {
            guard totalValidations > 0 else { return 100 }
            return Double(accurateValidations) / Double(totalValidations) * 100
        }
        
        var needsAttention: Bool {
            return validationsRequiringRollback > 0 || accuracyPercentage < 95
        }
    }
    
    // MARK: - Monitoring Methods
    
    /// Track API call performance and usage
    func recordAPICall(
        dataSource: DataSource,
        executionTime: TimeInterval,
        locationsProcessed: Int,
        cacheHitRate: Double,
        memoryUsage: Double = 0
    ) {
        switch dataSource {
        case .guestChecks:
            migrationStats.totalAPICallsGuestChecks += 1
            updatePerformanceMetrics(
                isGuestChecks: true,
                executionTime: executionTime,
                cacheHitRate: cacheHitRate,
                memoryUsage: memoryUsage
            )
        case .operationsTotals:
            migrationStats.totalAPICallsOperations += 1
            updatePerformanceMetrics(
                isGuestChecks: false,
                executionTime: executionTime,
                cacheHitRate: cacheHitRate,
                memoryUsage: memoryUsage
            )
        case .quarterHourTotals:
            // Track quarter hour API calls - for now treat similar to operations totals
            migrationStats.totalAPICallsOperations += 1
            updatePerformanceMetrics(
                isGuestChecks: false,
                executionTime: executionTime,
                cacheHitRate: cacheHitRate,
                memoryUsage: memoryUsage
            )
        }
        
        print("📊 [MIGRATION_MONITOR] API call recorded: \(dataSource), \(String(format: "%.3f", executionTime))s, \(locationsProcessed) locations, \(String(format: "%.1f", cacheHitRate * 100))% cache hit")
    }
    
    /// Track configuration migration status
    func updateMigrationStatus(configurations: [BIAPIConfiguration]) {
        var guestCheckConfigs = 0
        var operationsConfigs = 0
        
        // In simplified implementation, all configurations use getGuestChecks
        guestCheckConfigs = configurations.count
        operationsConfigs = 0
        
        migrationStats.configurationsUsingGuestChecks = guestCheckConfigs
        migrationStats.configurationsUsingOperations = operationsConfigs
        
        // Set migration start date if first config is migrated
        if migrationStats.migrationStartDate == nil && guestCheckConfigs > 0 {
            migrationStats.migrationStartDate = Date()
        }
        
        print("📊 [MIGRATION_MONITOR] Migration status: \(String(format: "%.1f", migrationStats.migrationPercentage))% (\(guestCheckConfigs)/\(guestCheckConfigs + operationsConfigs) configurations)")
    }
    
    /// Record validation results
    func recordValidation(
        results: [String: GuestCheckToSalesTransformer.ValidationResult],
        configuration: BIAPIConfiguration
    ) {
        validationResults.totalValidations += results.count
        validationResults.lastValidationDate = Date()
        
        var accurateCount = 0
        var investigationCount = 0
        var rollbackCount = 0
        
        for (locRef, result) in results {
            switch result.recommendation {
            case .noAction:
                accurateCount += 1
            case .requiresInvestigation:
                investigationCount += 1
                print("⚠️ [MIGRATION_MONITOR] Location \(locRef) requires investigation: \(String(format: "%.2f", result.percentageDifference * 100))% difference")
            case .rollbackToOriginal:
                rollbackCount += 1
                print("🚨 [MIGRATION_MONITOR] Location \(locRef) requires rollback: \(String(format: "%.2f", result.percentageDifference * 100))% difference")
            }
        }
        
        validationResults.accurateValidations += accurateCount
        validationResults.validationsRequiringInvestigation += investigationCount
        validationResults.validationsRequiringRollback += rollbackCount
        
        // Update overall accuracy
        migrationStats.averageAccuracy = validationResults.accuracyPercentage / 100.0
        
        print("📊 [MIGRATION_MONITOR] Validation completed: \(String(format: "%.1f", validationResults.accuracyPercentage))% accuracy")
        
        // Alert on critical issues
        if rollbackCount > 0 {
            alertCriticalValidationIssue(configuration: configuration, rollbackCount: rollbackCount)
        }
    }
    
    /// Generate migration status report
    func generateMigrationReport() -> String {
        let report = """
        🔄 GUEST CHECK MIGRATION REPORT
        
        📊 Migration Progress:
        • \(String(format: "%.1f", migrationStats.migrationPercentage))% complete (\(migrationStats.configurationsUsingGuestChecks) of \(migrationStats.configurationsUsingGuestChecks + migrationStats.configurationsUsingOperations) configurations)
        • Started: \(migrationStats.migrationStartDate?.formatted() ?? "Not started")
        • Status: \(migrationStats.isFullyMigrated ? "✅ Fully migrated" : "🔄 In progress")
        
        ⚡ Performance Improvements:
        • Execution Time: \(String(format: "%.1f", performanceMetrics.performanceImprovement))% faster
        • Cache Efficiency: \(String(format: "%.1f", performanceMetrics.cacheEfficiencyImprovement * 100))% better hit rate
        • API Calls: GC=\(migrationStats.totalAPICallsGuestChecks), OT=\(migrationStats.totalAPICallsOperations)
        
        ✅ Data Accuracy:
        • Overall Accuracy: \(String(format: "%.1f", validationResults.accuracyPercentage))%
        • Total Validations: \(validationResults.totalValidations)
        • Accurate: \(validationResults.accurateValidations)
        • Need Investigation: \(validationResults.validationsRequiringInvestigation)
        • Need Rollback: \(validationResults.validationsRequiringRollback)
        
        🎯 Recommendations:
        \(generateRecommendations())
        """
        
        return report
    }
    
    /// Generate health check status
    func getHealthStatus() -> HealthStatus {
        if validationResults.validationsRequiringRollback > 0 {
            return .critical
        } else if validationResults.accuracyPercentage < 95 || validationResults.validationsRequiringInvestigation > validationResults.totalValidations / 10 {
            return .warning
        } else if migrationStats.configurationsUsingGuestChecks > 0 {
            return .healthy
        } else {
            return .notStarted
        }
    }
    
    // MARK: - Private Methods
    
    private func updatePerformanceMetrics(
        isGuestChecks: Bool,
        executionTime: TimeInterval,
        cacheHitRate: Double,
        memoryUsage: Double
    ) {
        if isGuestChecks {
            // Update guest checks metrics (running average)
            let totalCalls = Double(migrationStats.totalAPICallsGuestChecks)
            let _ = 1.0 / totalCalls  // Weight calculation for potential future use
            
            performanceMetrics.averageExecutionTimeGuestChecks = 
                (performanceMetrics.averageExecutionTimeGuestChecks * (totalCalls - 1) + executionTime) / totalCalls
            
            performanceMetrics.cacheHitRateGuestChecks = 
                (performanceMetrics.cacheHitRateGuestChecks * (totalCalls - 1) + cacheHitRate) / totalCalls
            
            if memoryUsage > 0 {
                performanceMetrics.memoryUsageGuestChecks = 
                    (performanceMetrics.memoryUsageGuestChecks * (totalCalls - 1) + memoryUsage) / totalCalls
            }
        } else {
            // Update operations totals metrics (running average)
            let totalCalls = Double(migrationStats.totalAPICallsOperations)
            
            performanceMetrics.averageExecutionTimeOperations = 
                (performanceMetrics.averageExecutionTimeOperations * (totalCalls - 1) + executionTime) / totalCalls
            
            performanceMetrics.cacheHitRateOperations = 
                (performanceMetrics.cacheHitRateOperations * (totalCalls - 1) + cacheHitRate) / totalCalls
            
            if memoryUsage > 0 {
                performanceMetrics.memoryUsageOperations = 
                    (performanceMetrics.memoryUsageOperations * (totalCalls - 1) + memoryUsage) / totalCalls
            }
        }
    }
    
    private func generateRecommendations() -> String {
        var recommendations: [String] = []
        
        // Migration progress recommendations
        if migrationStats.migrationPercentage < 25 {
            recommendations.append("• Consider enabling guest checks for more configurations")
        } else if migrationStats.migrationPercentage > 75 {
            recommendations.append("• Migration nearly complete - prepare for legacy cleanup")
        }
        
        // Performance recommendations
        if performanceMetrics.performanceImprovement < 50 {
            recommendations.append("• Performance gains below target - investigate bottlenecks")
        } else {
            recommendations.append("• Excellent performance improvements achieved")
        }
        
        // Accuracy recommendations
        if validationResults.accuracyPercentage < 95 {
            recommendations.append("• Data accuracy below 95% - review transformation logic")
        }
        
        if validationResults.validationsRequiringRollback > 0 {
            recommendations.append("• CRITICAL: Some locations require rollback to operations totals")
        }
        
        return recommendations.isEmpty ? "• All systems performing well" : recommendations.joined(separator: "\n")
    }
    
    private func alertCriticalValidationIssue(configuration: BIAPIConfiguration, rollbackCount: Int) {
        print("🚨 [MIGRATION_ALERT] CRITICAL: \(rollbackCount) locations in \(configuration.configurationName) require rollback")
        print("🚨 [MIGRATION_ALERT] Consider disabling useGuestChecksForSales for this configuration")
        
        // In a production app, this would send notifications to administrators
        // For now, we'll just log the critical alert
    }
}

// MARK: - Enums

enum DataSource: String {
    case guestChecks = "getGuestChecks"
    case operationsTotals = "getOperationsDailyTotals"
    case quarterHourTotals = "getOrderTypeQuarterHourTotals"
}

enum HealthStatus: String, CaseIterable {
    case notStarted = "Not Started"
    case healthy = "Healthy"
    case warning = "Warning"
    case critical = "Critical"
    
    var color: Color {
        switch self {
        case .notStarted:
            return .gray
        case .healthy:
            return .green
        case .warning:
            return .orange
        case .critical:
            return .red
        }
    }
    
    var systemImage: String {
        switch self {
        case .notStarted:
            return "minus.circle"
        case .healthy:
            return "checkmark.circle.fill"
        case .warning:
            return "exclamationmark.triangle.fill"
        case .critical:
            return "xmark.circle.fill"
        }
    }
}

// MARK: - Extensions

extension GuestCheckMigrationMonitor {
    /// Static instance for app-wide monitoring
    static let shared = GuestCheckMigrationMonitor()
    
    /// Quick status check for dashboard display
    var quickStatus: String {
        let healthStatus = getHealthStatus()
        let migrationProgress = migrationStats.migrationPercentage
        let accuracy = validationResults.accuracyPercentage
        
        return "\(healthStatus.rawValue) • \(String(format: "%.0f", migrationProgress))% migrated • \(String(format: "%.0f", accuracy))% accurate"
    }
    
    /// Export metrics for analysis
    func exportMetrics() -> [String: Any] {
        return [
            "migration_percentage": migrationStats.migrationPercentage,
            "performance_improvement": performanceMetrics.performanceImprovement,
            "accuracy_percentage": validationResults.accuracyPercentage,
            "cache_hit_improvement": performanceMetrics.cacheEfficiencyImprovement,
            "health_status": getHealthStatus().rawValue,
            "total_validations": validationResults.totalValidations,
            "export_date": ISO8601DateFormatter().string(from: Date())
        ]
    }
}