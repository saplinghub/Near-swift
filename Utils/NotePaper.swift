import SwiftUI

/// 便签的纸色：8 种，`Note.color` 是这张表的下标。
///
/// 每种三样颜色——纸（便签的底）、色条（纸顶上那一条、圆点的圈）、墨（纸上的字），
/// 浅色 / 深色外观各一套：浅色那套是便利贴的样子（浅纸深字），
/// 深色那套是同一色相的深纸浅字（深色外观下一块浅黄的纸太刺眼）。
///
/// 纸色是**内容的颜色**，不是强调色：不跟设置里的强调色变。
/// 这套数值移植自参考项目（他们对着 Noty 调的，墨对纸的对比度都过了 4.5:1）。
struct NotePaper: Equatable {
    /// 一套颜色（0xRRGGBB，sRGB）
    struct Tone: Equatable {
        let paper: Int
        let strip: Int
        let ink: Int
    }

    let name: String
    let light: Tone
    let dark: Tone

    /// 次要的字（「改于…」那一行、占位）用墨的这么多：再淡的话浅色那套在纸上不到 4.5:1
    static let secondaryOpacity = 0.75
    /// 做完的任务的字用墨的这么多（已经不用看的字，有意淡下去）
    static let doneOpacity = 0.5

    static let all: [NotePaper] = [
        NotePaper(
            name: "柠檬",
            light: Tone(paper: 0xFCE795, strip: 0xE0AD08, ink: 0x3A3008),
            dark: Tone(paper: 0x4A4012, strip: 0xF2C230, ink: 0xFBEFB8)),
        NotePaper(
            name: "桃",
            light: Tone(paper: 0xFBCFA6, strip: 0xE2762A, ink: 0x422413),
            dark: Tone(paper: 0x4F3320, strip: 0xF08A45, ink: 0xFCE0C6)),
        NotePaper(
            name: "玫瑰",
            light: Tone(paper: 0xFAC4D1, strip: 0xDC4570, ink: 0x40161F),
            dark: Tone(paper: 0x4E2330, strip: 0xF06A8E, ink: 0xFBD5DE)),
        NotePaper(
            name: "丁香",
            light: Tone(paper: 0xD9C7FA, strip: 0x7C4DEE, ink: 0x2A1B44),
            dark: Tone(paper: 0x35285A, strip: 0x9D7CF5, ink: 0xE6DAFC)),
        NotePaper(
            name: "天蓝",
            light: Tone(paper: 0xBEDDFA, strip: 0x2280D6, ink: 0x13293A),
            dark: Tone(paper: 0x1D3A54, strip: 0x4DA3EC, ink: 0xD3E8FB)),
        NotePaper(
            name: "薄荷",
            light: Tone(paper: 0xB4E8D0, strip: 0x0E9B6E, ink: 0x0F2E23),
            dark: Tone(paper: 0x17402F, strip: 0x2DBE8D, ink: 0xC8F0DD)),
        NotePaper(
            name: "沙",
            light: Tone(paper: 0xE3D3B4, strip: 0xA37B3C, ink: 0x372C18),
            dark: Tone(paper: 0x453A26, strip: 0xC39A58, ink: 0xEEE2CA)),
        NotePaper(
            name: "石板",
            light: Tone(paper: 0xCBD6E2, strip: 0x4E6579, ink: 0x1A242E),
            dark: Tone(paper: 0x2C3742, strip: 0x7E97AD, ink: 0xDCE4EC)),
    ]

    /// 一条便签的纸色（下标越界的夹回来，不崩）
    static func of(_ note: Note) -> NotePaper { of(color: note.color) }

    static func of(color: Int) -> NotePaper {
        all[Note.clamped(color: color)]
    }

    /// ⌘. 换纸色：在 8 种预设里轮
    static func next(after color: Int) -> Int {
        (Note.clamped(color: color) + 1) % Note.colorCount
    }
}

// MARK: - 取色

extension NotePaper {
    /// 这张纸在某套外观下实际用的三样颜色
    func tone(dark isDark: Bool) -> Tone { isDark ? dark : light }

    /// 纸（底）
    func paper(_ isDark: Bool) -> Color { Color(rgb: tone(dark: isDark).paper) }

    /// 色条（纸顶上那一条、圆点的圈）
    func strip(_ isDark: Bool) -> Color { Color(rgb: tone(dark: isDark).strip) }

    /// 墨（纸上的字）
    func ink(_ isDark: Bool) -> Color { Color(rgb: tone(dark: isDark).ink) }

    /// 次要的字（「改于…」）
    func secondaryInk(_ isDark: Bool) -> Color {
        ink(isDark).opacity(Self.secondaryOpacity)
    }
}

extension Color {
    /// 0xRRGGBB → Color（sRGB）。和 `ColorExtensions` 里那个 `init(hex: String)` 分开，参数类型不同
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
