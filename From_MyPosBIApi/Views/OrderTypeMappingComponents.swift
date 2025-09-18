import SwiftUI

// MARK: - Supporting Views for Order Type Mapping

struct OrderTypeMappingStatCard: View {
    let title: String
    let value: String
    let icon: String
    let color: Color
    
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(color)
            
            Text(value)
                .font(.title3)
                .fontWeight(.bold)
                .foregroundColor(.primary)
            
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Color(.systemGray6))
        .cornerRadius(12)
    }
}

struct OrderTypeMappingRowView: View {
    let mapping: OrderTypeMapping
    let onEdit: () -> Void
    let onDelete: () -> Void
    
    var body: some View {
        HStack(spacing: 12) {
            // Drag handle
            Image(systemName: "line.3.horizontal")
                .font(.caption)
                .foregroundColor(.secondary)
                .padding(.trailing, 4)
            
            // Mapping content
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(mapping.orderTypeName)
                        .font(.subheadline)
                        .fontWeight(.medium)
                        .foregroundColor(.primary)
                    
                    Image(systemName: "arrow.right")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Text(mapping.orderTypeGroup)
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(.blue)
                    
                    Spacer()
                }
                
                Text("Created \(mapping.createdAt, style: .relative) ago")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            
            // Action buttons
            HStack(spacing: 16) {
                Image(systemName: "pencil")
                    .font(.caption)
                    .foregroundColor(.blue)
                    .frame(width: 28, height: 28)
                    .background(Color.blue.opacity(0.1))
                    .cornerRadius(6)
                    .onTapGesture {
                        print("🔍 [ORDER_TYPE_MAPPING] 🔵 EDIT TAP GESTURE for: \(mapping.orderTypeName)")
                        onEdit()
                    }
                
                Image(systemName: "trash")
                    .font(.caption)
                    .foregroundColor(.red)
                    .frame(width: 28, height: 28)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(6)
                    .onTapGesture {
                        print("🔍 [ORDER_TYPE_MAPPING] 🔴 DELETE TAP GESTURE for: \(mapping.orderTypeName)")
                        onDelete()
                    }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(Color(.systemBackground))
        .cornerRadius(8)
        .shadow(color: .black.opacity(0.05), radius: 2, x: 0, y: 1)
    }
}

struct OrderTypeMappingEmptyStateView: View {
    let icon: String
    let title: String
    let subtitle: String
    let actionTitle: String
    let action: () -> Void
    
    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            
            Image(systemName: icon)
                .font(.system(size: 60))
                .foregroundColor(.gray)
            
            VStack(spacing: 8) {
                Text(title)
                    .font(.title2)
                    .fontWeight(.semibold)
                    .foregroundColor(.primary)
                
                Text(subtitle)
                    .font(.body)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            
            Button(action: action) {
                HStack {
                    Image(systemName: "plus")
                    Text(actionTitle)
                }
                .fontWeight(.medium)
                .foregroundColor(.white)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
                .background(Color.blue)
                .cornerRadius(8)
            }
            
            Spacer()
        }
        .padding()
    }
}



// MARK: - Edit Mapping View

struct EditMappingView: View {
    let mapping: OrderTypeMapping
    let configuration: BIAPIConfiguration
    let mappingService: OrderTypeMappingService
    let authManager: AuthManager
    
    @Environment(\.dismiss) private var dismiss
    
    @State private var orderTypeGroup: String
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    
    init(mapping: OrderTypeMapping, configuration: BIAPIConfiguration, mappingService: OrderTypeMappingService, authManager: AuthManager) {
        self.mapping = mapping
        self.configuration = configuration
        self.mappingService = mappingService
        self.authManager = authManager
        self._orderTypeGroup = State(initialValue: mapping.orderTypeGroup)
    }
    
    var body: some View {
        NavigationView {
            Form {
                Section {
                    if let successMessage = successMessage {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                            Text(successMessage)
                                .foregroundColor(.green)
                        }
                    }
                    
                    if let errorMessage = errorMessage {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.red)
                            Text(errorMessage)
                                .foregroundColor(.red)
                        }
                    }
                }
                
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Order Type")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        HStack {
                            Text(mapping.orderTypeName)
                                .font(.subheadline)
                                .fontWeight(.medium)
                            
                            Spacer()
                            
                            Text("ID: \(mapping.orderTypeNum)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color(.systemGray6))
                                .cornerRadius(4)
                        }
                    }
                } header: {
                    Text("Order Type Information")
                }
                
                Section {
                    TextField("Enter group name (e.g., Kiosk, MO)", text: $orderTypeGroup)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .autocapitalization(.none)
                        .autocorrectionDisabled()
                } header: {
                    Text("Group Assignment")
                }
                
                // Existing groups suggestions
                if !existingGroups.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Existing Groups")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            
                            VStack(spacing: 12) {
                                HStack(spacing: 12) {
                                    ForEach(Array(existingGroups.prefix(2)), id: \.self) { group in
                                        Text(group)
                                            .font(.caption)
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 10)
                                            .frame(maxWidth: .infinity)
                                            .background(orderTypeGroup == group ? Color.blue : Color.blue.opacity(0.1))
                                            .foregroundColor(orderTypeGroup == group ? .white : .blue)
                                            .cornerRadius(16)
                                            .onTapGesture {
                                                orderTypeGroup = group
                                            }
                                    }
                                }
                                
                                HStack(spacing: 12) {
                                    ForEach(Array(existingGroups.dropFirst(2)), id: \.self) { group in
                                        Text(group)
                                            .font(.caption)
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 10)
                                            .frame(maxWidth: .infinity)
                                            .background(orderTypeGroup == group ? Color.blue : Color.blue.opacity(0.1))
                                            .foregroundColor(orderTypeGroup == group ? .white : .blue)
                                            .cornerRadius(16)
                                            .onTapGesture {
                                                orderTypeGroup = group
                                            }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Edit Mapping")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        Task {
                            await saveMapping()
                        }
                    }
                    .disabled(!isFormValid || isLoading)
                    .fontWeight(.semibold)
                }
            }
        }
    }
    
    private var existingGroups: [String] {
        let allGroups = mappingService.mappings
            .filter { $0.configurationId == configuration.id }
            .map { $0.orderTypeGroup }
        return Array(Set(allGroups)).sorted()
    }
    
    private var isFormValid: Bool {
        !orderTypeGroup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    
    private func saveMapping() async {
        guard isFormValid else { return }
        
        isLoading = true
        errorMessage = nil
        
        let updatedMapping = OrderTypeMapping(
            id: mapping.id,
            configurationId: mapping.configurationId,
            orderTypeNum: mapping.orderTypeNum,
            orderTypeName: mapping.orderTypeName,
            orderTypeGroup: orderTypeGroup.trimmingCharacters(in: .whitespacesAndNewlines),
            userId: mapping.userId,
            createdAt: mapping.createdAt,
            updatedAt: Date()
        )
        
        let success = await mappingService.updateMapping(updatedMapping)
        
        if success {
            successMessage = "Mapping updated successfully!"
            
            // Dismiss after a short delay
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                dismiss()
            }
        } else {
            errorMessage = mappingService.errorMessage ?? "Failed to update mapping"
        }
        
        isLoading = false
    }
}

