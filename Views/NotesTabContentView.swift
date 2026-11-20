import SwiftUI

/// 主窗口便签核心面板（随行文书阁嵌入式精简视图）：
/// 作为主窗口一级导航，告别繁琐层级，提供极速查看、桌面悬浮唤醒、顶栏挂载与检索
struct NotesTabContentView: View {
    @ObservedObject private var store = NoteStore.shared
    @State private var keyword: String = ""
    @Environment(\.colorScheme) private var colorScheme
    
    private var isDark: Bool {
        colorScheme == .dark
    }
    
    private var filteredNotes: [Note] {
        let key = keyword.trimmingCharacters(in: .whitespaces)
        let base = store.activeNotes
        guard !key.isEmpty else { return base }
        return base.filter {
            $0.title.localizedCaseInsensitiveContains(key) ||
            $0.body.localizedCaseInsensitiveContains(key)
        }
    }
    
    var body: some View {
        VStack(spacing: 12) {
            // MARK: - 快捷操作与搜索栏
            VStack(spacing: 8) {
                // 搜索框
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.nearPrimary)
                    TextField("搜索全部便签…", text: $keyword)
                        .textFieldStyle(PlainTextFieldStyle())
                        .font(.system(size: 12))
                    if !keyword.isEmpty {
                        Button(action: { keyword = "" }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.85))
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.nearPrimary.opacity(0.18), lineWidth: 1)
                )
                
                // 顶栏功能胶囊
                HStack(spacing: 8) {
                    // 新建便利贴
                    Button(action: {
                        NoteFloatManager.shared.createAndFloat()
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 10, weight: .bold))
                            Text("新建便利贴")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.nearPrimary)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("新建一张桌面独立彩色便利贴 (⌥⌘N)")
                    
                    Spacer()
                    
                    // 打开完整便签管理大窗口
                    Button(action: {
                        NotesWindowController.shared.show()
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "macwindow.on.rectangle")
                                .font(.system(size: 10, weight: .medium))
                            Text("展开便签库")
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundColor(.nearTextSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.8))
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .help("打开包含废纸篓与归档的大页面管理窗口")
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            
            // MARK: - 便签卡片瀑布流
            if filteredNotes.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "note.text")
                        .font(.system(size: 34))
                        .foregroundColor(.nearPrimary.opacity(0.35))
                    Text(keyword.isEmpty ? "还没有便签，点击上方新建第一张吧！" : "没有找到匹配的便签")
                        .font(.system(size: 12))
                        .foregroundColor(.nearTextSecondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(filteredNotes) { note in
                            noteCard(note)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 60)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.nearBackgroundStart.opacity(0.5))
    }
    
    // MARK: - 单张便签卡片
    private func noteCard(_ note: Note) -> some View {
        let paper = NotePaper.of(color: note.color)
        let isFloating = note.isFloating
        
        return Button(action: {
            // 点击卡片直接在桌面独立飞出展示
            NoteFloatManager.shared.open(noteID: note.id)
        }) {
            HStack(spacing: 0) {
                // 左侧和纸色彩标识竖条
                Rectangle()
                    .fill(paper.strip(isDark))
                    .frame(width: 5)
                
                VStack(alignment: .leading, spacing: 5) {
                    // 标题与功能角标
                    HStack(spacing: 6) {
                        Text(note.displayTitle)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(paper.ink(isDark))
                            .lineLimit(1)
                        
                        Spacer()
                        
                        if note.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9))
                                .foregroundColor(.orange)
                        }
                        
                        if note.isPegged {
                            Image(systemName: "hanger")
                                .font(.system(size: 9))
                                .foregroundColor(.orange)
                        }
                        
                        if isFloating {
                            Text("浮动中")
                                .font(.system(size: 8, weight: .semibold))
                                .foregroundColor(.nearPrimary)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.nearPrimary.opacity(0.12))
                                .clipShape(Capsule())
                        }
                    }
                    
                    // 正文预览
                    Text(note.body.isEmpty ? "（空白便签）" : note.body)
                        .font(.system(size: 11))
                        .foregroundColor(paper.ink(isDark).opacity(0.75))
                        .lineLimit(2)
                        .lineSpacing(2)
                        .multilineTextAlignment(.leading)
                    
                    // 底部时间与操作栏
                    HStack(spacing: 8) {
                        Text(formatDate(note.modifiedAt))
                            .font(.system(size: 9))
                            .foregroundColor(paper.ink(isDark).opacity(0.5))
                        
                        let stats = note.todoStats
                        if stats.total > 0 {
                            HStack(spacing: 2) {
                                Image(systemName: stats.done == stats.total ? "checkmark.circle.fill" : "checklist")
                                    .font(.system(size: 8))
                                Text("\(stats.done)/\(stats.total)")
                                    .font(.system(size: 8, weight: .bold))
                            }
                            .foregroundColor(stats.done == stats.total ? .green : paper.ink(isDark).opacity(0.8))
                        }
                        
                        Spacer()
                        
                        // 挂到晾衣绳
                        Button(action: {
                            store.togglePeg(note.id)
                            ClotheslineManager.shared.refreshAndPeek()
                        }) {
                            Image(systemName: note.isPegged ? "arrow.up.to.line.compact" : "hanger")
                                .font(.system(size: 10))
                                .foregroundColor(note.isPegged ? .orange : paper.ink(isDark).opacity(0.6))
                                .padding(3)
                        }
                        .buttonStyle(.plain)
                        .help(note.isPegged ? "从顶栏晾衣绳取下" : "挂到屏幕顶栏晾衣绳")
                        
                        // 桌面浮动切换
                        Button(action: {
                            if isFloating {
                                NoteFloatManager.shared.close(noteID: note.id)
                            } else {
                                NoteFloatManager.shared.open(noteID: note.id)
                            }
                        }) {
                            Image(systemName: isFloating ? "macwindow.badge.plus" : "macwindow")
                                .font(.system(size: 10))
                                .foregroundColor(isFloating ? .orange : paper.ink(isDark).opacity(0.6))
                                .padding(3)
                        }
                        .buttonStyle(.plain)
                        .help(isFloating ? "收起桌面浮窗" : "在桌面上浮动显示")
                        
                        // 删除
                        Button(action: {
                            store.delete(note.id)
                        }) {
                            Image(systemName: "trash")
                                .font(.system(size: 9))
                                .foregroundColor(paper.ink(isDark).opacity(0.45))
                                .padding(3)
                        }
                        .buttonStyle(.plain)
                        .help("移至废纸篓")
                    }
                    .padding(.top, 2)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(paper.paper(isDark))
            )
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(paper.strip(isDark).opacity(0.3), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.04), radius: 3, x: 0, y: 2)
        }
        .buttonStyle(.plain)
    }
    
    private func formatDate(_ date: Date) -> String {
        let diff = Int(Date().timeIntervalSince(date))
        if diff < 60 { return "刚刚" }
        if diff < 3600 { return "\(diff / 60)分钟前" }
        if diff < 86400 { return "\(diff / 3600)小时前" }
        let formatter = DateFormatter()
        formatter.dateFormat = "M月d日"
        return formatter.string(from: date)
    }
}
