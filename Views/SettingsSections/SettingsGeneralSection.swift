import SwiftUI

/// 通用设置 Section（包含权限检测、运行位置警告、应用信息、功能开关、文书阁存储清理）
struct SettingsGeneralSection: View {
    @ObservedObject private var clotheslineManager = ClotheslineManager.shared
    @Binding var isWindmillEnabled: Bool
    @Binding var isDueScreenEnabled: Bool
    @Binding var isShakeToSummonShelfEnabled: Bool
    @Binding var isAccessibilityGranted: Bool
    @Binding var pendingDestructiveAction: DestructiveAction?
    @Binding var isDebugMode: Bool
    @Binding var devClickCount: Int
    @Binding var selectedTab: Int
    var onSave: () -> Void
    var checkAccessibility: () -> Void
    
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // 权限（置顶）：功能不动时，用户第一眼该看到的地方
            permissionSection

            // 从 DMG / 下载目录里跑：先提醒，免得后面一堆玄学问题
            transientLocationWarning

            // General Info
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image(systemName: "app.badge.fill")
                        .foregroundColor(.nearPrimary)
                    Text("应用信息")
                        .font(.headline)
                }
                
                VStack(spacing: 12) {
                    HStack {
                        Text("版本")
                        Spacer()
                        Text("v1.5.1")
                            .foregroundColor(.nearTextSecondary)
                    }
                    Divider()
                    HStack {
                        Text("开发者")
                        Spacer()
                        Text("sapling")
                            .foregroundColor(.nearTextSecondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        devClickCount += 1
                        if devClickCount >= 10 {
                            isDebugMode.toggle()
                            devClickCount = 0
                            // Reset tab if hiding logs
                            if !isDebugMode && selectedTab == 3 {
                                selectedTab = 0
                            }
                        }
                    }
                }
                .padding(16)
                .background(Color.white)
                .cornerRadius(12)
                .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
                
                // Function Settings
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Image(systemName: "gearshape.2.fill")
                            .foregroundColor(.nearPrimary)
                        Text("功能设置")
                            .font(.headline)
                    }
                    
                    VStack(spacing: 0) {
                        Toggle(isOn: $isWindmillEnabled) {
                            HStack {
                                Image(systemName: "fan.fill")
                                    .foregroundColor(.nearTextSecondary)
                                VStack(alignment: .leading) {
                                    Text("状态栏风车转动")
                                        .font(.system(size: 14, weight: .medium))
                                    Text("关闭后风车将停止转动以极致节省资源")
                                        .font(.system(size: 11))
                                        .foregroundColor(.nearTextSecondary)
                                }
                            }
                        }
                        .toggleStyle(SwitchToggleStyle(tint: .nearPrimary))
                        .padding(.vertical, 12)

                        Divider()

                        Toggle(isOn: $isDueScreenEnabled) {
                            HStack {
                                Image(systemName: "rectangle.inset.filled.and.person.filled")
                                    .foregroundColor(.nearTextSecondary)
                                VStack(alignment: .leading) {
                                    Text("到点全屏提醒")
                                        .font(.system(size: 14, weight: .medium))
                                    Text("倒计时到点时盖住整个屏幕，按 Esc 退出；错过的那几条不会弹")
                                        .font(.system(size: 11))
                                        .foregroundColor(.nearTextSecondary)
                                }
                            }
                        }
                        .toggleStyle(SwitchToggleStyle(tint: .nearPrimary))
                        .padding(.vertical, 12)
                        
                        Divider()

                        Toggle(isOn: $isShakeToSummonShelfEnabled) {
                            HStack {
                                Image(systemName: "hand.draw.fill")
                                    .foregroundColor(.nearTextSecondary)
                                VStack(alignment: .leading) {
                                    Text("拖拽摇晃鼠标唤出百宝托盘")
                                        .font(.system(size: 14, weight: .medium))
                                    Text("按住文件拖拽时快速左右摇晃鼠标，直接在光标旁展开中转托盘（仿 Dropover 体验）")
                                        .font(.system(size: 11))
                                        .foregroundColor(.nearTextSecondary)
                                }
                            }
                        }
                        .toggleStyle(SwitchToggleStyle(tint: .nearPrimary))
                        .padding(.vertical, 12)
                        
                        Button(action: onSave) {
                            HStack {
                                Spacer()
                                Text("保存通用设置")
                                    .font(.system(size: 14, weight: .bold))
                                Spacer()
                            }
                            .padding(.vertical, 10)
                            .background(Color.nearPrimary)
                            .foregroundColor(.white)
                            .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 16)
                    }
                }
                .padding(16)
                .background(Color.white)
                .cornerRadius(12)
                .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
                
                // 随行文书阁（剪贴板 & 中转站）存储与设置
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Image(systemName: "tray.full.fill")
                            .foregroundColor(.nearPrimary)
                        Text("随行文书阁设置 (剪贴板 & 中转站)")
                            .font(.headline)
                    }
                    
                    VStack(spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("缓存与存储说明")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.nearTextPrimary)
                                Text("暂存文件仅引用原文件路径，不产生任何额外硬盘复制占用；仅剪贴板中的截图产生极小缩略图缓存。")
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                                    .lineSpacing(2)
                            }
                            Spacer()
                        }
                        
                        Divider()
                        
                        HStack {
                            Text("剪贴板缩略图占用")
                                .font(.system(size: 13))
                            Spacer()
                            Text(ClipboardManager.shared.getCacheSizeString())
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundColor(.nearPrimary)
                        }
                        
                        HStack {
                            Text("当前文书数量")
                                .font(.system(size: 13))
                            Spacer()
                            Text("剪贴 \(ClipboardManager.shared.history.count) 条 · 中转 \(DropStationManager.shared.items.count) 件")
                                .font(.system(size: 12))
                                .foregroundColor(.secondary)
                        }
                        
                        Divider()
                        
                        HStack(spacing: 12) {
                            Button(action: {
                                pendingDestructiveAction = .clearClipboard
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "trash")
                                    Text("清理未置顶剪贴")
                                }
                                .font(.system(size: 12))
                                .foregroundColor(.nearTextPrimary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color(hex: "#F1F5F9"))
                                .cornerRadius(6)
                            }
                            .buttonStyle(.plain)
                            
                            Button(action: {
                                pendingDestructiveAction = .clearDropStation
                            }) {
                                HStack(spacing: 4) {
                                    Image(systemName: "trash")
                                    Text("清空中转站")
                                }
                                .font(.system(size: 12))
                                .foregroundColor(.nearHoverRed)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.red.opacity(0.08))
                                .cornerRadius(6)
                            }
                            .buttonStyle(.plain)
                            
                            Spacer()
                        }
                    }
                }
                .padding(16)
                .background(Color.white)
                .cornerRadius(12)
                .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)

                // 顶栏晾衣绳触发设置（支持 Mac 触发角模式）
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Image(systemName: "hanger")
                            .foregroundColor(.nearPrimary)
                        Text("顶栏晾衣绳触发设置")
                            .font(.headline)
                        Spacer()
                        Text("快捷键 ⌥L")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(hex: "#F1F5F9"))
                            .cornerRadius(4)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("触发位置（类 Mac 触发角，告别误触）")
                            .font(.system(size: 13, weight: .medium))

                        ForEach(ClotheslineTriggerArea.allCases) { area in
                            Button(action: {
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                    clotheslineManager.triggerArea = area
                                }
                            }) {
                                HStack(spacing: 8) {
                                    Image(systemName: clotheslineManager.triggerArea == area ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(clotheslineManager.triggerArea == area ? .nearPrimary : .secondary.opacity(0.4))
                                        .font(.system(size: 13))

                                    Image(systemName: area.icon)
                                        .foregroundColor(clotheslineManager.triggerArea == area ? .nearPrimary : .secondary)
                                        .font(.system(size: 12))
                                        .frame(width: 16)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(area.title)
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundColor(.nearTextPrimary)
                                        Text(area.hint)
                                            .font(.system(size: 10))
                                            .foregroundColor(.nearTextSecondary)
                                            .lineLimit(1)
                                    }

                                    Spacer()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(clotheslineManager.triggerArea == area ? Color.nearPrimary.opacity(0.08) : Color(hex: "#F8FAFC"))
                                .cornerRadius(8)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .stroke(clotheslineManager.triggerArea == area ? Color.nearPrimary.opacity(0.3) : Color.clear, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
                .background(Color.white)
                .cornerRadius(12)
                .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
            }
            
            // Other settings could go here
            VStack(alignment: .leading, spacing: 12) {
                Text("其他说明")
                    .font(.headline)
                Text("Near 是一款致力于通过极简设计提供倒计时与生活资讯的智能桌面助理。")
                    .font(.system(size: 13))
                    .foregroundColor(.nearTextSecondary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.4))
                    .cornerRadius(12)
            }
        }
    }
    
    // MARK: - 权限
    private var permissionSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "lock.shield.fill")
                    .foregroundColor(.nearPrimary)
                Text("权限")
                    .font(.headline)
                Spacer()
                if !isAccessibilityGranted {
                    Text("\(Permissions.Kind.allCases.filter { !$0.isGranted }.count) 项待授权")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.orange.opacity(0.15))
                        .foregroundColor(.orange)
                        .cornerRadius(8)
                }
            }

            ForEach(Permissions.Kind.allCases) { kind in
                HStack(spacing: 10) {
                    Image(systemName: kind.symbol)
                        .font(.system(size: 15))
                        .foregroundColor(kind.isGranted ? .green : .nearPrimary)
                        .frame(width: 22)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title)
                            .font(.system(size: 14, weight: .medium))
                        Text(kind.detail)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 6)

                    if !kind.isGranted {
                        Button("去授权") {
                            Permissions.requestAccessibility()
                            kind.openSettings()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.nearPrimary)
                        .cornerRadius(7)
                    }

                    Image(systemName: kind.isGranted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(kind.isGranted ? Color.green : Color.orange)
                        .help(kind.isGranted ? "已授权" : "未授权")
                }
                .padding(.vertical, 2)
            }

            HStack {
                Text("授权后若仍不生效，点这里重新检测。")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                Spacer()
                Button("重新检测") {
                    let granted = Permissions.isAccessibilityTrusted
                    if granted != isAccessibilityGranted {
                        isAccessibilityGranted = granted
                    }
                    UserIntentMonitor.shared.checkAccessibility()
                }
                .buttonStyle(.plain)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.nearPrimary)
            }
        }
        .padding(16)
        .background(Color.white)
        .cornerRadius(12)
        .shadow(color: Color.black.opacity(0.05), radius: 5, x: 0, y: 2)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            checkAccessibility()
        }
    }

    // MARK: - 临时位置运行警告
    @ViewBuilder
    private var transientLocationWarning: some View {
        if AppLocation.isTransient {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                    .font(.system(size: 14))

                VStack(alignment: .leading, spacing: 3) {
                    Text("正在从临时位置运行")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.nearTextPrimary)
                    Text("请先把 Near 拖进「应用程序」文件夹再打开，否则开机自启、权限授权、应用内更新都可能失效。")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(AppLocation.current)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundColor(.secondary.opacity(0.7))
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.orange.opacity(0.08))
            .cornerRadius(10)
        }
    }
}
