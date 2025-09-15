import SwiftUI

enum BIAPIEndpoint: String, CaseIterable {
    case getLatestBusDt = "getLatestBusDt"
    case getLocationDimensions = "getLocationDimensions"
    case getRevenueCenterDimensions = "getRevenueCenterDimensions"
    
    var displayName: String {
        switch self {
        case .getLatestBusDt:
            return "Get Latest Business Date"
        case .getLocationDimensions:
            return "Get Location Dimensions"
        case .getRevenueCenterDimensions:
            return "Get Revenue Center Dimensions"
        }
    }
    
    var description: String {
        switch self {
        case .getLatestBusDt:
            return "Gets the latest business date for a specified location"
        case .getLocationDimensions:
            return "Gets the location information for all or a specified location (locRef optional)"
        case .getRevenueCenterDimensions:
            return "Gets the revenue centers configured for the specified location"
        }
    }
    
    var requiresLocRef: Bool {
        switch self {
        case .getLatestBusDt, .getRevenueCenterDimensions:
            return true
        case .getLocationDimensions:
            return false // locRef is optional for this endpoint
        }
    }
}

struct APITesterView: View {
    let configuration: BIAPIConfiguration
    let tokenService: BIAPITokenService
    
    @Environment(\.dismiss) private var dismiss
    @State private var selectedEndpoint: BIAPIEndpoint = .getLatestBusDt
    @State private var locRef = ""
    @State private var responseData: String = ""
    @State private var fullResponseData: String = ""
    @State private var isResponseTruncated = false
    @State private var showFullResponse = false
    @State private var useFieldFiltering = true // Default to true for better performance
    @State private var errorMessage: String?
    @State private var isLoading = false
    
    private let maxResponseLength = 5000 // Maximum characters to show initially
    
    private var currentToken: BIAPIToken? {
        // Always use the token specific to THIS configuration, not the "current" one
        tokenService.tokens.first { $0.configurationId == configuration.id && $0.isValid } ?? 
        tokenService.tokens.first { $0.configurationId == configuration.id }
    }
    
    var body: some View {
        Form {
                Section("Configuration") {
                    Text("Name: \(configuration.configurationName)")
                    Text("Base URL: \(configuration.baseURL)")
                    Text("Org ID: \(configuration.orgIdentifier)")
                }
                
                Section("API Test") {
                    Picker("Endpoint", selection: $selectedEndpoint) {
                        ForEach(BIAPIEndpoint.allCases, id: \.self) { endpoint in
                            VStack(alignment: .leading) {
                                Text(endpoint.displayName)
                                Text(endpoint.description)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .tag(endpoint)
                        }
                    }
                    .pickerStyle(.menu)
                    
                    if selectedEndpoint.requiresLocRef {
                        TextField("Location Reference (required)", text: $locRef)
                            .textInputAutocapitalization(.characters)
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            TextField("Location Reference (optional)", text: $locRef)
                                .textInputAutocapitalization(.characters)
                            
                            if selectedEndpoint == .getLocationDimensions && locRef.isEmpty {
                                HStack {
                                    Image(systemName: "info.circle.fill")
                                        .foregroundColor(.orange)
                                        .font(.caption)
                                    Text(useFieldFiltering ? 
                                         "Empty will return all locations (server-side filtered)" :
                                         "Empty will return all locations (full response)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                    
                    // Field filtering option for getLocationDimensions
                    if selectedEndpoint == .getLocationDimensions {
                        Toggle("Use Field Filtering", isOn: $useFieldFiltering)
                            .font(.caption)
                        
                        if useFieldFiltering {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Server-side Filtered Fields:")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                Text("locations.locRef, locations.name, locations.active, locations.tz, locations.curr")
                                    .font(.caption2)
                                    .foregroundColor(.blue)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.blue.opacity(0.1))
                                    .cornerRadius(6)
                            }
                        }
                    }
                    
                    if let token = currentToken {
                        HStack {
                            Text("Token Status:")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Spacer()
                            Text(token.status.rawValue)
                                .font(.caption)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(token.isValid ? Color.green.opacity(0.2) : Color.red.opacity(0.2))
                                .foregroundColor(token.isValid ? .green : .red)
                                .cornerRadius(4)
                        }
                        
                        Button("Test API Call") {
                            Task {
                                await testAPICall()
                            }
                        }
                        .disabled(isLoading || !token.isValid || (selectedEndpoint.requiresLocRef && locRef.isEmpty))
                    } else {
                        Text("No valid token available")
                            .foregroundColor(.red)
                            .font(.caption)
                    }
                }
                
                if let error = errorMessage {
                    Section("Error") {
                        Text(error)
                            .foregroundColor(.red)
                            .font(.caption)
                    }
                }
                
                if !responseData.isEmpty {
                    Section("Response") {
                        // Response size indicator
                        HStack {
                            Image(systemName: "doc.text")
                                .foregroundColor(.secondary)
                            Text("Response size: \(formatResponseSize())")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Spacer()
                            if isResponseTruncated {
                                Text("Showing \(maxResponseLength) chars")
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.orange.opacity(0.2))
                                    .foregroundColor(.orange)
                                    .cornerRadius(4)
                            }
                        }
                        .padding(.bottom, 4)
                        
                        ScrollView {
                            Text(showFullResponse ? fullResponseData : responseData)
                                .font(.system(.caption, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                                .lineLimit(showFullResponse ? nil : 500) // Limit lines for performance
                        }
                        .frame(maxHeight: showFullResponse ? 500 : 300)
                        
                        if isResponseTruncated {
                            VStack(spacing: 8) {
                                HStack {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundColor(.orange)
                                    Text("Response truncated for better performance")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Spacer()
                                }
                                
                                Button(action: {
                                    withAnimation(.easeInOut(duration: 0.3)) {
                                        showFullResponse.toggle()
                                    }
                                }) {
                                    HStack {
                                        Image(systemName: showFullResponse ? "eye.slash" : "eye")
                                        Text(showFullResponse ? "Show Truncated" : "Show Full Response")
                                    }
                                    .font(.caption)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.blue.opacity(0.1))
                                    .foregroundColor(.blue)
                                    .cornerRadius(8)
                                }
                            }
                            .padding(.top, 8)
                        }
                    }
                }
                
                if isLoading {
                    Section {
                        VStack(spacing: 8) {
                            HStack {
                                Spacer()
                                ProgressView()
                                    .scaleEffect(1.2)
                                Spacer()
                            }
                            
                            Text(selectedEndpoint == .getLocationDimensions && locRef.isEmpty ? 
                                 "Fetching all locations (may take longer)..." : 
                                 "Calling API...")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding()
                    }
                }
        }
        .navigationTitle("API Tester")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("Done") {
                    dismiss()
                }
            }
        }
        .onAppear {
            // Pre-popola con la default locRef dalla configurazione se disponibile
            if locRef.isEmpty {
                locRef = "1" // Default since defaultLocRef removed in simplified implementation
            }
        }
    }
    
    private func testAPICall() async {
        print("🔗 [API_TEST] Testing API call for configuration: \(configuration.configurationName)")
        print("🔗 [API_TEST] Configuration org: \(configuration.orgIdentifier)")
        print("🔗 [API_TEST] Current token from service: \(tokenService.currentToken?.configurationId.uuidString ?? "nil")")
        print("🔗 [API_TEST] Available tokens: \(tokenService.tokens.count)")
        
        guard let token = currentToken else {
            print("🔗 [API_TEST] ❌ No token available!")
            await MainActor.run {
                errorMessage = "No valid token available"
            }
            return
        }
        
        print("🔗 [API_TEST] Using token for configId: \(token.configurationId)")
        print("🔗 [API_TEST] Token valid: \(token.isValid)")
        
        // Validate required parameters
        if selectedEndpoint.requiresLocRef && locRef.isEmpty {
            await MainActor.run {
                errorMessage = "Location Reference is required for this endpoint"
            }
            return
        }
        
        await MainActor.run {
            isLoading = true
            responseData = ""
            fullResponseData = ""
            isResponseTruncated = false
            showFullResponse = false
            errorMessage = nil
        }
        
        do {
            let result = try await performBIAPICall(
                endpoint: selectedEndpoint.rawValue,
                token: token,
                locRef: locRef.isEmpty ? nil : locRef,
                useFieldFiltering: useFieldFiltering
            )
            
            // Format successful response
            let responseWrapper = [
                "success": true,
                "endpoint": selectedEndpoint.rawValue,
                "locRef": locRef.isEmpty ? "(none)" : locRef,
                "timestamp": ISO8601DateFormatter().string(from: Date()),
                "server_filtered": useFieldFiltering && selectedEndpoint == .getLocationDimensions,
                "data": result
            ] as [String: Any]
            
            // Process response in background to avoid UI blocking
            let wrapperData = try JSONSerialization.data(withJSONObject: responseWrapper, options: .prettyPrinted)
            let fullResponse = String(data: wrapperData, encoding: .utf8) ?? "Failed to format response"
            
            // Check if response needs to be truncated
            let shouldTruncate = fullResponse.count > maxResponseLength
            let displayResponse = shouldTruncate ? 
                String(fullResponse.prefix(maxResponseLength)) + "\n\n... (truncated)" : 
                fullResponse
            
            await MainActor.run {
                fullResponseData = fullResponse
                responseData = displayResponse
                isResponseTruncated = shouldTruncate
                isLoading = false
            }
            
        } catch {
            // Format error response
            let errorResponse = [
                "success": false,
                "endpoint": selectedEndpoint.rawValue,
                "locRef": locRef.isEmpty ? "(none)" : locRef,
                "timestamp": ISO8601DateFormatter().string(from: Date()),
                "error": error.localizedDescription
            ] as [String: Any]
            
            let errorResponseString: String
            do {
                let errorData = try JSONSerialization.data(withJSONObject: errorResponse, options: .prettyPrinted)
                errorResponseString = String(data: errorData, encoding: .utf8) ?? "Failed to format error response"
            } catch {
                errorResponseString = "Error: \(error.localizedDescription)"
            }
            
            // Apply same truncation logic for errors if needed
            let shouldTruncate = errorResponseString.count > maxResponseLength
            let displayResponse = shouldTruncate ? 
                String(errorResponseString.prefix(maxResponseLength)) + "\n\n... (truncated)" : 
                errorResponseString
            
            await MainActor.run {
                errorMessage = error.localizedDescription
                fullResponseData = errorResponseString
                responseData = displayResponse
                isResponseTruncated = shouldTruncate
                isLoading = false
            }
        }
    }
    
    private func formatResponseSize() -> String {
        let size = fullResponseData.isEmpty ? responseData.count : fullResponseData.count
        if size < 1024 {
            return "\(size) chars"
        } else if size < 1024 * 1024 {
            return String(format: "%.1f KB", Double(size) / 1024.0)
        } else {
            return String(format: "%.1f MB", Double(size) / (1024.0 * 1024.0))
        }
    }
    
    private func performBIAPICall(
        endpoint: String,
        token: BIAPIToken,
        locRef: String?,
        useFieldFiltering: Bool = true
    ) async throws -> Any {
        
        // Build URL according to Oracle BIAPI documentation
        let urlString = "\(configuration.baseURL)/bi/v1/\(configuration.orgIdentifier)/\(endpoint)"
        
        print("🔗 [BIAPI] Calling: \(urlString)")
        
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(token.accessToken)", forHTTPHeaderField: "Authorization")
        
        // Set longer timeout for potentially large responses
        request.timeoutInterval = 60.0
        
        // Create request body based on endpoint
        var requestBody: [String: Any] = [:]
        if let locRef = locRef, !locRef.isEmpty {
            requestBody["locRef"] = locRef
        }
        
        // Add field filtering for getLocationDimensions with correct parent object syntax
        if endpoint == "getLocationDimensions" && useFieldFiltering {
            requestBody["include"] = "locations.locRef,locations.name,locations.active,locations.tz,locations.curr,curUTC"
        }
        
        let jsonData = try JSONSerialization.data(withJSONObject: requestBody, options: [])
        request.httpBody = jsonData
        
        print("📤 [BIAPI] Request body: \(String(data: jsonData, encoding: .utf8) ?? "N/A")")
        
        // Perform request
        let (data, response) = try await URLSession.shared.data(for: request)
        
        // Log raw response
        if let responseString = String(data: data, encoding: .utf8) {
            print("📥 [BIAPI] Raw response: \(responseString)")
        }
        
        // Check HTTP status
        if let httpResponse = response as? HTTPURLResponse {
            print("📊 [BIAPI] Status code: \(httpResponse.statusCode)")
            
            if httpResponse.statusCode == 401 {
                throw URLError(.userAuthenticationRequired)
            }
            
            if httpResponse.statusCode >= 400 {
                throw URLError(.badServerResponse)
            }
        }
        
        // Parse JSON response
        let jsonResponse = try JSONSerialization.jsonObject(with: data, options: [])
        return jsonResponse
    }
}

