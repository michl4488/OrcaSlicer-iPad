// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. See ../AUTHORS.md.
import Foundation

/// Millimetres in the engine, points only for spacing the screen samples.
enum PencilBrush {
    static let maxDabs = 128  // Matches IPAD_ORCA_MAX_PAINT_DABS in the staged bridge.
    static let warningThreshold = 16
    static let maxSlots = 32  // TriangleSelector.hpp, ExtruderMax

    /// Filament numbers are one-based. Zero is reserved for the eraser.
    static func filamentTint(_ state: UInt8, colors: [SIMD4<Float>]) -> SIMD4<Float>? {
        let slot = Int(state) - 1
        guard slot < maxSlots, colors.indices.contains(slot) else { return nil }
        var color = colors[slot]
        color.w = 0.85
        return color
    }

    /// Misses consume hit tests but do not use a bridge dab.
    static func remaining(dabs: Int, probes: Int) -> Int {
        max(0, min(maxDabs - dabs, 2 * maxDabs - probes))
    }

    /// Reaching the limit is valid. Only an attempted extra sample needs review.
    struct StrokeBudget {
        private(set) var probes = 0
        private(set) var exceeded = false

        mutating func beginSample(dabs: Int) -> Bool {
            guard !exceeded, PencilBrush.remaining(dabs: dabs, probes: probes) > 0 else {
                exceeded = true
                return false
            }
            probes += 1
            return true
        }
    }

    static func readout(radius: Double, remaining: Int) -> String {
        if remaining <= 0 { return "Lift now" }
        if remaining <= warningThreshold { return "Lift soon · \(remaining) left" }
        return String(format: "R %.2f mm", radius)
    }

    /// Prefer the space above the tip. Stay inside the canvas in Split View.
    static func readoutFrame(at tip: CGPoint, size: CGSize, in bounds: CGRect) -> CGRect? {
        guard size.width <= bounds.width, size.height <= bounds.height else { return nil }
        let x = min(max(bounds.minX, tip.x - size.width / 2), bounds.maxX - size.width)
        let above = tip.y - 44 - size.height
        let y = above >= bounds.minY ? above : tip.y + 44
        return CGRect(x: x, y: min(max(bounds.minY, y), bounds.maxY - size.height),
                      width: size.width, height: size.height)
    }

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

    enum Response: String, CaseIterable, Sendable {
        case light = "Light"
        case standard = "Standard"
        case firm = "Firm"

        func adjusted(_ fraction: Double) -> Double {
            switch self {
            case .light: fraction * (2 - fraction)
            case .standard: fraction
            case .firm: fraction * fraction
            }
        }
    }

    static func radius(_ base: Double, force: Double, maximum: Double,
                       response: Response = .standard) -> Double {
        guard maximum.isFinite, maximum > 0, force.isFinite, force > 0 else { return base }
        let fraction = response.adjusted(min(force / maximum, 1))
        return max(0.5, base * (0.25 + 0.75 * fraction))
    }

    /// UIKit supplies the current event as the last copy. Use the actual
    /// touch once, including its lift phase, and stop on cancellation.
    static func visitSamples<Sample>(_ current: Sample, coalesced: [Sample]?,
                                     visit: (Sample) -> Bool) {
        if let coalesced {
            for earlier in coalesced.dropLast() {
                guard visit(earlier) else { return }
            }
        }
        _ = visit(current)
    }

    static func toggleEraser(_ state: Int32, previous: Int32, limit: Int) -> Int32 {
        if state != 0 { return 0 }
        return previous > 0 && previous <= limit ? previous : 1
    }

    /// Resample fast motion in screen space, then ray-test each point.
    static func next(from start: CGPoint, toward end: CGPoint, spacing: CGFloat,
                     finishing: Bool = false) -> CGPoint? {
        let distance = hypot(end.x - start.x, end.y - start.y)
        guard distance.isFinite, spacing.isFinite, spacing > 0 else { return nil }
        // On lift, close the last partial interval once. Ignore subpoint jitter.
        if distance < spacing { return finishing && distance >= 0.5 ? end : nil }
        let step = spacing / distance
        let point = CGPoint(x: start.x + (end.x - start.x) * step,
                            y: start.y + (end.y - start.y) * step)
        return point == start ? nil : point
    }

    static func spacing(projectedRadius: CGFloat) -> CGFloat {
        guard projectedRadius.isFinite else { return 4 }
        return max(1, min(32, projectedRadius * 1.2))
    }
}

extension PencilBrush {
    /// Guided strokes are straight in the current camera view, not geodesics on the mesh.
    enum Guide: String, CaseIterable {
        case freehand = "Freehand"
        case line = "Straight line"
        case fine = "Snap every 15°"
        case diagonal = "Snap every 45°"
        case orthogonal = "Horizontal or vertical"

        static let key = "ipadOrca.pencilStrokeGuide"

        func endpoint(from start: CGPoint, to tip: CGPoint) -> CGPoint? {
            let dx = tip.x - start.x, dy = tip.y - start.y
            let length = hypot(dx, dy)
            guard length.isFinite else { return nil }
            let divisions: CGFloat
            switch self {
            case .freehand, .line: return tip
            case .fine: divisions = 12
            case .diagonal: divisions = 4
            case .orthogonal:
                return abs(dx) >= abs(dy) ? CGPoint(x: tip.x, y: start.y) : CGPoint(x: start.x, y: tip.y)
            }
            let step = CGFloat.pi / divisions
            let angle = (atan2(dy, dx) / step).rounded() * step
            return CGPoint(x: start.x + length * cos(angle), y: start.y + length * sin(angle))
        }

        /// Include both endpoints. No partial lines if a point misses or the budget runs out.
        static func trace(from start: CGPoint, to end: CGPoint, hit: (CGPoint) -> CGFloat?) -> Bool {
            let dx = end.x - start.x, dy = end.y - start.y
            let length = hypot(dx, dy)
            guard length.isFinite else { return false }
            var distance: CGFloat = 0
            var point = start
            for _ in 0..<PencilBrush.maxDabs {
                guard let spacing = hit(point), spacing.isFinite, spacing > 0 else { return false }
                if distance >= length { return true }
                distance = min(length, distance + spacing)
                if length - distance < 0.0001 { distance = length }
                point = distance == length ? end : CGPoint(x: start.x + dx * (distance / length),
                                                         y: start.y + dy * (distance / length))
            }
            return false
        }
    }
}

extension PencilBrush {
    enum DoubleTap: String, CaseIterable {
        case eraser = "Switch to eraser"
        case previous = "Previous paint tool"
        case ink = "Previous paint color or state"
        case off = "Off"
    }

    /// Keep a separate working set for each paint layer in the current session.
    struct Settings {
        var tool = Tool.brush {
            didSet { if oldValue != tool { previousTool = oldValue } }
        }
        private(set) var previousTool: Tool?
        private var brushRadius = 2.0
        private var eraserRadius: Double?
        var radius: Double {
            get { state == 0 ? (eraserRadius ?? brushRadius) : brushRadius }
            set {
                if state == 0 { eraserRadius = newValue }
                else { brushRadius = newValue }
            }
        }

        mutating func matchBrushRadius() { eraserRadius = nil }

        var response = Response.standard
        var angle = 30.0
        var state: Int32 = 1 {
            didSet {
                if state > 0 && state != ink {
                    previousInk = ink
                    ink = state
                }
            }
        }
        private(set) var ink: Int32 = 1

        private(set) var previousInk: Int32?

        mutating func selectInk(_ value: Int, limit: Int) {
            guard value > 0, value <= min(limit, PencilBrush.maxSlots) else { return }
            state = Int32(value)
        }

        mutating func cycleInk(forward: Bool, limit: Int) {
            let count = min(PencilBrush.maxSlots, limit)
            guard count > 0 else { return }
            let index = Int(ink) - 1
            selectInk((index + (forward ? 1 : count - 1)) % count + 1, limit: count)
        }

        mutating func switchInk(limit: Int) -> Bool {
            guard let previousInk, previousInk <= limit else { return false }
            state = previousInk
            return true
        }

        mutating func cycleTool(forward: Bool) {
            let tools = Tool.allCases
            guard let index = tools.firstIndex(of: tool) else { return }
            tool = tools[(index + (forward ? 1 : tools.count - 1)) % tools.count]
        }

        mutating func adjust(increase: Bool, coarse: Bool) {
            let direction = increase ? 1.0 : -1.0
            switch tool {
            case .brush:
                radius = min(20, max(0.5, radius + direction * (coarse ? 2 : 0.5)))
            case .smart:
                let range = PencilBrush.angleRange
                angle = min(range.upperBound, max(range.lowerBound, angle + direction * (coarse ? 10 : 1)))
            case .bucket, .triangle: break
            }
        }

        mutating func switchTool() -> Bool {
            guard let previousTool else { return false }
            tool = previousTool
            return true
        }

        mutating func eraseOrRestore(limit: Int) {
            state = PencilBrush.toggleEraser(state, previous: ink, limit: limit)
        }

        mutating func validateSlots(_ count: Int) {
            let maximum = min(count, PencilBrush.maxSlots)
            if ink > maximum { ink = 1 }
            if state > maximum { state = 1 }
            if let previousInk, previousInk > maximum || previousInk == ink { self.previousInk = nil }
        }
    }
}
