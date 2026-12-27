// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. See ../AUTHORS.md.
import Foundation

/// Millimetres in the engine, points only for spacing the screen samples.
enum PencilBrush {
    static let maxDabs = 128  // Matches IPAD_ORCA_MAX_PAINT_DABS in the staged bridge.
    static let maxSlots = 32  // TriangleSelector.hpp, ExtruderMax

    enum Command: Equatable, Sendable {
        case stroke
        case fill(degrees: Double, propagate: Bool)
    }

    enum Tool: String, CaseIterable, Sendable {
        case brush = "Brush"
        case smart = "Smart fill"
        case bucket = "Bucket fill"
        case triangle = "Triangle"

        // Zero selects the bridge's bucket path. Never send it as a smart angle.
        func command(samples: Int, angle: Double) -> Command? {
            guard samples > 0, samples <= PencilBrush.maxDabs else { return nil }
            if self == .brush { return .stroke }
            guard samples == 1 else { return nil }
            if self == .smart {
                guard PencilBrush.angleRange.contains(angle) else { return nil }
                return .fill(degrees: angle, propagate: false)
            }
            return .fill(degrees: 0, propagate: self == .bucket)
        }
    }

    static let angleRange = 1.0...90.0

    static func isTap(from start: CGPoint, to end: CGPoint) -> Bool {
        hypot(end.x - start.x, end.y - start.y) <= 8
    }

    static func radius(_ base: Double, force: Double, maximum: Double) -> Double {
        guard maximum.isFinite, maximum > 0, force.isFinite, force > 0 else { return base }
        return max(0.5, base * (0.25 + 0.75 * min(force / maximum, 1)))
    }

    static func toggleEraser(_ state: Int32, previous: Int32, limit: Int) -> Int32 {
        if state != 0 { return 0 }
        return previous > 0 && previous <= limit ? previous : 1
    }

    /// Resample fast motion in screen space, then ray-test each point.
    static func next(from start: CGPoint, toward end: CGPoint, spacing: CGFloat) -> CGPoint? {
        let distance = hypot(end.x - start.x, end.y - start.y)
        guard distance.isFinite, spacing > 0, distance >= spacing else { return nil }
        let step = spacing / distance
        return CGPoint(x: start.x + (end.x - start.x) * step,
                       y: start.y + (end.y - start.y) * step)
    }

    static func spacing(projectedRadius: CGFloat) -> CGFloat {
        guard projectedRadius.isFinite else { return 4 }
        return max(1, min(32, projectedRadius * 1.2))
    }
}
