import SwiftUI
import AppKit

/// 专为便签设计的原生高效编辑器（彻底解决对比度弱、文字看不清、背景白底与打字偏色的问题）
/// 特性：
/// 1. 深度适配纯正纸色与高对比墨色（typingAttributes 严格锁定，文字绝对清晰，光标与强调色一致）
/// 2. 待办回车自动续行（打完 `- [ ] ` 回车自动产生下一行待办；空待办行回车自动退出）
/// 3. 单击待办方框直接勾选/取消勾选（支持 `- [ ] ` 与 `- [x] `，以及 `☐` 与 `☑`）
/// 4. 快捷键 `⌘T` 快速为当前行添加/切换待办方框
struct NoteEditorView: NSViewRepresentable {
    @Binding var text: String
    var paper: NotePaper
    var isDark: Bool
    var placeholder: String = "随手记备忘…\n输入 - [ ] 或按 ⌘T 开启待办清单"
    var onCommit: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true

        let contentSize = scrollView.contentSize
        let textView = NoteTextViewImpl(frame: NSRect(origin: .zero, size: contentSize))
        textView.minSize = NSSize(width: 0.0, height: contentSize.height)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        
        textView.drawsBackground = false
        textView.isRichText = false
        textView.allowsUndo = true
        
        let font = NSFont.systemFont(ofSize: 13, weight: .regular)
        let ink = paper.nsInk(isDark)
        let typingAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: ink
        ]
        
        textView.font = font
        textView.textColor = ink
        textView.typingAttributes = typingAttrs
        textView.insertionPointColor = paper.nsStrip(isDark)
        textView.textContainerInset = NSSize(width: 10, height: 10)
        textView.textContainer?.lineFragmentPadding = 2
        textView.delegate = context.coordinator

        textView.string = text
        if let storage = textView.textStorage, storage.length > 0 {
            storage.setAttributes(typingAttrs, range: NSRange(location: 0, length: storage.length))
        }
        
        textView.placeholderText = placeholder
        textView.placeholderColor = ink.withAlphaComponent(0.42)
        
        context.coordinator.textView = textView
        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let textView = nsView.documentView as? NoteTextViewImpl else { return }
        
        let font = NSFont.systemFont(ofSize: 13, weight: .regular)
        let ink = paper.nsInk(isDark)
        let typingAttrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: ink
        ]
        
        // 纸色与墨色输入属性同步
        textView.font = font
        textView.textColor = ink
        textView.typingAttributes = typingAttrs
        textView.insertionPointColor = paper.nsStrip(isDark)
        textView.placeholderColor = ink.withAlphaComponent(0.42)
        
        // 关键防吞字防护：若输入法正在组合输入（拼音/日文等 markedText），绝不重写文本或打断 markedText！
        if textView.hasMarkedText() {
            return
        }

        // 仅当外部传入的文本确实不同于当前 textView.string 时才同步
        // 彻底根除由于打字回调触发的 re-render 反复刷写 textStorage 导致的打字吞字问题！
        if textView.string != text {
            let selectedRanges = textView.selectedRanges
            textView.string = text
            textView.selectedRanges = selectedRanges
            
            if let storage = textView.textStorage, storage.length > 0 {
                storage.addAttributes(typingAttrs, range: NSRange(location: 0, length: storage.length))
            }
        }
    }

    class Coordinator: NSObject, NSTextViewDelegate {
        var parent: NoteEditorView
        weak var textView: NoteTextViewImpl?

        init(_ parent: NoteEditorView) {
            self.parent = parent
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            if self.parent.text != tv.string {
                self.parent.text = tv.string
            }
        }
    }
}

/// 定制 NSTextView：处理待办点击切换、回车续行、快捷键与占位提示
class NoteTextViewImpl: NSTextView {
    var placeholderText: String = ""
    var placeholderColor: NSColor = NSColor.secondaryLabelColor

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        
        // 占位文字绘制
        if string.isEmpty && !placeholderText.isEmpty {
            let attributes: [NSAttributedString.Key: Any] = [
                .font: self.font ?? NSFont.systemFont(ofSize: 13),
                .foregroundColor: placeholderColor
            ]
            let rect = bounds.insetBy(dx: textContainerInset.width + 2, dy: textContainerInset.height)
            placeholderText.draw(in: rect, withAttributes: attributes)
        }
    }

    // MARK: - 快捷键拦截 (⌘T 插入/切换待办)
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers?.lowercased() == "t" {
            toggleTodoAtCurrentLine()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    // MARK: - 回车自动续行待办
    override func insertNewline(_ sender: Any?) {
        guard let textStorage = self.textStorage else {
            super.insertNewline(sender)
            return
        }

        let currentString = textStorage.string as NSString
        let selectedRange = self.selectedRange
        let lineRange = currentString.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let currentLine = currentString.substring(with: lineRange)

        // 判定待办前缀
        let markdownPrefixes = ["- [ ] ", "- [x] ", "- [X] "]
        let unicodePrefixes = ["☐ ", "☑ "]

        for prefix in markdownPrefixes {
            if currentLine.hasPrefix(prefix) {
                let trimmed = currentLine.trimmingCharacters(in: .whitespacesAndNewlines)
                // 若该行只有一个空的前缀，回车则取消该前缀（退出待办模式）
                if trimmed == prefix.trimmingCharacters(in: .whitespaces) {
                    let replaceRange = NSRange(location: lineRange.location, length: min(prefix.count, currentLine.count))
                    if shouldChangeText(in: replaceRange, replacementString: "") {
                        textStorage.replaceCharacters(in: replaceRange, with: "")
                        didChangeText()
                        setSelectedRange(NSRange(location: lineRange.location, length: 0))
                    }
                    return
                } else {
                    // 自动续行下一条待办
                    super.insertNewline(sender)
                    insertText("- [ ] ", replacementRange: self.selectedRange)
                    return
                }
            }
        }

        for prefix in unicodePrefixes {
            if currentLine.hasPrefix(prefix) {
                let trimmed = currentLine.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed == prefix.trimmingCharacters(in: .whitespaces) {
                    let replaceRange = NSRange(location: lineRange.location, length: min(prefix.count, currentLine.count))
                    if shouldChangeText(in: replaceRange, replacementString: "") {
                        textStorage.replaceCharacters(in: replaceRange, with: "")
                        didChangeText()
                        setSelectedRange(NSRange(location: lineRange.location, length: 0))
                    }
                    return
                } else {
                    super.insertNewline(sender)
                    insertText("☐ ", replacementRange: self.selectedRange)
                    return
                }
            }
        }

        super.insertNewline(sender)
    }

    // MARK: - 单击待办方框直接勾选/取消勾选
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let layoutManager = self.layoutManager, let textContainer = self.textContainer else {
            super.mouseDown(with: event)
            return
        }

        let charIndex = layoutManager.characterIndex(for: point, in: textContainer, fractionOfDistanceBetweenInsertionPoints: nil)
        let currentString = self.string as NSString

        if charIndex < currentString.length {
            let lineRange = currentString.lineRange(for: NSRange(location: charIndex, length: 0))
            let offsetInLine = charIndex - lineRange.location
            let line = currentString.substring(with: lineRange)

            // 1. Markdown 模式待办切换：点击前 5 个字符范围 [- [ ] 或 - [x]]
            if offsetInLine <= 5 {
                if line.hasPrefix("- [ ] ") {
                    let targetRange = NSRange(location: lineRange.location, length: 6)
                    if shouldChangeText(in: targetRange, replacementString: "- [x] ") {
                        self.textStorage?.replaceCharacters(in: targetRange, with: "- [x] ")
                        didChangeText()
                        return
                    }
                } else if line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ") {
                    let targetRange = NSRange(location: lineRange.location, length: 6)
                    if shouldChangeText(in: targetRange, replacementString: "- [ ] ") {
                        self.textStorage?.replaceCharacters(in: targetRange, with: "- [ ] ")
                        didChangeText()
                        return
                    }
                }
            }

            // 2. Unicode 方框模式切换：点击前 2 个字符
            if offsetInLine <= 2 {
                if line.hasPrefix("☐ ") {
                    let targetRange = NSRange(location: lineRange.location, length: 2)
                    if shouldChangeText(in: targetRange, replacementString: "☑ ") {
                        self.textStorage?.replaceCharacters(in: targetRange, with: "☑ ")
                        didChangeText()
                        return
                    }
                } else if line.hasPrefix("☑ ") {
                    let targetRange = NSRange(location: lineRange.location, length: 2)
                    if shouldChangeText(in: targetRange, replacementString: "☐ ") {
                        self.textStorage?.replaceCharacters(in: targetRange, with: "☐ ")
                        didChangeText()
                        return
                    }
                }
            }
        }

        super.mouseDown(with: event)
    }

    /// 切换当前行的待办状态（供 ⌘T 快捷键调用）
    func toggleTodoAtCurrentLine() {
        guard let textStorage = self.textStorage else { return }
        let currentString = textStorage.string as NSString
        let selectedRange = self.selectedRange
        let lineRange = currentString.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let line = currentString.substring(with: lineRange)

        if line.hasPrefix("- [ ] ") {
            let range = NSRange(location: lineRange.location, length: 6)
            if shouldChangeText(in: range, replacementString: "- [x] ") {
                textStorage.replaceCharacters(in: range, with: "- [x] ")
                didChangeText()
            }
        } else if line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ") {
            let range = NSRange(location: lineRange.location, length: 6)
            if shouldChangeText(in: range, replacementString: "") {
                textStorage.replaceCharacters(in: range, with: "")
                didChangeText()
            }
        } else {
            // 普通文本转换为待办
            let range = NSRange(location: lineRange.location, length: 0)
            if shouldChangeText(in: range, replacementString: "- [ ] ") {
                textStorage.replaceCharacters(in: range, with: "- [ ] ")
                didChangeText()
            }
        }
    }
}
