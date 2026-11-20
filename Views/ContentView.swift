import SwiftUI

struct ContentView: View {
    @EnvironmentObject var countdownManager: CountdownManager
    // Add environment objects for others if needed directly, but usually they cascade
    @EnvironmentObject var aiService: AIService
    @EnvironmentObject var storageManager: StorageManager
    @EnvironmentObject var systemMonitor: SystemMonitor
    @EnvironmentObject var weatherService: WeatherService
    
    @State private var showingAddView = false
    @State private var showingSettingsView = false
    @State private var editingCountdown: CountdownEvent? = nil
    @State private var selectedTopTab = 0 // "In Progress" vs "Completed"
    @State private var selectedBottomTab = 0 // "Events", "Calendar", etc.
    
    // Deletion states
    @State private var showingDeleteEventAlert = false
    @State private var eventToDelete: CountdownEvent? = nil
    @State private var draggedCountdown: CountdownEvent? = nil
    @State private var selectedCountdownID: UUID? = nil

    var body: some View {
        ZStack {
            // Main Content Layer
                // Content Area with Tab Switching
                ZStack {
                    if selectedBottomTab == 0 {
                        // Tab 0: Events (Original Home)
                        VStack(spacing: 0) {
                            // Header linked to our state (Top Tabs)
                            HeaderView(showingSettingsSheet: $showingSettingsView, selectedTab: $selectedTopTab)
                            
                            // Content
                            Group {
                                if selectedTopTab == 0 {
                                    activeCountdownsView
                                } else {
                                    completedCountdownsView
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        }
                        .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.98)), removal: .opacity))
                    } else if selectedBottomTab == 1 {
                         // Tab 1: Intelligent Calendar
                         VStack(spacing: 0) {
                             PageHeader(title: "日历", showingSettingsSheet: $showingSettingsView)
                             CalendarView()
                         }
                         .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.98)), removal: .opacity))
                    } else if selectedBottomTab == 2 {
                         // Tab 2: System View
                         VStack(spacing: 0) {
                             PageHeader(title: "系统", showingSettingsSheet: $showingSettingsView)
                             SystemView()
                         }
                         .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.98)), removal: .opacity))
                    } else if selectedBottomTab == 3 {
                         // Tab 3: Mine/Settings Placeholder
                         VStack(spacing: 0) {
                             PageHeader(title: "我的", showingSettingsSheet: $showingSettingsView)

                             VStack(spacing: 16) {
                                 Image(systemName: "person.crop.circle")
                                    .font(.system(size: 50))
                                    .foregroundColor(.nearPrimary.opacity(0.3))
                                 Text("个人中心")
                                    .foregroundColor(.secondary)

                                 // 便签（NoteFeature.isEnabled 关着时不显示）
                                 if NoteFeature.isEnabled {
                                 Button {
                                     StatusBarManager.shared?.showNotes()
                                 } label: {
                                     HStack(spacing: 8) {
                                         Image(systemName: "note.text")
                                         Text("便签")
                                         Spacer()
                                         Image(systemName: "chevron.right")
                                             .font(.system(size: 11))
                                             .foregroundColor(.nearTextSecondary)
                                     }
                                     .font(.system(size: 14, weight: .medium))
                                     .foregroundColor(.nearTextPrimary)
                                     .padding(.horizontal, 16)
                                     .frame(width: 220, height: 44)
                                     .background(Color.white)
                                     .cornerRadius(12)
                                     .shadow(color: .black.opacity(0.05), radius: 4, y: 2)
                                 }
                                 .buttonStyle(.plain)
                                 }

                                 Button("打开设置") {
                                     withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
                                         showingSettingsView = true
                                     }
                                 }
                             }
                             .frame(maxWidth: .infinity, maxHeight: .infinity)
                         }
                         .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.98)), removal: .opacity))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            .blur(radius: (showingAddView || showingSettingsView) ? 10 : 0) // Blur effect when overlay is active
            .disabled(showingAddView || showingSettingsView)
            
            // FAB (Floating Action Button) - Only show on Tab 0 (Home) when no overlay
            if selectedBottomTab == 0 && !showingAddView && !showingSettingsView {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        CollapsibleFab(action: {
                            withAnimation(.spring()) {
                                editingCountdown = nil
                                showingAddView = true
                            }
                        })
                        .padding(.trailing, 20)
                        .padding(.bottom, 60) // Raised above bottom bar
                    }
                }
                .zIndex(2) // Above bottom bar
                .transition(.scale)
            }
            
            // Bottom Tab Bar - Always visible unless overlay
            if !showingAddView && !showingSettingsView {
                VStack {
                    Spacer()
                    BottomTabBar(selectedTab: $selectedBottomTab)
                }
                .transition(.move(edge: .bottom))
                .zIndex(1) // Above content, below FAB? Actually FAB should generally be above. 
                // Z-Index: Content=0, BottomBar=1, FAB= (VStack above is implicit), Overlay=2/3
            }
            
            // Overlays
            if showingAddView {
                // Dimming background
                Color.black.opacity(0.2)
                    .edgesIgnoringSafeArea(.all)
                    .onTapGesture {
                        withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) { 
                            showingAddView = false
                            editingCountdown = nil
                        }
                    }
                
                AddCountdownView(isPresented: $showingAddView, editingEvent: editingCountdown)
                    .cornerRadius(16) // Match window corner
                    .transition(.asymmetric(
                        insertion: .move(edge: .bottom).combined(with: .opacity),
                        removal: .move(edge: .bottom).combined(with: .opacity)
                    ))
                    .zIndex(2)
            }
            
            if showingSettingsView {
                Color.black.opacity(0.2)
                    .edgesIgnoringSafeArea(.all)
                    .onTapGesture {
                        withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) { showingSettingsView = false }
                    }
                
                 SettingsView(isPresented: $showingSettingsView)
                      .frame(maxWidth: .infinity, maxHeight: .infinity)
                      .background(Color.nearBackgroundEnd)
                      .cornerRadius(16)
                      .transition(.asymmetric(
                          insertion: .move(edge: .bottom).combined(with: .opacity),
                          removal: .move(edge: .bottom).combined(with: .opacity)
                      ))
                      .zIndex(3)
             }
             
             // Custom Delete Confirmation Overlay
             if showingDeleteEventAlert, let event = eventToDelete {
                 NearConfirmDialog(
                     title: "确定要删除“\(event.name)”吗？",
                     message: "删除后将无法恢复。",
                     confirmTitle: "删除",
                     cancelTitle: "取消",
                     onConfirm: {
                         withAnimation {
                             countdownManager.deleteCountdown(event.id)
                             showingDeleteEventAlert = false
                             eventToDelete = nil
                         }
                     },
                     onCancel: {
                         withAnimation {
                             showingDeleteEventAlert = false
                             eventToDelete = nil
                         }
                     }
                 )
                 .zIndex(400)
             }
             
             // 快捷键监听（在主页面无弹窗时生效）
             if selectedBottomTab == 0 && !showingAddView && !showingSettingsView && !showingDeleteEventAlert {
                 keyboardShortcutHandlers
             }
         }
        .frame(width: 372, height: 600)
        .background(
             ZStack {
                LinearGradient(
                    gradient: Gradient(colors: [
                        Color.nearBackgroundStart,
                        Color.nearBackgroundEnd
                    ]),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
             }
        )
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(
                    LinearGradient(
                        gradient: Gradient(colors: [
                            Color.white.opacity(0.8),
                            Color.white.opacity(0.2)
                        ]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
    }

    private var activeCountdownsView: some View {
        ScrollView(showsIndicators: false) { // No scrollbar
            VStack(spacing: 16) {
                // List Header: Pinned status + Sort Action
                HStack {
                    if let _ = countdownManager.pinnedCountdown {
                        HStack(spacing: 4) {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 10))
                                .foregroundColor(.nearPrimary)
                            Text("置顶")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.nearSecondary)
                        }
                    }
                    
                    Spacer()
                    
                    // Sort Button
                    Button(action: {
                        withAnimation(.spring()) {
                            countdownManager.toggleSortMode()
                        }
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 10))
                                .foregroundColor(.nearPrimary)
                            Text("排序")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(.nearSecondary)
                        }
                    }
                    .buttonStyle(PlainButtonStyle())
                    .help(sortHint)
                }
                .padding(.horizontal, 4)
                .padding(.bottom, 4)

                if let pinned = countdownManager.pinnedCountdown {
                    CountdownCardView(
                        countdown: pinned,
                        isSelected: selectedCountdownID == pinned.id,
                        onSelect: {
                            selectedCountdownID = pinned.id
                        },
                        onEdit: {
                            editingCountdown = pinned
                            withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
                                showingAddView = true
                            }
                        },
                        onDelete: {
                            eventToDelete = pinned
                            showingDeleteEventAlert = true
                        }
                    )
                    .padding(.bottom, 12)
                }

                if countdownManager.activeCountdowns.isEmpty && countdownManager.pinnedCountdown == nil {
                    EmptyStateView(title: "暂无倒计时", subtitle: "点击右下角 + 添加")
                        .padding(.top, 100)
                } else if !countdownManager.activeCountdowns.isEmpty {
                    ForEach(countdownManager.activeCountdowns) { countdown in
                        CountdownCardView(
                            countdown: countdown,
                            isSelected: selectedCountdownID == countdown.id,
                            onSelect: {
                                selectedCountdownID = countdown.id
                            },
                            onEdit: {
                                editingCountdown = countdown
                                withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
                                    showingAddView = true
                                }
                            },
                            onDelete: {
                                eventToDelete = countdown
                                showingDeleteEventAlert = true
                            }
                        )
                            .opacity(draggedCountdown?.id == countdown.id ? 0.35 : 1.0)
                            .onDrag {
                                self.draggedCountdown = countdown
                                let idString = countdown.uuidString
                                return NSItemProvider(object: idString as NSString)
                            }
                            .onDrop(of: [.plainText, .text], delegate: DragDropDelegate(destination: countdown, countdownManager: countdownManager, draggedEvent: $draggedCountdown))
                    }
                }
                
                // Drop zone at bottom for appending
                if !countdownManager.activeCountdowns.isEmpty {
                    Color.clear
                        .frame(height: 50)
                        .contentShape(Rectangle())
                        .onDrop(of: [.plainText, .text], delegate: DragDropDelegate(destination: nil, countdownManager: countdownManager, draggedEvent: $draggedCountdown))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40) // Adjusted for minimal bar
            .padding(.top, 8)
        }
    }

    private var completedCountdownsView: some View {
        ScrollView(showsIndicators: false) { // No scrollbar
            VStack(spacing: 16) {
                if countdownManager.completedCountdowns.isEmpty {
                    EmptyStateView(title: "暂无已结束的倒计时", subtitle: "完成的倒计时会显示在这里")
                        .padding(.top, 100)
                } else {
                    ForEach(countdownManager.completedCountdowns) { countdown in
                        CountdownCardView(
                            countdown: countdown,
                            isSelected: selectedCountdownID == countdown.id,
                            onSelect: {
                                selectedCountdownID = countdown.id
                            },
                            onDelete: {
                                eventToDelete = countdown
                                showingDeleteEventAlert = true
                            }
                        )
                        .opacity(0.7)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40) // Adjusted for minimal bar
            .padding(.top, 8)
        }
    }
    
    // MARK: - 键盘导航与快捷键支持
    
    @ViewBuilder
    private var keyboardShortcutHandlers: some View {
        Group {
            Button(action: selectPrevious) { EmptyView() }
                .keyboardShortcut(.upArrow, modifiers: [])
            Button(action: selectNext) { EmptyView() }
                .keyboardShortcut(.downArrow, modifiers: [])
            Button(action: editSelected) { EmptyView() }
                .keyboardShortcut(.return, modifiers: [])
            Button(action: editSelected) { EmptyView() }
                .keyboardShortcut(.space, modifiers: [])
            Button(action: deleteSelected) { EmptyView() }
                .keyboardShortcut(.delete, modifiers: [.command])
            Button(action: deleteSelected) { EmptyView() }
                .keyboardShortcut(.delete, modifiers: [])
            Button(action: togglePinSelected) { EmptyView() }
                .keyboardShortcut("p", modifiers: [.command])
            Button(action: {
                editingCountdown = nil
                withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
                    showingAddView = true
                }
            }) { EmptyView() }
            .keyboardShortcut("n", modifiers: [.command])
            Button(action: {
                selectedCountdownID = nil
            }) { EmptyView() }
            .keyboardShortcut(.escape, modifiers: [])
        }
        .opacity(0)
        .frame(width: 0, height: 0)
    }

    private var allActiveEvents: [CountdownEvent] {
        var events: [CountdownEvent] = []
        if let pinned = countdownManager.pinnedCountdown {
            events.append(pinned)
        }
        events.append(contentsOf: countdownManager.activeCountdowns)
        return events
    }

    private func selectNext() {
        let events = selectedTopTab == 0 ? allActiveEvents : countdownManager.completedCountdowns
        guard !events.isEmpty else { return }
        guard let currentID = selectedCountdownID,
              let currentIndex = events.firstIndex(where: { $0.id == currentID }) else {
            selectedCountdownID = events.first?.id
            return
        }
        let nextIndex = min(currentIndex + 1, events.count - 1)
        selectedCountdownID = events[nextIndex].id
    }

    private func selectPrevious() {
        let events = selectedTopTab == 0 ? allActiveEvents : countdownManager.completedCountdowns
        guard !events.isEmpty else { return }
        guard let currentID = selectedCountdownID,
              let currentIndex = events.firstIndex(where: { $0.id == currentID }) else {
            selectedCountdownID = events.last?.id
            return
        }
        let prevIndex = max(currentIndex - 1, 0)
        selectedCountdownID = events[prevIndex].id
    }

    private func editSelected() {
        guard let id = selectedCountdownID,
              let event = (allActiveEvents + countdownManager.completedCountdowns).first(where: { $0.id == id }) else { return }
        if !event.isCompleted {
            editingCountdown = event
            withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) {
                showingAddView = true
            }
        }
    }

    private func deleteSelected() {
        guard let id = selectedCountdownID,
              let event = (allActiveEvents + countdownManager.completedCountdowns).first(where: { $0.id == id }) else { return }
        eventToDelete = event
        showingDeleteEventAlert = true
    }

    private func togglePinSelected() {
        guard let id = selectedCountdownID else { return }
        withAnimation(.spring()) {
            countdownManager.togglePin(id)
        }
    }
    
    private var sortHint: String {
        switch storageManager.countdownSortMode {
        case .timeAsc: return "顺序 (按截止日期从近到远)"
        case .timeDesc: return "倒序 (按截止日期从远到近)"
        case .manual: return "还原 (手动排序模式)"
        }
    }
}

// Collapsible FAB Component
struct CollapsibleFab: View {
    let action: () -> Void
    @State private var isHovering = false
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: isHovering ? 8 : 0) {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .bold))
                
                if isHovering {
                    Text("新建")
                        .font(.system(size: 14, weight: .bold))
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .foregroundColor(.white)
            .padding(.vertical, isHovering ? 12 : 8)
            .padding(.horizontal, isHovering ? 20 : 8)
            .background(
                LinearGradient(gradient: Gradient(colors: [.nearPrimary, .nearHoverBlueBg]), startPoint: .topLeading, endPoint: .bottomTrailing)
            )
            .clipShape(Capsule())
            .shadow(color: .nearPrimary.opacity(0.4), radius: 8, x: 0, y: 4)
            .scaleEffect(isHovering ? 1.0 : 0.8) // Shrink by default
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isHovering)
        }
        .buttonStyle(.plain)
        .onHover { hover in
            withAnimation(.spring()) {
                isHovering = hover
            }
        }
    }
}