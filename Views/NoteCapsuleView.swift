import SwiftUI

/// 便签胶囊的样子。
///
/// 收起时是一条窄竖条，几条纸色道（有多少便签、什么颜色一眼可见）；
/// 鼠标靠上来展开成一张小卡：标题列表，点一条打开。
struct NoteCapsuleView: View {
    let onOpenAll: () -> Void
    let onOpen: (UUID) -> Void
    let onEnter: () -> Void
    let onExit: () -> Void

    @ObservedObject private var store = NoteStore.shared
    @State private var isExpanded = false

    /// 收起时最多画几道色条
    private let maxStrips = 5
    /// 展开时列几条
    private let maxRows = 5

    private var notes: [Note] { store.activeNotes }

    var body: some View {
        ZStack(alignment: .center) {
            if isExpanded {
                expandedCard
            } else {
                pill
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside {
                onEnter()
                withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                    isExpanded = true
                }
            } else {
                withAnimation(.easeOut(duration: 0.18)) {
                    isExpanded = false
                }
                onExit()
            }
        }
    }

    // MARK: - 收起

    private var pill: some View {
        VStack(spacing: 3) {
            // 每道色条 = 一条便签（最多 5 道，再多画一道灰的表示「还有」）
            ForEach(Array(notes.prefix(maxStrips).enumerated()), id: \.element.id) { _, note in
                Capsule()
                    .fill(NotePaper.of(note).strip(false))
                    .frame(width: 5, height: 6)
            }
            if notes.count > maxStrips {
                Capsule()
                    .fill(Color.nearTextLight)
                    .frame(width: 5, height: 3)
            }
        }
        .padding(.vertical, 6)
        .frame(width: NoteCapsuleMetrics.pillWidth)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 0.5))
        )
        .frame(height: NoteCapsuleMetrics.pillHeight)
        .onTapGesture(perform: onOpenAll)
        .help("便签（点开全部）")
    }

    // MARK: - 展开

    private var expandedCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 头
            HStack(spacing: 6) {
                Image(systemName: "note.text")
                    .font(.system(size: 11))
                    .foregroundColor(.nearPrimary)
                Text("便签")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.nearTextPrimary)
                Spacer()
                Text("\(notes.count)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(.nearTextSecondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            Divider()

            if notes.isEmpty {
                Text("还没有便签")
                    .font(.system(size: 11))
                    .foregroundColor(.nearTextSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            } else {
                VStack(spacing: 0) {
                    ForEach(notes.prefix(maxRows)) { note in
                        row(note)
                    }
                }
                .padding(.vertical, 4)

                if notes.count > maxRows {
                    Divider()
                    Button("还有 \(notes.count - maxRows) 条，看全部") {
                        onOpenAll()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11))
                    .foregroundColor(.nearPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(.regularMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.white.opacity(0.4), lineWidth: 0.5)
                )
        )
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3)
        .padding(2)
    }

    private func row(_ note: Note) -> some View {
        let paper = NotePaper.of(note)
        return Button {
            onOpen(note.id)
        } label: {
            HStack(spacing: 7) {
                Circle()
                    .fill(paper.strip(false))
                    .frame(width: 6, height: 6)
                VStack(alignment: .leading, spacing: 1) {
                    Text(note.displayTitle)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.nearTextPrimary)
                        .lineLimit(1)
                    let preview = note.preview
                    if !preview.isEmpty {
                        Text(preview)
                            .font(.system(size: 9))
                            .foregroundColor(.nearTextSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
