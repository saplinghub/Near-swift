import SwiftUI
import AppKit

/// 便签纸色系统（8 色精美和风 / 现代桌面便利贴配色）
///
/// 设计哲学：
/// - 便签是桌面上具有真实拟物感的彩色便利贴（类似 Apple Stickies / 3M Post-It）。
/// - 前 7 种为温润清爽的彩色和纸（柠檬、蜜桃、樱花、丁香、天蓝、薄荷、燕麦），配以浓郁深邃的高对比黑褐/墨玉墨色（对比度 12:1+），无论系统处于浅色还是深色外观，纸色均保持温暖明亮，字字如刀刻般清晰！
/// - 第 8 种为极客沉稳的「板岩曜石」，采用钛金暗灰纸面配以极高透亮度的纯白象牙墨色（对比度 13:1+）。
struct NotePaper: Equatable {
    struct Tone: Equatable {
        let paper: Int
        let strip: Int
        let ink: Int
    }

    let name: String
    let tone: Tone

    static let all: [NotePaper] = [
        // 1. 柠檬暖黄（经典 3M 暖阳便利贴）
        NotePaper(
            name: "柠檬",
            tone: Tone(paper: 0xFFF8B8, strip: 0xD69800, ink: 0x1A1608)
        ),
        // 2. 蜜桃暖杏
        NotePaper(
            name: "蜜桃",
            tone: Tone(paper: 0xFFEAD8, strip: 0xE06C28, ink: 0x221308)
        ),
        // 3. 樱花柔粉
        NotePaper(
            name: "樱花",
            tone: Tone(paper: 0xFFE3ED, strip: 0xDD4978, ink: 0x260A16)
        ),
        // 4. 丁香淡紫
        NotePaper(
            name: "丁香",
            tone: Tone(paper: 0xEFE5FD, strip: 0x824CF2, ink: 0x180D2E)
        ),
        // 5. 晴空天蓝
        NotePaper(
            name: "天蓝",
            tone: Tone(paper: 0xDDF0FF, strip: 0x2284E0, ink: 0x081C33)
        ),
        // 6. 薄荷青葱
        NotePaper(
            name: "薄荷",
            tone: Tone(paper: 0xD8F8E8, strip: 0x14A572, ink: 0x062417)
        ),
        // 7. 燕麦暖沙
        NotePaper(
            name: "燕麦",
            tone: Tone(paper: 0xF4ECE0, strip: 0xA68042, ink: 0x20180D)
        ),
        // 8. 钛金板岩（深色沉稳高阶纸色）
        NotePaper(
            name: "板岩",
            tone: Tone(paper: 0x2C3038, strip: 0x7E9DBA, ink: 0xF6F8FC)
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
    func tone(dark: Bool = false) -> Tone { tone }

    func paper(_ isDark: Bool = false) -> Color { Color(rgb: tone.paper) }
    func strip(_ isDark: Bool = false) -> Color { Color(rgb: tone.strip) }
    func ink(_ isDark: Bool = false) -> Color { Color(rgb: tone.ink) }

    func secondaryInk(_ isDark: Bool = false) -> Color {
        ink().opacity(0.65)
    }
    
    // AppKit 原生颜色
    func nsPaper(_ isDark: Bool = false) -> NSColor { NSColor(rgb: tone.paper) }
    func nsStrip(_ isDark: Bool = false) -> NSColor { NSColor(rgb: tone.strip) }
    func nsInk(_ isDark: Bool = false) -> NSColor { NSColor(rgb: tone.ink) }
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
