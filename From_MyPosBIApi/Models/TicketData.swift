import Foundation
import SwiftUI

// MARK: - API Response Models

struct GuestCheckResponse: Codable {
    let curUTC: String
    let guestChecks: [GuestCheck]
}

struct GuestCheck: Codable, Identifiable, Equatable {
    let guestCheckId: Int
    let chkNum: Int
    let chkTtl: Double
    let clsdFlag: Bool
    let clsdLcl: String?        // Può essere null se ticket non chiuso
    let otNum: Int
    let cancelFlag: Bool
    let opnBusDt: String
    let opnLcl: String
    let clsdBusDt: String?      // Può essere null se ticket non chiuso
    
    var id: Int { guestCheckId }
}

// MARK: - Ticket Detail Models (UI Models)

struct TicketDetail: Identifiable, Codable, Equatable {
    let id: Int               // This is the guestCheckId
    let chkNum: Int           // Check number
    let clsdFlag: Bool        // Closed flag (lock icon)
    let clsdLcl: String       // Closed local time
    let otNum: Int            // Order type number
    let chkTtl: Double        // Check total
    let configurationId: UUID? // For order type mapping lookup
    // Rimossi: net, otName, taxes, discount
    
    // Computed properties for display
    var formattedClsdTime: String {
        // Try different date formats from API
        let formatters = [
            "yyyy-MM-dd'T'HH:mm:ss",    // Format with T
            "yyyy-MM-dd HH:mm:ss",      // Format without T
            "dd/MM/yy HH:mm"            // Already formatted
        ]
        
        for format in formatters {
            let formatter = DateFormatter()
            formatter.dateFormat = format
            
            if let date = formatter.date(from: clsdLcl) {
                let displayFormatter = DateFormatter()
                displayFormatter.dateFormat = "dd/MM/yy HH:mm"
                return displayFormatter.string(from: date)
            }
        }
        
        // If no format works, return as is
        return clsdLcl
    }
    
    var statusIcon: String {
        return clsdFlag ? "lock.fill" : "lock.open"
    }
    
    var statusColor: String {
        return clsdFlag ? "green" : "orange"
    }
    
    /// Get the display name for order type (will be set by the view)
    var orderTypeDisplayName: String?
    
    // Convert GuestCheck to TicketDetail
    init(from guestCheck: GuestCheck, configurationId: UUID? = nil) {
        self.id = guestCheck.guestCheckId  // Use the real guestCheckId
        self.chkNum = guestCheck.chkNum
        self.clsdFlag = guestCheck.clsdFlag
        self.clsdLcl = guestCheck.clsdLcl ?? guestCheck.opnLcl  // Use opnLcl if clsdLcl is null
        self.otNum = guestCheck.otNum
        self.chkTtl = guestCheck.chkTtl
        self.configurationId = configurationId
    }
    
    // Standard initializer
    init(id: Int, chkNum: Int, clsdFlag: Bool, clsdLcl: String, otNum: Int, chkTtl: Double, configurationId: UUID? = nil) {
        self.id = id
        self.chkNum = chkNum
        self.clsdFlag = clsdFlag
        self.clsdLcl = clsdLcl
        self.otNum = otNum
        self.chkTtl = chkTtl
        self.configurationId = configurationId
    }
    

}

// MARK: - Location Summary Data

struct LocationSummary: Equatable {
    let locationName: String
    let locRef: String
    let totalSales: Double
    let ticketCount: Int
    let tickets: [TicketDetail]
    

    
    // Create from API data
    init(from guestChecks: [GuestCheck], locationName: String, locRef: String, configurationId: UUID? = nil) {
        let tickets = guestChecks.map { TicketDetail(from: $0, configurationId: configurationId) }
        let totalSales = tickets.reduce(0) { $0 + $1.chkTtl }
        
        self.locationName = locationName
        self.locRef = locRef
        self.totalSales = totalSales
        self.ticketCount = tickets.count
        self.tickets = tickets
    }
}

// MARK: - Sorting Support

enum TicketSortColumn: CaseIterable {
    case chkNum
    case clsdFlag
    case clsdLcl
    case otNum
    case chkTtl
    // Rimossi: otName, net
    
    var displayName: String {
        switch self {
        case .chkNum: return "chk"
        case .clsdFlag: return "clsd"
        case .clsdLcl: return "clsd"
        case .otNum: return "OT"
        case .chkTtl: return "chkTtl"
        }
    }
    
    var width: CGFloat {
        switch self {
        case .chkNum: return 60
        case .clsdFlag: return 30
        case .clsdLcl: return 120
        case .otNum: return 80
        case .chkTtl: return 70
        }
    }
    
    var alignment: Alignment {
        switch self {
        case .chkNum: return .leading
        case .clsdFlag: return .center
        case .clsdLcl: return .leading
        case .otNum: return .leading
        case .chkTtl: return .trailing
        }
    }
}

// MARK: - API Request Models

struct GuestChecksRequest: Codable {
    let applicationName: String
    let busDt: String
    let locRef: String
    let include: String
    let changedSinceUTC: String?  // Per chiamate successive (real-time updates)
    
    init(applicationName: String, busDt: String, locRef: String, include: String, changedSinceUTC: String? = nil) {
        self.applicationName = applicationName
        self.busDt = busDt
        self.locRef = locRef
        self.include = include
        self.changedSinceUTC = changedSinceUTC
    }
}

struct JournalLogRequest: Codable {
    let applicationName: String
    let busDt: String
    let locRef: String
    let searchCriteria: String
}

// MARK: - Journal Log Response Models

struct JournalLogResponse {
    let rawData: [String: Any]
    
    init(rawData: [String: Any]) {
        self.rawData = rawData
    }
    
    // Pretty formatted JSON string for display
    var prettyJSON: String {
        guard let jsonData = try? JSONSerialization.data(withJSONObject: rawData, options: .prettyPrinted),
              let jsonString = String(data: jsonData, encoding: .utf8) else {
            return "Invalid JSON data"
        }
        return jsonString
    }
    
    // Extract journalTxt from revenueCenters.logDetails
    var journalTexts: [String] {
        guard let revenueCenters = rawData["revenueCenters"] as? [[String: Any]] else {
            return []
        }
        
        var texts: [String] = []
        
        for rvc in revenueCenters {
            let logDetails = rvc["logDetails"] as? [[String: Any]] ?? []
            for log in logDetails {
                if let txt = log["journalTxt"] as? String {
                    texts.append(txt)
                }
            }
        }
        
        return texts
    }
    
    // Extract logDetails from revenueCenters (keep for fallback)
    var logDetails: [LogDetail] {
        guard let revenueCenters = rawData["revenueCenters"] as? [[String: Any]] else {
            return []
        }
        
        var allLogDetails: [LogDetail] = []
        
        for revenueCenter in revenueCenters {
            if let logDetailsArray = revenueCenter["logDetails"] as? [[String: Any]] {
                for logDetailData in logDetailsArray {
                    let logDetail = LogDetail(from: logDetailData)
                    allLogDetails.append(logDetail)
                }
            }
        }
        
        return allLogDetails
    }
}

// MARK: - Log Detail Models

struct LogDetail {
    let guestCheckId: Int?
    let chkNum: Int?
    let logType: String?
    let logTime: String?
    let itemName: String?
    let quantity: Double?
    let price: Double?
    let amount: Double?
    let employeeId: String?
    let workstationId: String?
    let menuItem: String?
    let modifiers: String?
    let discountName: String?
    let discountAmount: Double?
    let taxName: String?
    let taxAmount: Double?
    let paymentType: String?
    let paymentAmount: Double?
    let rawData: [String: Any]
    
    init(from data: [String: Any]) {
        self.guestCheckId = data["guestCheckId"] as? Int
        self.chkNum = data["chkNum"] as? Int
        self.logType = data["logType"] as? String
        self.logTime = data["logTime"] as? String
        self.itemName = data["itemName"] as? String ?? data["menuItemName"] as? String
        self.quantity = data["quantity"] as? Double ?? data["qty"] as? Double
        self.price = data["price"] as? Double ?? data["unitPrice"] as? Double
        self.amount = data["amount"] as? Double ?? data["totalAmount"] as? Double
        self.employeeId = data["employeeId"] as? String ?? data["empId"] as? String
        self.workstationId = data["workstationId"] as? String ?? data["wsId"] as? String
        self.menuItem = data["menuItem"] as? String
        self.modifiers = data["modifiers"] as? String
        self.discountName = data["discountName"] as? String ?? data["dscName"] as? String
        self.discountAmount = data["discountAmount"] as? Double ?? data["dscAmt"] as? Double
        self.taxName = data["taxName"] as? String
        self.taxAmount = data["taxAmount"] as? Double ?? data["taxAmt"] as? Double
        self.paymentType = data["paymentType"] as? String ?? data["pmtType"] as? String
        self.paymentAmount = data["paymentAmount"] as? Double ?? data["pmtAmt"] as? Double
        self.rawData = data
    }
    
    var formattedLogTime: String {
        guard let logTime = logTime else { return "N/A" }
        
        // Try to parse and format the time
        let formatters = [
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd HH:mm:ss",
            "HH:mm:ss"
        ]
        
        for format in formatters {
            let formatter = DateFormatter()
            formatter.dateFormat = format
            
            if let date = formatter.date(from: logTime) {
                let displayFormatter = DateFormatter()
                displayFormatter.dateFormat = "HH:mm:ss"
                return displayFormatter.string(from: date)
            }
        }
        
        return logTime
    }
    
    var displayDescription: String {
        var parts: [String] = []
        
        if let logType = logType {
            parts.append("[\(logType)]")
        }
        
        if let itemName = itemName {
            parts.append(itemName)
        }
        
        if let quantity = quantity, quantity != 1.0 {
            parts.append("Qty: \(quantity)")
        }
        
        if let amount = amount {
            parts.append("€\(String(format: "%.2f", amount))")
        }
        
        if let discountName = discountName {
            parts.append("Sconto: \(discountName)")
        }
        
        if let paymentType = paymentType {
            parts.append("Pagamento: \(paymentType)")
        }
        
        return parts.isEmpty ? "Log Entry" : parts.joined(separator: " • ")
    }
}

// MARK: - Error Types

enum TicketDataError: Error, LocalizedError {
    case authenticationFailed
    case invalidResponse
    case networkError
    case noData
    
    var errorDescription: String? {
        switch self {
        case .authenticationFailed:
            return "Autenticazione fallita"
        case .invalidResponse:
            return "Risposta API non valida"
        case .networkError:
            return "Errore di rete"
        case .noData:
            return "Nessun dato disponibile"
        }
    }
}