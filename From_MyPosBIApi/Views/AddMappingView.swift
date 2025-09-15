import SwiftUI
import Supabase
import UIKit

struct AddMappingView: View {
    let configuration: BIAPIConfiguration
    let orderTypeService: OrderTypeService
    let mappingService: OrderTypeMappingService
    let authManager: AuthManager
    
    @Environment(\.dismiss) private var dismiss
    
    @State private var selectedOrderType: OrderType?
    @State private var orderTypeGroup = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @State private var selectedGroupAnimation = false
    
    var body: some View {
        NavigationView {
            Form {
                // Order Type Selection Section
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Select Order Type")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        if orderTypeService.orderTypes.isEmpty {
                            Text("No order types available. Generate order types first.")
                                .font(.caption)
                                .foregroundColor(.orange)
                                .padding(.vertical, 8)
                        } else {
                            Picker("Order Type", selection: $selectedOrderType) {
                                Text("Select an order type")
                                    .tag(nil as OrderType?)
                                
                                ForEach(availableOrderTypes) { orderType in
                                    Text("\(orderType.orderTypeName) (ID: \(orderType.orderTypeNum))")
                                        .tag(orderType as OrderType?)
                                }
                            }
                            .pickerStyle(MenuPickerStyle())
                        }
                    }
                } header: {
                    Text("Order Type")
                } footer: {
                    Text("Select an order type to map to a group. Only unmapped order types are shown.")
                        .font(.caption)
                }
                
                // Group Assignment Section
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Order Type Group")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        TextField("Enter group name (e.g., Kiosk, MO)", text: $orderTypeGroup)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                            .autocapitalization(.none)
                            .autocorrectionDisabled()
                            .onChange(of: orderTypeGroup) { _, newValue in
                                print("🔍 [ADD_MAPPING] TextField changed to: \(newValue)")
                            }
                    }
                    
                    // Existing groups suggestions
                    if !existingGroups.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Existing Groups")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .onAppear {
                                    print("🔍 [ADD_MAPPING] 📋 Existing groups: \(existingGroups)")
                                    print("🔍 [ADD_MAPPING] 📋 First 2: \(Array(existingGroups.prefix(2)))")
                                    print("🔍 [ADD_MAPPING] 📋 Remaining: \(Array(existingGroups.dropFirst(2)))")
                                }
                            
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
                                            .scaleEffect(selectedGroupAnimation && orderTypeGroup == group ? 1.1 : 1.0)
                                            .animation(.easeInOut(duration: 0.2), value: selectedGroupAnimation)
                                            .onTapGesture {
                                                print("🔍 [ADD_MAPPING] 🔴 FIRST ROW TAP for: \(group)")
                                                print("🔍 [ADD_MAPPING] Current orderTypeGroup before: '\(orderTypeGroup)'")
                                                orderTypeGroup = group
                                                print("🔍 [ADD_MAPPING] Current orderTypeGroup after: '\(orderTypeGroup)'")
                                                
                                                // Force UI update and haptic feedback
                                                DispatchQueue.main.async {
                                                    // Haptic feedback
                                                    let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                                                    impactFeedback.impactOccurred()
                                                    
                                                    // Animation feedback
                                                    withAnimation(.easeInOut(duration: 0.2)) {
                                                        selectedGroupAnimation = true
                                                    }
                                                    
                                                    // Reset animation after delay
                                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                                        selectedGroupAnimation = false
                                                    }
                                                }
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
                                            .scaleEffect(selectedGroupAnimation && orderTypeGroup == group ? 1.1 : 1.0)
                                            .animation(.easeInOut(duration: 0.2), value: selectedGroupAnimation)
                                            .onTapGesture {
                                                print("🔍 [ADD_MAPPING] 🟢 SECOND ROW TAP for: \(group)")
                                                print("🔍 [ADD_MAPPING] Current orderTypeGroup before: '\(orderTypeGroup)'")
                                                orderTypeGroup = group
                                                print("🔍 [ADD_MAPPING] Current orderTypeGroup after: '\(orderTypeGroup)'")
                                                
                                                // Force UI update and haptic feedback
                                                DispatchQueue.main.async {
                                                    // Haptic feedback
                                                    let impactFeedback = UIImpactFeedbackGenerator(style: .light)
                                                    impactFeedback.impactOccurred()
                                                    
                                                    // Animation feedback
                                                    withAnimation(.easeInOut(duration: 0.2)) {
                                                        selectedGroupAnimation = true
                                                    }
                                                    
                                                    // Reset animation after delay
                                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                                        selectedGroupAnimation = false
                                                    }
                                                }
                                            }
                                    }
                                }
                            }
                        }
                    }
                } header: {
                    Text("Group Assignment")
                } footer: {
                    Text("Assign this order type to a group. You can use existing groups or create new ones.")
                        .font(.caption)
                }
                
                // Preview Section
                if !orderTypeName.isEmpty && !orderTypeGroup.isEmpty {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Mapping Preview")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            
                            HStack {
                                Text(orderTypeName)
                                    .font(.subheadline)
                                    .fontWeight(.medium)
                                    .foregroundColor(.primary)
                                
                                Image(systemName: "arrow.right")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                
                                Text(orderTypeGroup)
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                                    .foregroundColor(.blue)
                                
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color(.systemGray6))
                            .cornerRadius(8)
                        }
                    } header: {
                        Text("Preview")
                    }
                }
                
                // Success Message
                if let successMessage = successMessage {
                    Section {
                        HStack {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                                .font(.caption)
                            
                            Text(successMessage)
                                .font(.caption)
                                .foregroundColor(.green)
                        }
                    } header: {
                        Text("Success")
                            .foregroundColor(.green)
                    }
                }
                
                // Validation Errors
                if !validationErrors.isEmpty {
                    Section {
                        ForEach(validationErrors, id: \.self) { error in
                            HStack {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundColor(.red)
                                    .font(.caption)
                                
                                Text(error)
                                    .font(.caption)
                                    .foregroundColor(.red)
                            }
                        }
                    } header: {
                        Text("Validation Errors")
                            .foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("Add Mapping")
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 16) {
                        Button("Done") {
                            dismiss()
                        }
                        .fontWeight(.medium)
                        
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
            .alert("Error", isPresented: .constant(errorMessage != nil)) {
                Button("OK") {
                    errorMessage = nil
                }
            } message: {
                Text(errorMessage ?? "")
            }
            .overlay {
                if isLoading {
                    ProgressView("Saving mapping...")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(.systemBackground).opacity(0.8))
                }
            }
        }
    }
    
    // MARK: - Computed Properties
    
    private var orderTypeName: String {
        return selectedOrderType?.orderTypeName ?? ""
    }
    
    private var orderTypeNum: Int {
        return selectedOrderType?.orderTypeNum ?? 0
    }
    
    private var availableOrderTypes: [OrderType] {
        return orderTypeService.orderTypes.filter { orderType in
            !mappingService.hasMappingForOrderTypeId(orderType.orderTypeNum, configurationId: configuration.id)
        }
    }
    
    private var existingGroups: [String] {
        return mappingService.getUniqueGroups(for: configuration.id)
    }
    
    private var isFormValid: Bool {
        validationErrors.isEmpty &&
        !orderTypeName.isEmpty &&
        !orderTypeGroup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    
    private var validationErrors: [String] {
        var errors: [String] = []
        
        if orderTypeName.isEmpty {
            errors.append("Order type name is required")
        }
        
        if orderTypeGroup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errors.append("Order type group is required")
        }
        
        // Check for duplicate mapping
        if let selectedOrderType = selectedOrderType, mappingService.hasMappingForOrderTypeId(selectedOrderType.orderTypeNum, configurationId: configuration.id) {
            errors.append("A mapping for this order type already exists")
        }
        
        return errors
    }
    
    // MARK: - Methods
    
    private func saveMapping() async {
        guard isFormValid else { return }
        
        isLoading = true
        errorMessage = nil
        
        let userId = authManager.currentUser?.id.uuidString
        let newMapping = OrderTypeMapping(
            configurationId: configuration.id,
            orderTypeNum: orderTypeNum,
            orderTypeName: orderTypeName,
            orderTypeGroup: orderTypeGroup.trimmingCharacters(in: .whitespacesAndNewlines),
            userId: userId
        )
        
        let success = await mappingService.saveMapping(newMapping)
        
        if success {
            // Reset form for next mapping instead of dismissing
            resetForm()
        } else {
            errorMessage = mappingService.errorMessage ?? "Failed to save mapping"
        }
        
        isLoading = false
    }
    
    private func resetForm() {
        selectedOrderType = nil
        orderTypeGroup = ""
        errorMessage = nil
        successMessage = "Mapping saved successfully! You can continue adding more mappings."
        
        // Clear success message after 3 seconds
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            successMessage = nil
        }
    }
}

// MARK: - Preview

