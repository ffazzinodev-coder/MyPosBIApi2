import SwiftUI
import Supabase

struct OrderTypeMappingView: View {
    let configuration: BIAPIConfiguration
    let orderTypeService: OrderTypeService
    @ObservedObject var mappingService: OrderTypeMappingService
    let authManager: AuthManager
    
    @Environment(\.dismiss) private var dismiss
    
    @State private var showingAddMapping = false
    @State private var showingEditMapping = false
    @State private var showingDeleteAlert = false
    @State private var mappingToDelete: OrderTypeMapping?
    @State private var mappingToEdit: OrderTypeMapping?
    @State private var isLoading = false
    @State private var showingSuggestionSheet = false
    @State private var suggestedMappings: [OrderTypeMapping] = []
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // Header with statistics
                VStack(spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Order Type Mappings")
                                .font(.title2)
                                .fontWeight(.bold)
                            
                            Text(configuration.configurationName)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        
                        Spacer()
                        
                        VStack(alignment: .trailing, spacing: 4) {
                            Text("\(currentConfigurationMappings.count)")
                                .font(.title2)
                                .fontWeight(.bold)
                                .foregroundColor(.blue)
                            
                            Text("Mappings")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    
                    // Quick stats
                    HStack(spacing: 20) {
                        OrderTypeMappingStatCard(
                            title: "Groups",
                            value: "\(Set(currentConfigurationMappings.map { $0.orderTypeGroup }).count)",
                            icon: "folder.fill",
                            color: .green
                        )
                        
                        OrderTypeMappingStatCard(
                            title: "Available",
                            value: "\(orderTypeService.orderTypes.count)",
                            icon: "list.bullet",
                            color: .orange
                        )
                        
                        OrderTypeMappingStatCard(
                            title: "Unmapped",
                            value: "\(unmappedOrderTypes.count)",
                            icon: "questionmark.circle",
                            color: .red
                        )
                    }
                }
                .padding()
                .background(Color(.systemBackground))
                
                // Main content
                if mappingService.isLoading && currentConfigurationMappings.isEmpty {
                    VStack(spacing: 16) {
                        ProgressView()
                            .scaleEffect(1.2)
                        
                        Text("Loading mappings...")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if currentConfigurationMappings.isEmpty {
                    OrderTypeMappingEmptyStateView(
                        icon: "arrow.triangle.2.circlepath",
                        title: "No Mappings Yet",
                        subtitle: "Create your first order type mapping to get started",
                        actionTitle: "Add Mapping",
                        action: { showingAddMapping = true }
                    )
                } else {
                    // Mappings list with drag & drop
                    List {
                        ForEach(currentConfigurationMappings) { mapping in
                            OrderTypeMappingRowView(
                                mapping: mapping,
                                onEdit: {
                                    print("🔍 [ORDER_TYPE_MAPPING] Edit button pressed for: \(mapping.orderTypeName)")
                                    mappingToEdit = mapping
                                    showingEditMapping = true
                                },
                                onDelete: {
                                    print("🔍 [ORDER_TYPE_MAPPING] Delete button pressed for: \(mapping.orderTypeName)")
                                    mappingToDelete = mapping
                                    showingDeleteAlert = true
                                }
                            )
                        }
                        .onMove(perform: moveMappings)
                        .onDelete(perform: deleteMappings)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") {
                        dismiss()
                    }
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: {
                        showingAddMapping = true
                    }) {
                        Image(systemName: "plus")
                    }
                    .disabled(mappingService.isLoading)
                }
            }
            .sheet(isPresented: $showingAddMapping, onDismiss: {
                Task {
                    await loadData()
                }
            }) {
                AddMappingView(
                    configuration: configuration,
                    orderTypeService: orderTypeService,
                    mappingService: mappingService,
                    authManager: authManager
                )
            }
            .sheet(isPresented: $showingEditMapping, onDismiss: {
                Task {
                    await loadData()
                }
            }) {
                if let mappingToEdit = mappingToEdit {
                    EditMappingView(
                        mapping: mappingToEdit,
                        configuration: configuration,
                        mappingService: mappingService,
                        authManager: authManager
                    )
                }
            }
            .sheet(isPresented: $showingSuggestionSheet) {
                OrderTypeMappingSuggestionView(
                    suggestedMappings: suggestedMappings,
                    onAcceptAll: {
                        Task {
                            await acceptAllSuggestions()
                        }
                    },
                    onAcceptSelected: { selectedMappings in
                        Task {
                            await acceptSelectedSuggestions(selectedMappings)
                        }
                    },
                    onReject: {
                        // User rejected suggestions, do nothing
                    }
                )
            }
            .alert("Delete Mapping", isPresented: $showingDeleteAlert) {
                Button("Delete", role: .destructive) {
                    if let mapping = mappingToDelete {
                        Task {
                            await deleteMapping(mapping)
                        }
                    }
                }
                Button("Cancel", role: .cancel) { }
            } message: {
                Text("Are you sure you want to delete this mapping? This action cannot be undone.")
            }
            .onAppear {
                print("🔄 [ORDER_TYPE_MAPPING] View appeared, calling loadData...")
                Task {
                    await loadData()
                }
            }
            .refreshable {
                await loadData()
            }
        }
    }
    
    // MARK: - Computed Properties
    
    private var currentConfigurationMappings: [OrderTypeMapping] {
        return mappingService.mappings.filter { $0.configurationId == configuration.id }
    }
    
    private var unmappedOrderTypes: [OrderType] {
        return orderTypeService.orderTypes.filter { orderType in
            !mappingService.hasMappingForOrderTypeId(orderType.orderTypeNum, configurationId: configuration.id)
        }
    }
    
    // MARK: - Methods
    
    private func loadData() async {
        print("🔄 [ORDER_TYPE_MAPPING] Loading data for configuration: \(configuration.id.uuidString)")
        print("🔄 [ORDER_TYPE_MAPPING] Current mappings count: \(mappingService.mappings.count)")
        
        // Only clear mappings if we're switching configurations
        // Don't clear on initial load to avoid empty state flash
        if !mappingService.mappings.isEmpty {
            let firstMapping = mappingService.mappings.first
            print("🔄 [ORDER_TYPE_MAPPING] First mapping config ID: \(firstMapping?.configurationId.uuidString ?? "nil")")
            print("🔄 [ORDER_TYPE_MAPPING] Current config ID: \(configuration.id.uuidString)")
            
            if firstMapping?.configurationId != configuration.id {
                print("🔄 [ORDER_TYPE_MAPPING] Switching configurations, clearing mappings")
                mappingService.clearMappings()
            } else {
                print("🔄 [ORDER_TYPE_MAPPING] Same configuration, keeping existing mappings")
            }
        } else {
            print("🔄 [ORDER_TYPE_MAPPING] No existing mappings, loading fresh")
        }
        
        print("🔄 [ORDER_TYPE_MAPPING] About to call loadMappings...")
        await mappingService.loadMappings(for: configuration.id)
        print("✅ [ORDER_TYPE_MAPPING] Data loading completed")
        print("✅ [ORDER_TYPE_MAPPING] Final mappings count: \(mappingService.mappings.count)")
        print("✅ [ORDER_TYPE_MAPPING] Current configuration mappings: \(currentConfigurationMappings.count)")
        
        // Check for suggestions only if current configuration has no mappings
        if currentConfigurationMappings.isEmpty {
            await checkForSuggestions()
        }
        
        print("🔄 [ORDER_TYPE_MAPPING] Load data completed")
    }
    
    private func deleteMapping(_ mapping: OrderTypeMapping) async {
        let _ = await mappingService.deleteMapping(mapping)
    }
    
    private func checkForSuggestions() async {
        print("🔍 [ORDER_TYPE_MAPPING] Checking for mapping suggestions...")
        
        let suggestions = await mappingService.findMappingsForOrgIdentifier(
            configuration.orgIdentifier,
            excludeConfigurationId: configuration.id
        )
        
        if !suggestions.isEmpty {
            print("✅ [ORDER_TYPE_MAPPING] Found \(suggestions.count) suggestions")
            suggestedMappings = suggestions
            showingSuggestionSheet = true
        } else {
            print("ℹ️ [ORDER_TYPE_MAPPING] No suggestions found")
        }
    }
    
    private func acceptAllSuggestions() async {
        print("✅ [ORDER_TYPE_MAPPING] Accepting all suggestions")
        let success = await mappingService.copyMappings(
            suggestedMappings,
            toConfigurationId: configuration.id
        )
        
        if success {
            print("✅ [ORDER_TYPE_MAPPING] Successfully copied all suggestions")
            await loadData()
            showingSuggestionSheet = false
        } else {
            print("❌ [ORDER_TYPE_MAPPING] Failed to copy suggestions")
        }
    }
    
    private func acceptSelectedSuggestions(_ selectedMappings: [OrderTypeMapping]) async {
        print("✅ [ORDER_TYPE_MAPPING] Accepting \(selectedMappings.count) selected suggestions")
        let success = await mappingService.copyMappings(
            selectedMappings,
            toConfigurationId: configuration.id
        )
        
        if success {
            print("✅ [ORDER_TYPE_MAPPING] Successfully copied selected suggestions")
            await loadData()
            showingSuggestionSheet = false
        } else {
            print("❌ [ORDER_TYPE_MAPPING] Failed to copy selected suggestions")
        }
    }
    
    private func moveMappings(from source: IndexSet, to destination: Int) {
        // TODO: Implement drag & drop reordering
    }
    
    private func deleteMappings(offsets: IndexSet) {
        // TODO: Implement bulk delete
    }
}

