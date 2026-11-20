import CoreGraphics
import Foundation

/// 晾衣绳物理引擎（Verlet 质点弹性绳索算法）：
/// 绳索由 34 个物理质点组成，采用 Verlet 微积分积分 + 重力 + 阻尼 + 距离约束松弛；
/// 挂在绳索上的卡片会增加对应质点的重力负载，波浪自然沿绳索向两侧传导衰减，
/// 卡片的物理偏转倾角随质点切线连线角度自然偏转摇摆。
struct ClotheslineRope: Equatable {
    struct Node: Equatable {
        var x: CGFloat
        var y: CGFloat
        var previousX: CGFloat
        var previousY: CGFloat
        var isPinned: Bool = false
        var load: CGFloat = 0

        var point: CGPoint { CGPoint(x: x, y: y) }
        var speed: CGFloat { max(abs(x - previousX), abs(y - previousY)) }
    }

    static let count = 34
    static let gravity: CGFloat = 0.5
    static let damping: CGFloat = 0.95
    static let iterations = 64
    static let sag: CGFloat = 12
    static let load: CGFloat = 2.2
    static let restSpeed: CGFloat = 0.05
    static let tick: TimeInterval = 1.0 / 60
    static let maxCatchUp = 4

    private(set) var nodes: [Node]
    private(set) var rest: CGFloat

    init(from start: CGPoint, to end: CGPoint, count: Int = ClotheslineRope.count) {
        let count = max(count, 2)
        nodes = (0..<count).map { index in
            let t = CGFloat(index) / CGFloat(count - 1)
            let x = start.x + (end.x - start.x) * t
            let y = start.y + (end.y - start.y) * t + sin(t * .pi) * Self.sag * 0.9
            return Node(
                x: x,
                y: y,
                previousX: x,
                previousY: y,
                isPinned: index == 0 || index == count - 1
            )
        }
        rest = (end.x - start.x) / CGFloat(count - 1) * (1 + Self.sag / 900)
    }

    static func steps(for elapsed: TimeInterval, carry: inout TimeInterval) -> Int {
        carry += max(elapsed, 0)
        let steps = Int(carry / tick + 0.001)
        guard steps <= maxCatchUp else {
            carry = 0
            return maxCatchUp
        }
        carry = max(carry - Double(steps) * tick, 0)
        return steps
    }

    mutating func step() {
        for index in nodes.indices where !nodes[index].isPinned {
            var node = nodes[index]
            let vx = (node.x - node.previousX) * Self.damping
            let vy = (node.y - node.previousY) * Self.damping
            node.previousX = node.x
            node.previousY = node.y
            node.x += vx
            node.y += vy + Self.gravity + Self.gravity * node.load
            nodes[index] = node
        }
        for _ in 0..<Self.iterations {
            relax()
        }
    }

    private mutating func relax() {
        for index in 0..<(nodes.count - 1) {
            let a = nodes[index]
            let b = nodes[index + 1]
            let dx = b.x - a.x
            let dy = b.y - a.y
            let distance = max((dx * dx + dy * dy).squareRoot(), 0.001)
            let share = (distance - rest) / distance * 0.5
            let ox = dx * share
            let oy = dy * share
            if !a.isPinned {
                nodes[index].x = a.x + ox
                nodes[index].y = a.y + oy
            }
            if !b.isPinned {
                nodes[index + 1].x = b.x - ox
                nodes[index + 1].y = b.y - oy
            }
        }
    }

    var isAtRest: Bool {
        nodes.allSatisfy { $0.speed < Self.restSpeed }
    }

    mutating func push(_ index: Int, dx: CGFloat = 0, dy: CGFloat) {
        guard nodes.indices.contains(index), !nodes[index].isPinned else { return }
        nodes[index].x += dx
        nodes[index].y += dy
    }

    mutating func setLoaded(_ index: Int, _ loaded: Bool) {
        guard nodes.indices.contains(index) else { return }
        nodes[index].load = loaded ? Self.load : 0
    }

    func point(_ index: Int) -> CGPoint {
        nodes[min(max(index, 0), nodes.count - 1)].point
    }

    func angle(at index: Int) -> CGFloat {
        let before = point(index - 1)
        let after = point(index + 1)
        return atan2(after.y - before.y, after.x - before.x) * 0.6
    }

    func nearest(x: CGFloat) -> Int {
        nodes.indices.min { abs(nodes[$0].x - x) < abs(nodes[$1].x - x) } ?? 0
    }

    var points: [CGPoint] {
        nodes.map(\.point)
    }
}
