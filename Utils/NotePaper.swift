import SwiftUI
import AppKit

/// 便签纸色系统（8 色精美和风 / 现代桌面便利贴配色）
///
/// 每种颜色包含：
/// - paper: 纸张底色（浅色柔和温润、深色高级沉稳）
/// - strip: 强调装饰色（顶栏强调线、图钉、圆点色标、光标、复选框）
/// - ink: 正文字体墨色（保证无论在浅色还是深色下对比度均超过 10:1，文字绝对清晰可辨）
struct NotePaper: Equatable {
    struct Tone: Equatable {
        let paper: Int
        let strip: Int
        let ink: Int
    }

    let name: String
    let light: Tone
    let dark: Tone

    static let secondaryOpacity = 0.72
    static let doneOpacity = 0.48

    static let all: [NotePaper] = [
        // 1. 柠檬暖黄（经典便签）
        NotePaper(
            name: "柠檬",
            light: Tone(paper: 0xFFF7C2, strip: 0xD99800, ink: 0x1E1A08),
            dark: Tone(paper: 0x242014, strip: 0xF2BA28, ink: 0xFBF5E4)
        ),
        // 2. 蜜桃暖杏
        NotePaper(
            name: "蜜桃",
            light: Tone(paper: 0xFFE6D2, strip: 0xE46824, ink: 0x241408),
            dark: Tone(paper: 0x261C16, strip: 0xF58546, ink: 0xFCEFE7)
        ),
        // 3. 樱花柔粉
        NotePaper(
            name: "樱花",
            light: Tone(paper: 0xFFDFE8, strip: 0xDF4774, ink: 0x260C14),
            dark: Tone(paper: 0x281920, strip: 0xF26792, ink: 0xFCE8EF)
        ),
        // 4. 丁香淡紫
        NotePaper(
            name: "丁香",
            light: Tone(paper: 0xEEE3FC, strip: 0x824CF2, ink: 0x180D2E),
            dark: Tone(paper: 0x211A2D, strip: 0x9D72F6, ink: 0xF0E9FC)
        ),
        // 5. 晴空天蓝
        NotePaper(
            name: "天蓝",
            light: Tone(paper: 0xD9EDFF, strip: 0x2382DE, ink: 0x081A2B),
            dark: Tone(paper: 0x16222E, strip: 0x489EF4, ink: 0xE3F1FC)
        ),
        // 6. 薄荷青葱
        NotePaper(
            name: "薄荷",
            light: Tone(paper: 0xD3F7E5, strip: 0x14A572, ink: 0x062417),
            dark: Tone(paper: 0x14251D, strip: 0x26C28E, ink: 0xE1F9EE)
        ),
        // 7. 燕麦暖沙
        NotePaper(
            name: "燕麦",
            light: Tone(paper: 0xF2E9D8, strip: 0xA88142, ink: 0x211A0D),
            dark: Tone(paper: 0x242018, strip: 0xC9A15E, ink: 0xF4EEE5)
        ),
        // 8. 钛金板岩
        NotePaper(
            name: "板岩",
            light: Tone(paper: 0xE4E9F0, strip: 0x587189, ink: 0x121A22),
            dark: Tone(paper: 0x1C2026, strip: 0x859FB6, ink: 0xEAEEF3)
        ),
    ]

    static func of(_ note: Note) -> NotePaper { of(color: note.color) }

    static func of(color: Int) -> NotePaper {
        all[Note.clamped(color: color)]
    }

    static func next(after color: Int) -> Int {
        (Note.clamped(color: color) + 1) % Note.colorCount
    }
}

// MARK: - 取色扩展

extension NotePaper {
    func tone(dark isDark: Bool) -> Tone { isDark ? dark : light }

    func paper(_ isDark: Bool) -> Color { Color(rgb: tone(dark: isDark).paper) }
    func strip(_ isDark: Bool) -> Color { Color(rgb: tone(dark: isDark).strip) }
    func ink(_ isDark: Bool) -> Color { Color(rgb: tone(dark: isDark).ink) }

    func secondaryInk(_ isDark: Bool) -> Color {
        ink(isDark).opacity(Self.secondaryOpacity)
    }
    
    // AppKit 原生颜色（确保 NSTextView 零色彩偏差）
    func nsPaper(_ isDark: Bool) -> NSColor { NSColor(rgb: tone(dark: isDark).paper) }
    func nsStrip(_ isDark: Bool) -> NSColor { NSColor(rgb: tone(dark: isDark).strip) }
    func nsInk(_ isDark: Bool) -> NSColor { NSColor(rgb: tone(dark: isDark).ink) }
}

extension Color {
    init(rgb: Int) {
        self = Color(
            .sRGB,
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255,
            opacity: 1
        )
    }
}

extension NSColor {
    convenience init(rgb: Int, alpha: CGFloat = 1.0) {
        let r = CGFloat((rgb >> 16) & 0xFF) / 255.0
        let g = CGFloat((rgb >> 8) & 0xFF) / 255.0
        let b = CGFloat(rgb & 0xFF) / 255.0
        self.init(srgbRed: r, green: g, blue: b, alpha: alpha)
    }
}
