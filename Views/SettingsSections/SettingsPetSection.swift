import SwiftUI

/// 桌面宠物设置 Section（包含桌宠开关、皮肤切换、自我意识漫步、系统负载感知、操作感知、健康提醒与模拟测试）
struct SettingsPetSection: View {
    @EnvironmentObject var storageManager: StorageManager
    @Binding var isPetEnabled: Bool
    @Binding var selectedPetID: String
    @Binding var availablePets: [PetManifest]
    @Binding var isPetSelfAwarenessEnabled: Bool
    @Binding var isPetSystemAwarenessEnabled: Bool
    @Binding var isPetIntentAwarenessEnabled: Bool
    @Binding var isHealthReminderEnabled: Bool
    @Binding var isAccessibilityGranted: Bool
    @Binding var selectedTab: Int
    var onSave: () -> Void
    var checkAccessibility: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "pawprint.fill")
                    .foregroundColor(.nearPrimary)
                Text("桌面宠物设置")
                    .font(.headline)
            }
            
            VStack(spacing: 0) {
                Toggle(isOn: $isPetEnabled) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("启用桌面宠物")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(.nearPrimary)
                        Text("开启后，Near 宠物将常驻桌面为您提供陪伴。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                }
                .toggleStyle(SwitchToggleStyle(tint: .nearPrimary))
                .padding(.vertical, 16)
                
                Divider()
                
                // 宠物形象选择
                VStack(alignment: .leading, spacing: 10) {
                    Text("宠物形象")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.nearPrimary)
                    
                    if availablePets.isEmpty {
                        Text("未找到可用皮肤。请安装社区宠物到 ~/.codex/pets 后重试。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    } else {
                        // 两列网格
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach(availablePets, id: \.id) { pet in
                                petCell(pet)
                            }
                        }
                    }
                    
                    Text("社区皮肤自动扫描 ~/.codex/pets 与「应用程序支持/Near-Swift/Pets」。")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 16)
                
                Divider()
                
                Toggle(isOn: $isPetSelfAwarenessEnabled) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("自我意识 (随机漫步)")
                            .font(.system(size: 14, weight: .medium))
                        Text("开启后，它会偶尔在桌面自由散步并自言自语。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                }
                .toggleStyle(SwitchToggleStyle(tint: .nearPrimary))
                .padding(.vertical, 16)
                
                Divider()
                
                Toggle(isOn: $isPetSystemAwarenessEnabled) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("系统感知 (负载反馈)")
                            .font(.system(size: 14, weight: .medium))
                        Text("根据 CPU 负载改变光环颜色并给出贴心提醒。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                }
                .toggleStyle(SwitchToggleStyle(tint: .nearPrimary))
                .padding(.vertical, 16)
                
                Divider()
                
                Toggle(isOn: $isPetIntentAwarenessEnabled) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("操作感知 (趣味互动)")
                                .font(.system(size: 14, weight: .medium))
                            Spacer()
                            if isPetIntentAwarenessEnabled {
                                Button(action: {
                                    UserIntentMonitor.shared.openLogFolder()
                                }) {
                                    Label("查看日志", systemImage: "folder")
                                        .font(.system(size: 11))
                                        .foregroundColor(.nearPrimary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        Text("感知应用切换与操作频率，开启拟人化调侃互动。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                }
                .toggleStyle(SwitchToggleStyle(tint: .nearPrimary))
                .padding(.vertical, 16)
                
                if isPetIntentAwarenessEnabled && !isAccessibilityGranted {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                            Text("需要辅助功能权限")
                                .font(.system(size: 11, weight: .bold))
                        }
                        
                        Text("这项需要「辅助功能」授权。到 设置 › 通用 › 权限 里授权后即可生效。")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)

                        Button(action: {
                            // 统一到权限页：授权逻辑只在那里有一份，这里不重复实现
                            UserIntentMonitor.shared.requestAccessibility()
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                selectedTab = 0
                            }
                        }) {
                            Text("去授权")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundColor(.nearPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.nearPrimary.opacity(0.1))
                                .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                    .background(Color.orange.opacity(0.05))
                    .cornerRadius(8)
                    .padding(.bottom, 16)
                }
                
                Divider()
                
                // 健康提醒设置
                Toggle(isOn: $isHealthReminderEnabled) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("健康助手 (饮水/站立)")
                            .font(.system(size: 14, weight: .medium))
                        Text("每隔一小时提醒您喝水或站立，并在 17:30 提供今日健康总结。")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                }
                .toggleStyle(SwitchToggleStyle(tint: .nearPrimary))
                .padding(.vertical, 16)
                
                if isHealthReminderEnabled {
                    HStack(spacing: 12) {
                        Button(action: { PetManager.shared.triggerTestReminder(type: "water") }) {
                            Label("测试喝水提醒", systemImage: "drop.fill")
                                .font(.system(size: 10))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.blue.opacity(0.1))
                                .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.blue)
                        
                        Button(action: { PetManager.shared.triggerTestReminder(type: "stand") }) {
                            Label("测试站立提醒", systemImage: "figure.stand")
                                .font(.system(size: 10))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.green.opacity(0.1))
                                .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.green)
                        
                        Button(action: { PowerStateManager.shared.simulateIdle(duration: 180.0) }) {
                            Label("模拟闲置状态 (3分钟)", systemImage: "moon.stars.fill")
                                .font(.system(size: 10))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.purple.opacity(0.1))
                                .cornerRadius(6)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.purple)
                        
                        Spacer()
                    }
                    .padding(.bottom, 12)
                    .padding(.leading, 4)
                }
            }
            .padding(.horizontal, 16)
            .background(Color.white)
            .cornerRadius(12)
            .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
            
            Button(action: onSave) {
                Text("保存桌宠设置")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity).frame(height: 40)
                    .background(Color.nearPrimary).cornerRadius(10)
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
        }
        .onAppear {
            checkAccessibility()
        }
    }
    
    // MARK: - 宠物形象单元格
    private func petCell(_ pet: PetManifest) -> some View {
        let isSelected = selectedPetID == pet.id
        return Button(action: {
            selectedPetID = pet.id
            PetManager.shared.model.petSkinID = pet.id
            PetManager.shared.setSkin(id: pet.id)
        }) {
            HStack(spacing: 8) {
                Image(systemName: "square.grid.3x3.fill")
                    .font(.system(size: 12))
                Text(pet.displayName)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                }
            }
            .foregroundColor(isSelected ? .white : .nearTextPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.nearPrimary : Color(hex: "#F1F5F9"))
            )
        }
        .buttonStyle(.plain)
    }
}
