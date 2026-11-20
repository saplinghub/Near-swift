import SwiftUI
import AppKit

/// 晾衣绳整体视图：物理绳索、和风木夹子、自适应摆动卡片
struct ClotheslineView: View {
    @ObservedObject var model: ClotheslineModel
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool {
        colorScheme == .dark
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // 1. 物理绳索绘制
            ropeView

            // 2. 悬挂的卡片阵列
            ForEach(model.hangs) { hang in
                ClotheslineCardView(hang: hang, isDark: isDark, isHovered: model.hoveredID == hang.id)
                    .frame(width: hang.rect.width, height: hang.rect.height)
                    .rotationEffect(
                        .radians(hang.angle),
                        anchor: UnitPoint(x: 0.5, y: -ClotheslineLayout.hangDrop / hang.rect.height)
                    )
                    .position(x: hang.rect.midX, y: hang.rect.midY)
                    .onHover { inside in
                        model.hoveredID = inside ? hang.id : nil
                    }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - 绳索渲染（质点平滑曲线 + 悬空微阴影）
    private var ropeView: some View {
        let shape = RopeShape(ropes: model.ropes)
        return ZStack {
            // 绳索投影
            shape
                .stroke(
                    Color.black.opacity(ClotheslineLayout.ropeShadowInk),
                    style: StrokeStyle(lineWidth: ClotheslineLayout.ropeWidth + 1.2, lineCap: .round)
                )
                .offset(y: ClotheslineLayout.ropeShadowOffset)

            // 绳索本体
            shape
                .stroke(
                    Color.primary.opacity(isDark ? 0.65 : 0.55),
                    style: StrokeStyle(lineWidth: ClotheslineLayout.ropeWidth, lineCap: .round)
                )
        }
        .allowsHitTesting(false)
    }
}

/// 质点二次贝塞尔平滑线
private struct RopeShape: Shape {
    let ropes: [[CGPoint]]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for points in ropes where points.count > 1 {
            path.move(to: points[0])
            for index in 1..<(points.count - 1) {
                let point = points[index]
                let next = points[index + 1]
                path.addQuadCurve(
                    to: CGPoint(x: (point.x + next.x) / 2, y: (point.y + next.y) / 2),
                    control: point
                )
            }
            if let last = points.last {
                path.addLine(to: last)
            }
        }
        return path
    }
}

/// 晾衣绳单个卡片视图（支持便签、中转文件/图片缩略图、中转文本、剪贴板记录）
private struct ClotheslineCardView: View {
    let hang: ClotheslineModel.Hang
    let isDark: Bool
    let isHovered: Bool

    var body: some View {
        ZStack(alignment: .top) {
            // 卡片主体
            cardContent
                .overlay(alignment: .topTrailing) {
                    if isHovered {
                        Button(action: {
                            ClotheslineManager.shared.unpeg(item: hang.item)
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14))
                                .foregroundColor(Color.black.opacity(0.65))
                                .background(Circle().fill(Color.white.opacity(0.85)))
                        }
                        .buttonStyle(.plain)
                        .padding(4)
                        .help("从晾衣绳取下")
                        .transition(.opacity)
                    }
                }
                .cornerRadius(10)
                .shadow(color: Color.black.opacity(isDark ? 0.4 : 0.16), radius: 6, x: 0, y: 3)
                .onTapGesture(count: 2) {
                    openOnDesktop()
                }
                .onTapGesture(count: 1) {
                    openOnDesktop()
                }

            // 夹在顶部的木夹子
            ClipView(isDark: isDark)
                .offset(y: -ClotheslineLayout.clipBar.height / 2 - ClotheslineLayout.clipCenterAboveCard)
        }
    }

    @ViewBuilder
    private var cardContent: some View {
        switch hang.item {
        case .note(let note):
            noteCard(note)
        case .dropItem(let drop):
            dropItemCard(drop)
        case .clipboard(let clip):
            clipboardCard(clip)
        }
    }

    // MARK: - 便签卡片
    private func noteCard(_ note: Note) -> some View {
        let paper = NotePaper.of(color: note.color)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Circle()
                    .fill(paper.strip(isDark))
                    .frame(width: 8, height: 8)
                Text(note.displayTitle)
                    .font(.system(size: 11, weight: .bold))
                    .lineLimit(1)
                    .foregroundColor(paper.ink(isDark))
                Spacer()
                // 分类小标识
                Text("便签")
                    .font(.system(size: 8, weight: .medium))
                    .foregroundColor(paper.ink(isDark).opacity(0.6))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(paper.strip(isDark).opacity(0.12))
                    .clipShape(Capsule())
            }
            
            // 待办指标
            if note.hasTodos {
                let stats = note.todoStats
                HStack(spacing: 3) {
                    Image(systemName: stats.done == stats.total ? "checkmark.circle.fill" : "checklist")
                        .font(.system(size: 8))
                    Text("\(stats.done)/\(stats.total) 待办")
                        .font(.system(size: 8, weight: .bold))
                }
                .foregroundColor(stats.done == stats.total ? Color.green : paper.ink(isDark).opacity(0.8))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(paper.strip(isDark).opacity(0.15))
                .clipShape(Capsule())
            }
            
            // 正文预览
            Text(note.body.isEmpty ? "（空便签）" : note.body)
                .font(.system(size: 9.5))
                .lineLimit(note.hasTodos ? 2 : 3)
                .foregroundColor(paper.ink(isDark).opacity(0.72))
                .padding(.top, 1)

            Spacer(minLength: 0)
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(paper.paper(isDark))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(paper.strip(isDark).opacity(0.3), lineWidth: 1)
        )
    }

    // MARK: - 中转站卡片（支持图片缩略图、文本内容与失效检测）
    private func dropItemCard(_ drop: DropStationItem) -> some View {
        let isMissing: Bool = {
            guard let url = drop.fileURL else { return false }
            return !FileManager.default.fileExists(atPath: url.path)
        }()

        if isMissing {
            // 失效文件卡片：虚化半透、虚线描边
            return AnyView(
                VStack(spacing: 3) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 20))
                        .foregroundColor(.orange)
                    
                    Text(drop.title)
                        .font(.system(size: 9.5, weight: .medium))
                        .strikethrough(true, color: .secondary.opacity(0.8))
                        .lineLimit(1)
                        .foregroundColor(.secondary)
                    
                    Text("文件已丢失")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(.orange)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Color.orange.opacity(0.15))
                        .clipShape(Capsule())
                }
                .padding(6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.primary.opacity(isDark ? 0.08 : 0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.orange.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                )
                .opacity(0.75)
                .help("原文件已被移动或删除，点击即可从晾衣绳清理")
            )
        }

        // 1. 图片类型：展示精美缩略图！
        if drop.isImage, let url = drop.fileURL, let nsImage = NSImage(contentsOf: url) {
            return AnyView(
                VStack(spacing: 4) {
                    HStack {
                        Text("📎 中转图片")
                            .font(.system(size: 8, weight: .medium))
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    
                    Image(nsImage: nsImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 110, height: 48)
                        .clipped()
                        .cornerRadius(6)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color.primary.opacity(0.1), lineWidth: 0.5)
                        )
                    
                    Text(drop.title)
                        .font(.system(size: 9, weight: .medium))
                        .lineLimit(1)
                        .foregroundColor(.primary.opacity(0.85))
                }
                .padding(6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(VisualEffectView(material: .hudWindow, blendingMode: .withinWindow))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.primary.opacity(0.15), lineWidth: 1)
                )
            )
        }

        // 2. 纯文本类型：展示真实文本内容！
        if let text = drop.textContent, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return AnyView(
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("📎 中转文本")
                            .font(.system(size: 8, weight: .medium))
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    
                    Text(text)
                        .font(.system(size: 9.5))
                        .lineLimit(3)
                        .foregroundColor(.primary.opacity(0.85))
                        .padding(.top, 1)
                    
                    Spacer(minLength: 0)
                    
                    Text(drop.title)
                        .font(.system(size: 8.5))
                        .lineLimit(1)
                        .foregroundColor(.secondary)
                }
                .padding(7)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(VisualEffectView(material: .hudWindow, blendingMode: .withinWindow))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.primary.opacity(0.15), lineWidth: 1)
                )
            )
        }

        // 3. 普通文件类型：展示应用大图标与名称
        return AnyView(
            VStack(spacing: 3) {
                HStack {
                    Text("📎 中转文件")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundColor(.secondary)
                    Spacer()
                }

                if let url = drop.fileURL {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                        .resizable()
                        .frame(width: 32, height: 32)
                } else {
                    Image(systemName: "doc.fill")
                        .font(.system(size: 26))
                        .foregroundColor(.blue)
                }

                Text(drop.title)
                    .font(.system(size: 9.5, weight: .medium))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .padding(6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(VisualEffectView(material: .hudWindow, blendingMode: .withinWindow))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.primary.opacity(0.15), lineWidth: 1)
            )
        )
    }

    // MARK: - 剪贴板收藏项卡片
    private func clipboardCard(_ clip: ClipboardHistoryItem) -> some View {
        // 图片类型
        if clip.type == .image, let path = clip.imageCachePath, let nsImage = NSImage(contentsOfFile: path) {
            return AnyView(
                VStack(spacing: 4) {
                    HStack {
                        Text("📋 剪贴图片")
                            .font(.system(size: 8, weight: .medium))
                            .foregroundColor(.orange)
                        Spacer()
                    }
                    
                    Image(nsImage: nsImage)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 110, height: 48)
                        .clipped()
                        .cornerRadius(6)
                    
                    Text(clip.previewTitle)
                        .font(.system(size: 9, weight: .medium))
                        .lineLimit(1)
                }
                .padding(6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(VisualEffectView(material: .hudWindow, blendingMode: .withinWindow))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.orange.opacity(0.35), lineWidth: 1)
                )
            )
        }

        // 文本类型：直接展示文本
        let content = clip.textContent ?? clip.previewTitle
        return AnyView(
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("📋 剪贴收藏")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundColor(.orange)
                    Spacer()
                }
                
                Text(content)
                    .font(.system(size: 9.5))
                    .lineLimit(3)
                    .foregroundColor(.primary.opacity(0.88))
                    .padding(.top, 1)
                
                Spacer(minLength: 0)
                
                Text("点击回粘剪贴板")
                    .font(.system(size: 8))
                    .foregroundColor(.secondary)
            }
            .padding(7)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(VisualEffectView(material: .hudWindow, blendingMode: .withinWindow))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.orange.opacity(0.35), lineWidth: 1)
            )
        )
    }

    private func openOnDesktop() {
        switch hang.item {
        case .note(let note):
            NoteFloatManager.shared.open(noteID: note.id, centerOnMouse: true)
        case .dropItem(let drop):
            if let url = drop.fileURL {
                if FileManager.default.fileExists(atPath: url.path) {
                    NSWorkspace.shared.open(url)
                } else {
                    // 原文件已失效，点击优雅取下并向用户发出轻提示
                    ClotheslineManager.shared.unpeg(item: hang.item)
                    NotificationManager.shared.post(NearNotification(
                        message: "「\(drop.title)」在原路径已被删除或移动，已为您从晾衣绳取下！",
                        type: .system,
                        autoDismissDelay: 3.5
                    ))
                }
            } else if let text = drop.textContent {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(text, forType: .string)
                NotificationManager.shared.post(NearNotification(
                    message: "已将中转文本复制到剪贴板！",
                    type: .system,
                    autoDismissDelay: 2.5
                ))
            }
        case .clipboard(let clip):
            if let text = clip.textContent {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(text, forType: .string)
                NotificationManager.shared.post(NearNotification(
                    message: "已重新写入剪贴板：\(clip.previewTitle)",
                    type: .system,
                    autoDismissDelay: 2.5
                ))
            } else if clip.type == .image, let path = clip.imageCachePath, let img = NSImage(contentsOfFile: path) {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.writeObjects([img])
                NotificationManager.shared.post(NearNotification(
                    message: "已重新写入剪贴板图片",
                    type: .system,
                    autoDismissDelay: 2.5
                ))
            }
        }
    }
}

/// 拟物和风木夹子（双木条 + 钢簧弧线）
private struct ClipView: View {
    let isDark: Bool

    var body: some View {
        let bar = ClotheslineLayout.clipBar
        let woodTone = isDark ? Color(red: 0.82, green: 0.65, blue: 0.45) : Color(red: 0.76, green: 0.58, blue: 0.38)
        let springColor = isDark ? Color.white.opacity(0.7) : Color.black.opacity(0.4)

        ZStack {
            HStack(spacing: ClotheslineLayout.clipGap) {
                ForEach(0..<2, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: ClotheslineLayout.clipRadius, style: .continuous)
                        .fill(woodTone)
                        .frame(width: bar.width, height: bar.height)
                }
            }
            SpringShape()
                .stroke(springColor, style: StrokeStyle(lineWidth: ClotheslineLayout.clipSpringWidth, lineCap: .round))
        }
        .frame(width: bar.width * 2 + ClotheslineLayout.clipGap, height: bar.height)
        .shadow(color: Color.black.opacity(0.25), radius: 2, x: 0, y: 1)
    }
}

/// 木夹子中间的金属弹簧弧
private struct SpringShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addArc(
            center: CGPoint(x: rect.midX, y: rect.midY - 1),
            radius: ClotheslineLayout.clipSpringRadius,
            startAngle: .radians(.pi * 0.15),
            endAngle: .radians(.pi * 0.85),
            clockwise: false
        )
        return path
    }
}
