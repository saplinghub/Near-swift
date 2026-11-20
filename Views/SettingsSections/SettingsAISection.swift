import SwiftUI

/// AI 配置管理 Section（包含配置列表、添加、编辑、删除与当前激活配置切换）
struct SettingsAISection: View {
    @EnvironmentObject var storageManager: StorageManager
    @Binding var showConfigSheet: Bool
    @Binding var editingConfig: AIConfig?
    @Binding var showingDeleteAIAlert: Bool
    @Binding var configToDelete: AIConfig?
    var onSwitchConfig: (AIConfig) -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "brain.head.profile")
                    .foregroundColor(.nearPrimary)
                Text("AI 平台管理")
                    .font(.headline)
                    .foregroundColor(.nearTextPrimary)
                
                Spacer()
                
                Button(action: {
                    editingConfig = AIConfig(name: "新配置", format: .openAI, baseURL: "", apiKey: "", model: "")
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                        showConfigSheet = true
                    }
                }) {
                    Label("添加", systemImage: "plus.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.nearPrimary)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 12)
                        .background(Color.nearPrimary.opacity(0.1))
                        .cornerRadius(20)
                }
                .buttonStyle(.plain)
            }
            
            VStack(spacing: 8) {
                ForEach(storageManager.aiStorage.configs) { config in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(config.name)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(storageManager.aiStorage.activeID == config.id ? .nearPrimary : .nearTextPrimary)
                            Text("\(config.format.rawValue) · \(config.model)")
                                .font(.system(size: 11))
                                .foregroundColor(.nearTextSecondary)
                        }
                        
                        Spacer()
                        
                        if storageManager.aiStorage.activeID == config.id {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.nearPrimary)
                                .font(.system(size: 16))
                        }
                        
                        Button(action: {
                            editingConfig = config
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                                showConfigSheet = true
                            }
                        }) {
                            Image(systemName: "pencil.circle")
                                .foregroundColor(.secondary)
                                .font(.system(size: 18))
                        }
                        .buttonStyle(.plain)
                        .padding(.leading, 8)
                        
                        if storageManager.aiStorage.configs.count > 1 {
                            Button(action: {
                                configToDelete = config
                                showingDeleteAIAlert = true
                            }) {
                                Image(systemName: "trash")
                                    .foregroundColor(.red.opacity(0.6))
                                    .font(.system(size: 14))
                            }
                            .buttonStyle(.plain)
                            .padding(.leading, 8)
                        }
                    }
                    .padding(12)
                    .background(storageManager.aiStorage.activeID == config.id ? Color.nearPrimary.opacity(0.05) : Color(hex: "#F8FAFC"))
                    .cornerRadius(12)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(storageManager.aiStorage.activeID == config.id ? Color.nearPrimary.opacity(0.2) : Color.clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if storageManager.aiStorage.activeID != config.id {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                                storageManager.aiStorage.activeID = config.id
                                storageManager.saveAIStorage()
                            }
                            onSwitchConfig(config)
                        }
                    }
                }
            }
            .padding(16)
            .background(Color.white)
            .cornerRadius(12)
            .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
        }
    }
}
