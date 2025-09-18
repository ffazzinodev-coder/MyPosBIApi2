import Foundation
import SwiftUI

#if canImport(mach)
import Darwin.Mach
#endif

// MARK: - Performance Metrics Models

struct OptimizationMetrics {
    // Execution time improvements
    var averageExecutionTime: TimeInterval
    var p95ExecutionTime: TimeInterval
    var p99ExecutionTime: TimeInterval
    
    // Cache performance
    var localCacheHitRate: Double    // Target: >80%
    var hybridCacheHitRate: Double   // Target: >90%
    var cacheWriteLatency: TimeInterval
    
    // Resource utilization
    var memoryUsage: UInt64          // Target: <50% of current
    var databaseConnections: Int     // Target: <50% of current
    
    // Error rates
    var apiErrorRate: Double         // Target: <2%
    var cacheErrorRate: Double       // Target: <1%
}

struct PerformanceSnapshot {
    let timestamp: Date
    let executionTime: TimeInterval
    let locationsProcessed: Int
    let successfulLocations: Int
    let failedLocations: Int
    let cacheHits: Int
    let cacheMisses: Int
    let memoryUsed: UInt64
    let pipelineType: PipelineType
    
    enum PipelineType: String {
        case optimized = "Optimized"
    }
}

@MainActor
class PerformanceMetricsService: ObservableObject {
    @Published private(set) var snapshots: [PerformanceSnapshot] = []
    @Published private(set) var currentMetrics: OptimizationMetrics?
    
    private let maxSnapshots = 100 // Keep last 100 performance snapshots
    
    // MARK: - Performance Tracking
    
    func recordPerformanceSnapshot(
        executionTime: TimeInterval,
        locationsProcessed: Int,
        successfulLocations: Int,
        failedLocations: Int,
        cacheHits: Int,
        cacheMisses: Int,
        pipelineType: PerformanceSnapshot.PipelineType
    ) {
        let memoryUsed = getMemoryUsage()
        
        let snapshot = PerformanceSnapshot(
            timestamp: Date(),
            executionTime: executionTime,
            locationsProcessed: locationsProcessed,
            successfulLocations: successfulLocations,
            failedLocations: failedLocations,
            cacheHits: cacheHits,
            cacheMisses: cacheMisses,
            memoryUsed: memoryUsed,
            pipelineType: pipelineType
        )
        
        snapshots.append(snapshot)
        
        // Keep only the most recent snapshots
        if snapshots.count > maxSnapshots {
            snapshots.removeFirst(snapshots.count - maxSnapshots)
        }
        
        // Update current metrics
        updateCurrentMetrics()
        
        // Check for performance regressions
        checkPerformanceRegression(snapshot)
        
        print("📊 [PERFORMANCE] Recorded snapshot: \(snapshot.executionTime)s, \(snapshot.locationsProcessed) locations, \(snapshot.pipelineType.rawValue)")
    }
    
    private func updateCurrentMetrics() {
        guard !snapshots.isEmpty else { return }
        
        let recentSnapshots = Array(snapshots.suffix(20)) // Last 20 snapshots
        
        let executionTimes = recentSnapshots.map { $0.executionTime }
        let avgExecution = executionTimes.reduce(0, +) / Double(executionTimes.count)
        let sortedTimes = executionTimes.sorted()
        let p95Index = Int(Double(sortedTimes.count) * 0.95)
        let p99Index = Int(Double(sortedTimes.count) * 0.99)
        
        let totalCacheRequests = recentSnapshots.reduce(0) { $0 + $1.cacheHits + $1.cacheMisses }
        let totalCacheHits = recentSnapshots.reduce(0) { $0 + $1.cacheHits }
        let cacheHitRate = totalCacheRequests > 0 ? Double(totalCacheHits) / Double(totalCacheRequests) : 0.0
        
        let totalRequests = recentSnapshots.reduce(0) { $0 + $1.locationsProcessed }
        let totalFailures = recentSnapshots.reduce(0) { $0 + $1.failedLocations }
        let errorRate = totalRequests > 0 ? Double(totalFailures) / Double(totalRequests) : 0.0
        
        currentMetrics = OptimizationMetrics(
            averageExecutionTime: avgExecution,
            p95ExecutionTime: sortedTimes[min(p95Index, sortedTimes.count - 1)],
            p99ExecutionTime: sortedTimes[min(p99Index, sortedTimes.count - 1)],
            localCacheHitRate: cacheHitRate, // Simplified for now
            hybridCacheHitRate: cacheHitRate,
            cacheWriteLatency: 0.05, // Placeholder
            memoryUsage: recentSnapshots.last?.memoryUsed ?? 0,
            databaseConnections: 10, // Placeholder
            apiErrorRate: errorRate,
            cacheErrorRate: 0.01 // Placeholder
        )
    }
    
    private func checkPerformanceRegression(_ snapshot: PerformanceSnapshot) {
        guard snapshots.count >= 10 else { return }
        
        let recentSnapshots = Array(snapshots.suffix(10))
        let previousSnapshots = Array(snapshots.dropLast(5).suffix(10))
        
        let recentAvg = recentSnapshots.map { $0.executionTime }.reduce(0, +) / Double(recentSnapshots.count)
        let previousAvg = previousSnapshots.map { $0.executionTime }.reduce(0, +) / Double(previousSnapshots.count)
        
        if recentAvg > previousAvg * 1.3 {
            print("⚠️ [PERFORMANCE_ALERT] Performance regression detected: \(String(format: "%.3f", recentAvg))s vs baseline \(String(format: "%.3f", previousAvg))s")
        }
        
        // Cache hit rate alert
        let totalRequests = recentSnapshots.reduce(0) { $0 + $1.cacheHits + $1.cacheMisses }
        let totalHits = recentSnapshots.reduce(0) { $0 + $1.cacheHits }
        let hitRate = totalRequests > 0 ? Double(totalHits) / Double(totalRequests) : 0.0
        
        if hitRate < 0.7 {
            print("⚠️ [PERFORMANCE_ALERT] Low cache hit rate: \(String(format: "%.1f%%", hitRate * 100))")
        }
        
        // Error rate alert
        let totalProcessed = recentSnapshots.reduce(0) { $0 + $1.locationsProcessed }
        let totalFailed = recentSnapshots.reduce(0) { $0 + $1.failedLocations }
        let errorRate = totalProcessed > 0 ? Double(totalFailed) / Double(totalProcessed) : 0.0
        
        if errorRate > 0.05 {
            print("⚠️ [PERFORMANCE_ALERT] High error rate: \(String(format: "%.1f%%", errorRate * 100))")
        }
    }
    
    // MARK: - Utility Methods
    
    private func getMemoryUsage() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size)/4
        
        let kerr: kern_return_t = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: 1) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        
        if kerr == KERN_SUCCESS {
            return info.resident_size
        }
        
        return 0
    }
    
    func getFormattedMetrics() -> String {
        guard let metrics = currentMetrics else { return "No metrics available" }
        
        return """
        Performance Metrics:
        - Average Execution: \(String(format: "%.3f", metrics.averageExecutionTime))s
        - P95 Execution: \(String(format: "%.3f", metrics.p95ExecutionTime))s  
        - P99 Execution: \(String(format: "%.3f", metrics.p99ExecutionTime))s
        - Cache Hit Rate: \(String(format: "%.1f%%", metrics.hybridCacheHitRate * 100))
        - API Error Rate: \(String(format: "%.1f%%", metrics.apiErrorRate * 100))
        - Memory Usage: \(ByteCountFormatter.string(fromByteCount: Int64(metrics.memoryUsage), countStyle: .memory))
        """
    }
    
    func clearMetrics() {
        snapshots.removeAll()
        currentMetrics = nil
        print("📊 [PERFORMANCE] Metrics cleared")
    }
    
    // MARK: - Performance Comparison
    
    func getPerformanceComparison() -> (avgTime: TimeInterval, totalSnapshots: Int)? {
        let optimizedSnapshots = snapshots.filter { $0.pipelineType == .optimized }
        
        guard !optimizedSnapshots.isEmpty else { return nil }
        
        let avgTime = optimizedSnapshots.map { $0.executionTime }.reduce(0, +) / Double(optimizedSnapshots.count)
        
        return (avgTime, optimizedSnapshots.count)
    }
}