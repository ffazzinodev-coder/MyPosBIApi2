import SwiftUI

struct OrderTypeMappingSuggestionView: View {
    let suggestedMappings: [OrderTypeMapping]
    let onAcceptAll: () -> Void
    let onAcceptSelected: ([OrderTypeMapping]) -> Void
    let onReject: () -> Void
    
    @Environment(\.dismiss) private var dismiss
    @State private var selectedMappings: Set<UUID> = []
    
    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                // Header
                VStack(spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Mapping Suggestions")
                                .font(.title2)
                                .fontWeight(.bold)
                            
                            Text("Found \(suggestedMappings.count) mappings from other configurations with the same organization")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        
                        Spacer()
                    }
                    
                    // Quick stats
                    HStack(spacing: 20) {
                        OrderTypeMappingStatCard(
                            title: "Available",
                            value: "\(suggestedMappings.count)",
                            icon: "lightbulb.fill",
                            color: .blue
                        )
                        
                        OrderTypeMappingStatCard(
                            title: "Selected",
                            value: "\(selectedMappings.count)",
                            icon: "checkmark.circle.fill",
                            color: .green
                        )
                        
                        OrderTypeMappingStatCard(
                            title: "Groups",
                            value: "\(Set(suggestedMappings.map { $0.orderTypeGroup }).count)",
                            icon: "folder.fill",
                            color: .orange
                        )
                    }
                }
                .padding()
                .background(Color(.systemBackground))
                
                // Mappings list
                List {
                    ForEach(suggestedMappings) { mapping in
                        HStack {
                            // Selection checkbox
                            Button(action: {
                                if selectedMappings.contains(mapping.id) {
                                    selectedMappings.remove(mapping.id)
                                } else {
                                    selectedMappings.insert(mapping.id)
                                }
                            }) {
                                Image(systemName: selectedMappings.contains(mapping.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundColor(selectedMappings.contains(mapping.id) ? .blue : .gray)
                                    .font(.title2)
                            }
                            .buttonStyle(PlainButtonStyle())
                            
                            // Mapping preview
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(mapping.orderTypeName)
                                        .font(.headline)
                                        .foregroundColor(.primary)
                                    
                                    Spacer()
                                    
                                    Text("OT\(mapping.orderTypeNum)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 2)
                                        .background(Color(.systemGray6))
                                        .cornerRadius(4)
                                }
                                
                                HStack {
                                    Image(systemName: "arrow.right")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    
                                    Text(mapping.orderTypeGroup)
                                        .font(.subheadline)
                                        .fontWeight(.medium)
                                        .foregroundColor(.blue)
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Reject All") {
                        onReject()
                        dismiss()
                    }
                    .foregroundColor(.red)
                }
                
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 12) {
                        Button("Accept All") {
                            onAcceptAll()
                            dismiss()
                        }
                        .foregroundColor(.blue)
                        .disabled(suggestedMappings.isEmpty)
                        
                        Button("Accept Selected") {
                            let selected = suggestedMappings.filter { selectedMappings.contains($0.id) }
                            onAcceptSelected(selected)
                            dismiss()
                        }
                        .foregroundColor(.green)
                        .disabled(selectedMappings.isEmpty)
                    }
                }
            }
            .onAppear {
                // Auto-select all mappings initially
                selectedMappings = Set(suggestedMappings.map { $0.id })
            }
        }
    }
}

