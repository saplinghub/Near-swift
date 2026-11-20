import AppKit
import Foundation

/// 晾衣绳几何排版与避让算法：
/// 1. 屏幕顶部一根绳索，正中间断开留出刘海避让区（MacBook Notch 兼容）
/// 2. 卡片从两侧向中间对称挂载（第 1 张最左、第 2 张最右、第 3 张挨着第 1 张……）
/// 3. 面板高度随绳索物理垂度自适应
enum ClotheslineLayout {
    static let cardHeight: CGFloat = 96
    static let cardWidth: CGFloat = 135
    static let spacing: CGFloat = 12
    static let sideInset: CGFloat = 44
    static let ropeTop: CGFloat = -6
    static let loadedSagRoom: CGFloat = 1.15
    static let hangDrop: CGFloat = 6

    // 木夹子参数
    static let clipBar = CGSize(width: 5, height: 20)
    static let clipGap: CGFloat = 1.5
    static let clipRadius: CGFloat = 2
    static let clipSpringRadius: CGFloat = 4.6
    static let clipSpringWidth: CGFloat = 1.5
    static let clipCenterAboveCard: CGFloat = 4

    static let ropeWidth: CGFloat = 1.6
    static let ropeInk: Double = 0.55
    static let ropeShadowOffset: CGFloat = 2.5
    static let ropeShadowInk: Double = 0.16

    static let minimumGap: CGFloat = 240
    static let maxCards = 8
    static let shadowMargin: CGFloat = 20

    static let dropHeight: CGFloat = 26
    static let dropGravity: CGFloat = ClotheslineRope.gravity * 1.6
    static let catchDip: CGFloat = 6
    static let releaseImpulse = CGVector(dx: 8, dy: -26)
    static let leaveDrop: CGFloat = 50
    static let leaveDuration: Double = 0.22

    /// 计算绳索静止时的自然下垂度
    static func restSag(span: CGFloat) -> CGFloat {
        guard span > 0 else { return 0 }
        return min(span * 0.074 + 21, span * 0.25)
    }

    /// 面板总高度计算
    static func panelHeight(width: CGFloat) -> CGFloat {
        let span = max((width - minimumGap) / 2, 1)
        return ropeTop + restSag(span: span) * loadedSagRoom + hangDrop + cardHeight + shadowMargin
    }

    /// 面板顶部 Y 坐标
    static func top(screen: CGRect, visible: CGRect, menuBar: CGFloat) -> CGFloat {
        min(visible.maxY, screen.maxY - menuBar)
    }

    /// 菜单栏感应检测条（鼠标停留在此处呼出晾衣绳）
    static func strip(screen: CGRect, menuBar: CGFloat) -> CGRect {
        CGRect(x: screen.minX, y: screen.maxY - menuBar, width: screen.width, height: menuBar)
    }

    struct Rope: Equatable {
        var from: CGPoint
        var to: CGPoint
        var control: CGPoint
    }

    struct Plan: Equatable {
        var cards: [CGRect] = []
        var ropes: [Rope] = []
    }

    /// 生成左右两段绳索与卡片挂载静止排版
    static func plan(cardCount: Int, width: CGFloat, gap: CGFloat = minimumGap) -> Plan {
        var plan = Plan()
        let half = ((width - gap) / 2).rounded()
        guard half > sideInset else { return plan }

        // 左段与右段绳索基准线
        let leftSag = restSag(span: half)
        let rightSag = restSag(span: half)
        plan.ropes = [
            Rope(from: CGPoint(x: 0, y: ropeTop), to: CGPoint(x: half, y: ropeTop), control: CGPoint(x: half / 2, y: ropeTop + leftSag * 2)),
            Rope(from: CGPoint(x: width - half, y: ropeTop), to: CGPoint(x: width, y: ropeTop), control: CGPoint(x: width - half / 2, y: ropeTop + rightSag * 2))
        ]

        var leftCursor = sideInset
        let rightStart = width - half + 20
        var rightCursor = rightStart
        let clampedCount = min(cardCount, maxCards)

        // 连续有序排布：优先顺次排满左段绳索（从左至右），超出部分顺次排入右段绳索（从左至右）
        // 彻底根除奇偶分散左右两端导致同类项目（便签/文件）被割裂分离的问题！
        for _ in 0..<clampedCount {
            if leftCursor + cardWidth <= half - 10 {
                // 连续挂入左侧绳索
                let sag = drop(x: leftCursor + cardWidth / 2, from: 0, to: half)
                let rect = CGRect(x: leftCursor, y: ropeTop + sag + hangDrop, width: cardWidth, height: cardHeight)
                plan.cards.append(rect)
                leftCursor += cardWidth + spacing
            } else if rightCursor + cardWidth <= width - sideInset {
                // 左侧挂满后，连续挂入右侧绳索
                let sag = drop(x: rightCursor + cardWidth / 2, from: width - half, to: width)
                let rect = CGRect(x: rightCursor, y: ropeTop + sag + hangDrop, width: cardWidth, height: cardHeight)
                plan.cards.append(rect)
                rightCursor += cardWidth + spacing
            }
        }

        return plan
    }

    static func drop(x: CGFloat, from: CGFloat, to: CGFloat) -> CGFloat {
        guard to > from else { return 0 }
        let t = min(max((x - from) / (to - from), 0), 1)
        return 4 * restSag(span: to - from) * t * (1 - t)
    }
}
