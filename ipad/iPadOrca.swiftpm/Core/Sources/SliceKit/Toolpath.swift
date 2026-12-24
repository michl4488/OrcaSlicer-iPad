// AGPL v3. Layer-local preview only. No inter-layer motion, collision
// avoidance, retraction, extrusion quantities or machine instructions.
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import OrcaCore

public struct Travel: Sendable {
    public let start, end: CGPoint
    public var lengthMM: Double { hypot(end.x - start.x, end.y - start.y) }
}

private extension SlicePath {
    var entry: CGPoint { points[0] }
    var exit: CGPoint { kind.isClosed ? entry : points[points.count - 1] }
    var flipped: SlicePath { SlicePath(kind: kind, points: points.reversed()) }
}

public struct Toolpath: Sendable {
    public let paths: [SlicePath]
    public let travels: [Travel]
    public var travelMM: Double { travels.reduce(0) { $0 + $1.lengthMM } }

    init(layer: Layer, outerFirst: Bool) {
        let groups = Dictionary(grouping: layer.paths.filter {
            $0.kind != .contour && $0.points.count >= 2
        }, by: \.kind)
        let walls: [PathKind] = outerFirst ? [.outerWall, .innerWall] : [.innerWall, .outerWall]
        var ordered = walls.flatMap { groups[$0] ?? [] }
        // Keep the solid scan order. Never turn a gap (including a hole)
        // into a material path. Top monotonic lines keep their direction.
        for kind in [PathKind.bottomShell, .internalBridge, .topShell, .solidInfill] {
            for path in groups[kind] ?? [] {
                if kind == .bottomShell, let anchor = ordered.last?.exit,
                   Travel(start: anchor, end: path.exit).lengthMM < Travel(start: anchor, end: path.entry).lengthMM {
                    ordered.append(path.flipped)
                } else {
                    ordered.append(path)
                }
            }
        }
        let waves = groups[.gyroid] ?? []
        if let anchor = ordered.last?.exit {
            ordered += Self.chain(waves, from: anchor)
        } else {
            ordered += waves
        }
        // Keep the first wall group and all fill fixed. Reorder at most
        // eight closed loops of the second kind by the original exact
        // chain solver, accounting for the transition to the first fill.
        let firstCount = groups[walls[0]]?.count ?? 0
        let secondCount = groups[walls[1]]?.count ?? 0
        if firstCount > 0 && (2...8).contains(secondCount),
           let loops = groups[walls[1]], Self.separateIslands(loops) {
            let range = firstCount..<(firstCount + secondCount)
            let group = loops
            let start = ordered[firstCount-1].exit
            let next = range.upperBound < ordered.count ? ordered[range.upperBound].entry : nil
            let candidate = Self.chain(group, from: start)
            func distance(_ order: [SlicePath]) -> Double {
                var current = start, length = 0.0
                for path in order {
                    length += Travel(start: current, end: path.entry).lengthMM
                    current = path.exit
                }
                return length + Travel(start: current, end: next ?? current).lengthMM
            }
            if distance(candidate) < distance(group) {
                ordered.replaceSubrange(range, with: candidate)
            }
        }
        paths = ordered
        travels = zip(ordered, ordered.dropFirst()).compactMap { a, b in
            a.exit == b.entry ? nil : Travel(start: a.exit, end: b.entry)
        }
    }

    // Conservative island test. Nested loops (including holes) and
    // overlapping bounds retain their original wall and fill transitions.
    private static func separateIslands(_ loops: [SlicePath]) -> Bool {
        var boxes: [CGRect] = []
        for loop in loops {
            var lo = loop.entry, hi = loop.entry
            for p in loop.points {
                lo.x = min(lo.x, p.x)
                lo.y = min(lo.y, p.y)
                hi.x = max(hi.x, p.x)
                hi.y = max(hi.y, p.y)
            }
            let box = CGRect(x: lo.x, y: lo.y, width: hi.x-lo.x, height: hi.y-lo.y)
            if boxes.contains(where: { $0.intersects(box) }) { return false }
            boxes.append(box)
        }
        return true
    }

    // Exhaustive subset search is exponential. Bound both the group size
    // and number of groups, and retain the original if their joins cost more.
    static func chain(_ waves: [SlicePath], from start: CGPoint) -> [SlicePath] {
        guard (1...64).contains(waves.count) else { return waves }
        func point(_ p: CGPoint) -> OCPoint { OCPoint(x: Float(p.x), y: Float(p.y)) }
        var result: [SlicePath] = []
        for offset in stride(from: 0, to: waves.count, by: 8) {
            let group = waves.dropFirst(offset).prefix(8)
            let endpoints = group.flatMap { [point($0.entry), point($0.exit)] }
            var steps = Array(repeating: OCStep(), count: group.count)
            guard oc_chain(endpoints, Int32(group.count), point(result.last?.exit ?? start), &steps)
            else { return waves }
            for step in steps {
                let path = waves[offset + Int(step.index)]
                result.append(step.reversed && !path.kind.isClosed ? path.flipped : path)
            }
        }
        func cost(_ paths: [SlicePath]) -> Double {
            var anchor = start, length = 0.0
            for path in paths {
                length += Travel(start: anchor, end: path.entry).lengthMM
                anchor = path.exit
            }
            return length
        }
        return cost(result) <= cost(waves) ? result : waves
    }
}
