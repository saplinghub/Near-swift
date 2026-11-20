import SwiftUI
import AppKit

/// 专为便签设计的原生高效编辑器（彻底解决背景黑墨看不清字、打字偏色、选词删除受阻等体验问题）
/// 特性：
/// 1. 深度适配纯正纸色：ScrollView、ClipView 与 TextView 严格锁定和纸底色与高对比墨色（对比度 12:1+），永不产生黑色背景，字字清晰！
/// 2. 完善的 Markdown 快捷键支持：
///    - ⌘B: 粗体 (**文本**)
///    - ⌘I: 斜体 (*文本*)
///    - ⌘U: 删除线 (~~文本~~)
///    - ⌘K: 链接 ([文本](url))
///    - ⌘T: 快速切换当前行待办清单 (- [ ] / - [x])
/// 3. 原生流畅的选择与删除体验：
///    - 严格仅在单次点击待办方框 ([ ] 或 ☐) 本身时切换状态；
///    - 双击选词、三击选行、鼠标拖选文本、退格删除完全走 AppKit 原生 TextEdit 顺滑管线，绝无卡顿与拦截！
/// 4. 智能列表自动续行与退出：
///    - 待办列表 (- [ ] / - [x]) 回车自动续行，空待办行回车自动退出；
///    - 无序列表 (- 或 *) 回车自动续行，空行回车自动退出；
///    - 有序列表 (1. 2.) 回车自动序号递增，空行回车自动退出；
/// 5. 原生撤销重做 (⌘Z / ⇧⌘Z) 完全保持。
struct NoteEditorView: NSViewRepresentable {
    @Binding var text: String
    var paper: NotePaper
    var isDark: Bool
    var placeholder: String = "随手记备忘…\n支持 Markdown 快捷键 (⌘B 粗体 / ⌘I 斜体 / ⌘T 待办清单)"
    var onCommit: (() -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        let paperBg = paper.nsPaper(isDark)
        
        // 彻底杜绝任何黑墨背景：显式指定 ScrollView 与 ClipView 的背景色为当前便签纸色
        scrollView.drawsBackground = true
        scrollView.backgroundColor = paperBg
        scrollView.contentView.drawsBackground = true
        scrollView.contentView.backgroundColor = paperBg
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
        
        // TextView 本身显式绘制纸色背景
        textView.drawsBackground = true
        textView.backgroundColor = paperBg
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
        let paperBg = paper.nsPaper(isDark)
        
        // 实时同步纸色背景，换纸色时瞬间变色，永无暗底
        nsView.backgroundColor = paperBg
        nsView.contentView.backgroundColor = paperBg

        guard let textView = nsView.documentView as? NoteTextViewImpl else { return }
        textView.backgroundColor = paperBg
        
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
        textView.placeholderColor = ink.withAlphaComponent(0.42)
        
        // 关键防吞字防护：若输入法正在组合输入（拼音/日文等 markedText），绝不重载文本
        if textView.hasMarkedText() {
            return
        }

        // 仅当外部传入的文本确实不同于当前 textView.string 时才同步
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

/// 定制 NSTextView：处理 Markdown 快捷键、精准待办点击、回车智能续行与占位提示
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

    // MARK: - Markdown 快捷键与待办拦截
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.command) else {
            return super.performKeyEquivalent(with: event)
        }
        
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        
        // ⌘T 插入/切换待办清单
        if key == "t" {
            toggleTodoAtCurrentLine()
            return true
        }
        
        // ⌘B 粗体 (**文字**)
        if key == "b" {
            wrapSelectionWithMarkdown(prefix: "**", suffix: "**")
            return true
        }
        
        // ⌘I 斜体 (*文字*)
        if key == "i" {
            wrapSelectionWithMarkdown(prefix: "*", suffix: "*")
            return true
        }
        
        // ⌘U 删除线 (~~文字~~)
        if key == "u" {
            wrapSelectionWithMarkdown(prefix: "~~", suffix: "~~")
            return true
        }
        
        // ⌘K 超链接 ([文字](url))
        if key == "k" {
            wrapSelectionWithLink()
            return true
        }
        
        return super.performKeyEquivalent(with: event)
    }

    // MARK: - 回车智能续行（待办 / 无序列表 / 有序列表）
    override func insertNewline(_ sender: Any?) {
        guard let textStorage = self.textStorage else {
            super.insertNewline(sender)
            return
        }

        let currentString = textStorage.string as NSString
        let selectedRange = self.selectedRange
        let lineRange = currentString.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        let currentLine = currentString.substring(with: lineRange)

        // 1. Markdown 待办续行 (- [ ] / - [x])
        let markdownTodoPrefixes = ["- [ ] ", "- [x] ", "- [X] "]
        for prefix in markdownTodoPrefixes {
            if currentLine.hasPrefix(prefix) {
                let trimmed = currentLine.trimmingCharacters(in: .whitespacesAndNewlines)
                // 空待办行回车：清除前缀退出待办模式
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
                    insertText("- [ ] ", replacementRange: self.selectedRange)
                    return
                }
            }
        }

        // 2. Unicode 方框待办续行 (☐ / ☑)
        let unicodePrefixes = ["☐ ", "☑ "]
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

        // 3. Markdown 无序列表续行 (- 或 *)
        let bulletPrefixes = ["- ", "* "]
        for prefix in bulletPrefixes {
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
                    insertText(prefix, replacementRange: self.selectedRange)
                    return
                }
            }
        }

        // 4. Markdown 有序列表递增 (1. 2. 3.)
        if let match = currentLine.range(of: #"^(\d+)\.\s"#, options: .regularExpression) {
            let matchedPrefix = String(currentLine[match])
            let numPart = matchedPrefix.dropLast(2)
            if let num = Int(numPart) {
                let trimmed = currentLine.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed == matchedPrefix.trimmingCharacters(in: .whitespaces) {
                    let replaceRange = NSRange(location: lineRange.location, length: min(matchedPrefix.count, currentLine.count))
                    if shouldChangeText(in: replaceRange, replacementString: "") {
                        textStorage.replaceCharacters(in: replaceRange, with: "")
                        didChangeText()
                        setSelectedRange(NSRange(location: lineRange.location, length: 0))
                    }
                    return
                } else {
                    super.insertNewline(sender)
                    insertText("\(num + 1). ", replacementRange: self.selectedRange)
                    return
                }
            }
        }

        super.insertNewline(sender)
    }

    // MARK: - 精准单击待办方框切换（双击、拖选、划拉正常放行原生管线）
    override func mouseDown(with event: NSEvent) {
        // 关键体验：若非单次点击（如双击选词、三击选行）或用户按住 Shift 划选，绝不拦截！
        guard event.clickCount == 1,
              !event.modifierFlags.contains(.shift),
              !event.modifierFlags.contains(.option),
              !event.modifierFlags.contains(.command) else {
            super.mouseDown(with: event)
            return
        }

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

            // 1. Markdown 模式：必须严格点击在方框 [ ] 内部 (offset 在 2...4 之间)
            if line.hasPrefix("- [ ] ") || line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ") {
                if offsetInLine >= 2 && offsetInLine <= 4 {
                    let isChecked = line.hasPrefix("- [x] ") || line.hasPrefix("- [X] ")
                    let newPrefix = isChecked ? "- [ ] " : "- [x] "
                    let targetRange = NSRange(location: lineRange.location, length: 6)
                    if shouldChangeText(in: targetRange, replacementString: newPrefix) {
                        self.textStorage?.replaceCharacters(in: targetRange, with: newPrefix)
                        didChangeText()
                        return
                    }
                }
            } else if line.hasPrefix("☐ ") || line.hasPrefix("☑ ") {
                // 2. Unicode 方框模式：点击在方框字符上 (offset <= 1)
                if offsetInLine <= 1 {
                    let isChecked = line.hasPrefix("☑ ")
                    let newPrefix = isChecked ? "☐ " : "☑ "
                    let targetRange = NSRange(location: lineRange.location, length: 2)
                    if shouldChangeText(in: targetRange, replacementString: newPrefix) {
                        self.textStorage?.replaceCharacters(in: targetRange, with: newPrefix)
                        didChangeText()
                        return
                    }
                }
            }
        }

        // 其余全部交给系统处理拖拽划选、双击选词、光标安放
        super.mouseDown(with: event)
    }

    // MARK: - Markdown 快捷包裹助手

    func wrapSelectionWithMarkdown(prefix: String, suffix: String) {
        guard let textStorage = self.textStorage else { return }
        let currentString = textStorage.string as NSString
        let range = self.selectedRange

        if range.length > 0 {
            let selectedText = currentString.substring(with: range)
            // 若选中文本已经被包裹，则剥离
            if selectedText.hasPrefix(prefix) && selectedText.hasSuffix(suffix) && selectedText.count >= (prefix.count + suffix.count) {
                let unwrapped = String(selectedText.dropFirst(prefix.count).dropLast(suffix.count))
                if shouldChangeText(in: range, replacementString: unwrapped) {
                    textStorage.replaceCharacters(in: range, with: unwrapped)
                    didChangeText()
                    setSelectedRange(NSRange(location: range.location, length: unwrapped.utf16.count))
                }
            } else {
                let wrapped = prefix + selectedText + suffix
                if shouldChangeText(in: range, replacementString: wrapped) {
                    textStorage.replaceCharacters(in: range, with: wrapped)
                    didChangeText()
                    setSelectedRange(NSRange(location: range.location, length: wrapped.utf16.count))
                }
            }
        } else {
            // 没有选中文本：插入标记并将光标定位在中间
            let insertStr = prefix + suffix
            if shouldChangeText(in: range, replacementString: insertStr) {
                textStorage.replaceCharacters(in: range, with: insertStr)
                didChangeText()
                setSelectedRange(NSRange(location: range.location + prefix.utf16.count, length: 0))
            }
        }
    }

    func wrapSelectionWithLink() {
        guard let textStorage = self.textStorage else { return }
        let currentString = textStorage.string as NSString
        let range = self.selectedRange

        if range.length > 0 {
            let selectedText = currentString.substring(with: range)
            let formatted = "[\(selectedText)](url)"
            if shouldChangeText(in: range, replacementString: formatted) {
                textStorage.replaceCharacters(in: range, with: formatted)
                didChangeText()
                // 选定 url 字符便于直接输入
                let urlStart = range.location + selectedText.utf16.count + 3
                setSelectedRange(NSRange(location: urlStart, length: 3))
            }
        } else {
            let emptyLink = "[](url)"
            if shouldChangeText(in: range, replacementString: emptyLink) {
                textStorage.replaceCharacters(in: range, with: emptyLink)
                didChangeText()
                setSelectedRange(NSRange(location: range.location + 1, length: 0))
            }
        }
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
