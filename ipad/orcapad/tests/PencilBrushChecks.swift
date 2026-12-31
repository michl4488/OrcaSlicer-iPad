// SPDX-License-Identifier: AGPL-3.0-only
#if canImport(CoreGraphics)
import CoreGraphics
#endif

let pressures = [0.01, 0.25, 0.5, 0.75, 1.0, 1.5]
let sizes = pressures.map { PencilBrush.radius(8, force: $0, maximum: 1) }
precondition(sizes == sizes.sorted() && sizes[2] == 5 && sizes[4] == 8 && sizes[5] == 8)
precondition(PencilBrush.radius(0.5, force: 0.1, maximum: 2) == 0.5)
for value in [Double.nan, .infinity, -1, 0] {
    precondition(PencilBrush.radius(4, force: value, maximum: 1) == 4)
    precondition(PencilBrush.radius(4, force: 1, maximum: value) == 4)
}
for slot in 1...PencilBrush.maxSlots {
    let brush = Int32(slot)
    precondition(PencilBrush.toggleEraser(brush, previous: 1, limit: slot) == 0)
    precondition(PencilBrush.toggleEraser(0, previous: brush, limit: slot) == brush)
}
precondition(PencilBrush.toggleEraser(0, previous: 7, limit: 3) == 1)
precondition(PencilBrush.spacing(projectedRadius: 0) == 1)
precondition(PencilBrush.spacing(projectedRadius: 10) == 12)
precondition(PencilBrush.spacing(projectedRadius: .infinity) == 4)
precondition(PencilBrush.spacing(projectedRadius: 500) == 32)

let end = CGPoint(x: 30, y: 40)
let midpoint = PencilBrush.next(from: .zero, toward: end, spacing: 25)
precondition(midpoint == CGPoint(x: 15, y: 20))
precondition(PencilBrush.next(from: end, toward: .zero, spacing: 50) == .zero)
precondition(PencilBrush.next(from: end, toward: .zero, spacing: 51) == nil)
precondition(PencilBrush.next(from: end, toward: end, spacing: 0) == nil)
// A short final leg can be almost 32 points with a large projected brush.
let lastLeg = CGPoint(x: 18, y: 24)
precondition(PencilBrush.next(from: .zero, toward: lastLeg, spacing: 32) == nil)
precondition(PencilBrush.next(from: .zero, toward: lastLeg, spacing: 32, finishing: true) == lastLeg)
precondition(PencilBrush.next(from: lastLeg, toward: lastLeg, spacing: 32, finishing: true) == nil)
precondition(PencilBrush.next(from: .zero, toward: CGPoint(x: 0.1, y: 0.1), spacing: 4, finishing: true) == nil)
precondition(PencilBrush.next(from: .zero, toward: end, spacing: .infinity, finishing: true) == nil)
var freehandPoints: [CGPoint] = [.zero]
while let step = PencilBrush.next(from: freehandPoints.last!, toward: end, spacing: 30, finishing: true) {
    precondition(freehandPoints.count < 3)
    freehandPoints.append(step)
}
precondition(freehandPoints == [.zero, lastLeg, end])
precondition(PencilBrush.maxDabs == 128)

// Fill modes must never send a drag as dozens of fill commands.
for tool in PencilBrush.Tool.allCases {
    precondition(tool.command(samples: 0, angle: 30) == nil)
    precondition(tool.command(samples: 129, angle: 30) == nil)
    if tool != .brush {
        precondition(tool.command(samples: 2, angle: 30) == nil)
    }
}
precondition(PencilBrush.Tool.brush.command(samples: 128, angle: 30) == .stroke)
precondition(PencilBrush.Tool.bucket.command(samples: 1, angle: 30) == .fill(degrees: 0, propagate: true))
precondition(PencilBrush.Tool.triangle.command(samples: 1, angle: 30) == .fill(degrees: 0, propagate: false))
for angle in [1.0, 30, 90] {
    precondition(PencilBrush.Tool.smart.command(samples: 1, angle: angle) == .fill(degrees: angle, propagate: false))
}
for angle in [Double.nan, .infinity, -1, 0, 91] {
    precondition(PencilBrush.Tool.smart.command(samples: 1, angle: angle) == nil)
}
precondition(PencilBrush.isTap(from: .zero, to: CGPoint(x: 0, y: 8)))
precondition(!PencilBrush.isTap(from: .zero, to: CGPoint(x: 6, y: 6)))

// Separate settings survive switching layers and a change of filament count.
var supportBrush = PencilBrush.Settings()
precondition(!supportBrush.switchTool())
supportBrush.state = 2
supportBrush.radius = 5
supportBrush.tool = .smart
supportBrush.angle = 45
supportBrush.tool = .smart
var colorBrush = PencilBrush.Settings()
colorBrush.state = 9
colorBrush.tool = .triangle
colorBrush.eraseOrRestore(limit: 9)
precondition(colorBrush.state == 0 && colorBrush.ink == 9)
colorBrush.validateSlots(3)
colorBrush.eraseOrRestore(limit: 3)
precondition(colorBrush.state == 1 && colorBrush.ink == 1)
precondition(supportBrush.state == 2 && supportBrush.ink == 2)
precondition(supportBrush.switchTool() && supportBrush.tool == .brush)
precondition(supportBrush.switchTool() && supportBrush.tool == .smart)
precondition(supportBrush.radius == 5 && supportBrush.angle == 45)
precondition(colorBrush.radius == 2 && colorBrush.angle == 30 && colorBrush.tool == .triangle)
supportBrush.eraseOrRestore(limit: 2)
supportBrush.eraseOrRestore(limit: 2)
precondition(supportBrush.state == 2)

// Response settings are independent of the layer's radius and ink.
precondition(supportBrush.response == .standard)
supportBrush.response = .light
precondition(colorBrush.response == .standard)
precondition(PencilBrush.radius(8, force: 1, maximum: 2, response: .light) == 6.5)
precondition(PencilBrush.radius(8, force: 1, maximum: 2, response: .firm) == 3.5)
for response in PencilBrush.Response.allCases {
    let curve = pressures.map { PencilBrush.radius(8, force: $0, maximum: 1, response: response) }
    precondition(curve == curve.sorted() && curve.first! >= 2 && curve.last! == 8)
    precondition(PencilBrush.radius(8, force: 0, maximum: 1, response: response) == 8)
    precondition(PencilBrush.radius(8, force: 1, maximum: .nan, response: response) == 8)
    precondition(PencilBrush.radius(0.5, force: 0.1, maximum: 1, response: response) == 0.5)
}

// The final coalesced copy is replaced by the real event. Never replay it.
func samples(_ group: [Int]?, cancelAt: Int? = nil) -> [Int] {
    var values: [Int] = []
    PencilBrush.visitSamples(3, coalesced: group) { value in
        values.append(value)
        return value != cancelAt
    }
    return values
}
precondition(samples(nil) == [3])
precondition(samples([]) == [3])
precondition(samples([3]) == [3])
precondition(samples([1, 2, 3]) == [1, 2, 3])
precondition(samples([1, 2, 3], cancelAt: 1) == [1])

// A movement outside the tap tolerance cancels fill even on a return to the start.
var stayedWithinTap = true
PencilBrush.visitSamples(CGPoint.zero, coalesced: [CGPoint(x: 9, y: 0), .zero]) { point in
    stayedWithinTap = PencilBrush.isTap(from: .zero, to: point)
    return stayedWithinTap
}
precondition(!stayedWithinTap)

// A fast turn must visit the corner instead of crossing the diagonal.
var cursor = CGPoint.zero
var trace: [CGPoint] = []
let corner = CGPoint(x: 12, y: 0)
let tip = CGPoint(x: 12, y: 12)
PencilBrush.visitSamples(tip, coalesced: [corner, tip]) { point in
    while let next = PencilBrush.next(from: cursor, toward: point, spacing: 6) {
        trace.append(next)
        cursor = next
    }
    return true
}
precondition(trace == [CGPoint(x: 6, y: 0), corner, CGPoint(x: 12, y: 6), tip])

// The live trace and committed overlay use the same one-based filament slots.
let inks: [SIMD4<Float>] = [SIMD4(0.1, 0.3, 0.7, 1), SIMD4(1, 0.6, 0.4, 1)]
precondition(PencilBrush.filamentTint(0, colors: inks) == nil)
precondition(PencilBrush.filamentTint(1, colors: inks) == SIMD4(0.1, 0.3, 0.7, 0.85))
precondition(PencilBrush.filamentTint(2, colors: inks) == SIMD4(1, 0.6, 0.4, 0.85))
precondition(PencilBrush.filamentTint(3, colors: inks) == nil)
let manyInks = Array(repeating: inks[0], count: 33)
precondition(PencilBrush.filamentTint(32, colors: manyInks) != nil)
precondition(PencilBrush.filamentTint(33, colors: manyInks) == nil)

// The stricter of the two limits controls the warning and the hard stop.
precondition(PencilBrush.remaining(dabs: 0, probes: 0) == 128)
precondition(PencilBrush.remaining(dabs: 112, probes: 120) == 16)
precondition(PencilBrush.remaining(dabs: 64, probes: 255) == 1)
precondition(PencilBrush.remaining(dabs: 128, probes: 128) == 0)
precondition(PencilBrush.remaining(dabs: 30, probes: 256) == 0)
precondition(PencilBrush.readout(radius: 3.25, remaining: 17) == "R 3.25 mm")
precondition(PencilBrush.readout(radius: 3.25, remaining: 16) == "Lift soon · 16 left")
precondition(PencilBrush.readout(radius: 3.25, remaining: 0) == "Lift now")

let canvas = CGRect(x: 8, y: 12, width: 280, height: 360)
let badge = CGSize(width: 142, height: 30)
for x in [canvas.minX, canvas.midX, canvas.maxX] {
    for y in [canvas.minY, canvas.midY, canvas.maxY] {
        let point = CGPoint(x: x, y: y)
        let frame = PencilBrush.readoutFrame(at: point, size: badge, in: canvas)!
        precondition(canvas.contains(frame) && !frame.contains(point))
    }
}
precondition(PencilBrush.readoutFrame(at: tip, size: badge, in: .zero) == nil)

// An eraser follows the brush until adjusted. It never replaces the ink radius.
var seam = PencilBrush.Settings()
seam.radius = 6
seam.state = 2
seam.eraseOrRestore(limit: 2)
precondition(seam.radius == 6 && seam.state == 0)
seam.radius = 0.5
seam.eraseOrRestore(limit: 2)
precondition(seam.radius == 6 && seam.state == 2)
seam.radius = 10
seam.eraseOrRestore(limit: 2)
precondition(seam.radius == 0.5)
var support = PencilBrush.Settings()
support.eraseOrRestore(limit: 2)
precondition(support.radius == 2)
seam.matchBrushRadius()
precondition(seam.radius == 10)
seam.eraseOrRestore(limit: 2)
seam.radius = 4
seam.eraseOrRestore(limit: 2)
precondition(seam.radius == 4)

// Lifting at the exact limit is a normal stroke. The first excess sample
// stops the rest of the batch and requires a decision before applying it.
var hits = PencilBrush.StrokeBudget()
for count in 0..<128 {
    precondition(hits.beginSample(dabs: count))
}
precondition(!hits.exceeded && hits.probes == 128)
var attempts = 0
PencilBrush.visitSamples(3, coalesced: [1, 2, 3]) { _ in
    attempts += 1
    return hits.beginSample(dabs: 128)
}
precondition(hits.exceeded && hits.probes == 128 && attempts == 1)
precondition(!hits.beginSample(dabs: 0))
var misses = PencilBrush.StrokeBudget()
for count in 0..<256 {
    precondition(misses.beginSample(dabs: count / 4))
}
precondition(!misses.exceeded && misses.probes == 256)
precondition(!misses.beginSample(dabs: 64))
precondition(misses.exceeded && misses.probes == 256)
misses = PencilBrush.StrokeBudget()
precondition(misses.beginSample(dabs: 0) && !misses.exceeded)

// Keyboard and Pencil use the same layer-local ink history.
var palette = PencilBrush.Settings()
precondition(!palette.switchInk(limit: 2))
palette.selectInk(2, limit: 2)
palette.selectInk(2, limit: 2)
palette.selectInk(3, limit: 2)
palette.selectInk(0, limit: 2)
precondition(palette.state == 2 && palette.switchInk(limit: 2) && palette.state == 1)
palette.eraseOrRestore(limit: 2)
precondition(palette.switchInk(limit: 2) && palette.state == 2)
palette.cycleInk(forward: true, limit: 2)
precondition(palette.state == 1)
palette.cycleInk(forward: false, limit: 40)
precondition(palette.state == 32)
palette.validateSlots(2)
precondition(palette.state == 1 && !palette.switchInk(limit: 2))
palette.cycleInk(forward: true, limit: 0)
precondition(palette.state == 1)
palette.adjust(increase: false, coarse: true)
precondition(palette.radius == 0.5)
palette.eraseOrRestore(limit: 2)
palette.adjust(increase: true, coarse: false)
precondition(palette.radius == 1)
palette.eraseOrRestore(limit: 2)
precondition(palette.radius == 0.5)
palette.cycleTool(forward: false)
precondition(palette.tool == .triangle)
palette.adjust(increase: true, coarse: true)
precondition(palette.radius == 0.5 && palette.angle == 30)
palette.cycleTool(forward: true)
palette.cycleTool(forward: true)
precondition(palette.tool == .smart)
palette.adjust(increase: true, coarse: true)
palette.adjust(increase: false, coarse: false)
precondition(palette.angle == 39)
palette.angle = 89
palette.adjust(increase: true, coarse: true)
precondition(palette.angle == 90)
precondition(palette.switchTool() && palette.tool == .brush)

func checkLineGuides() {
    typealias Guide = PencilBrush.Guide
    let start = CGPoint(x: 10, y: 10)
    let tip = CGPoint(x: 20, y: 11)
    precondition(Guide.line.endpoint(from: start, to: tip) == tip)
    precondition(Guide.orthogonal.endpoint(from: start, to: tip) == CGPoint(x: 20, y: 10))
    precondition(Guide.orthogonal.endpoint(from: start, to: CGPoint(x: 11, y: 2)) == CGPoint(x: 10, y: 2))
    let point = Guide.diagonal.endpoint(from: start, to: CGPoint(x: 1, y: 20))!
    precondition(abs(point.x + point.y - 20) < 1e-8)
    let fine = Guide.fine.endpoint(from: .zero, to: CGPoint(x: 10, y: 3))!
    precondition(abs(atan2(fine.y, fine.x) - CGFloat.pi / 12) < 1e-8)
    precondition(Guide.line.endpoint(from: start, to: CGPoint(x: CGFloat.nan, y: 0)) == nil)
    var points = [CGPoint]()
    let ok = Guide.trace(from: .zero, to: CGPoint(x: 10, y: 0)) { sample in
        points.append(sample)
        return sample.x < 5 ? 3 : 5
    }
    precondition(ok && points.map(\.x) == [0, 3, 6, 10])
    var taps = 0
    precondition(Guide.trace(from: tip, to: tip) { _ in taps += 1; return 4 })
    precondition(taps == 1)
    precondition(!Guide.trace(from: .zero, to: tip) { _ in nil })
    precondition(!Guide.trace(from: .zero, to: tip) { _ in .nan })
    precondition(!Guide.trace(from: .zero, to: tip) { $0.x > 3 ? nil : 1 })
    precondition(Guide.trace(from: .zero, to: CGPoint(x: 127, y: 0)) { _ in 1 })
    var probes = 0
    precondition(!Guide.trace(from: .zero, to: CGPoint(x: 128, y: 0)) { _ in probes += 1; return 1 })
    precondition(probes == PencilBrush.maxDabs)
}
checkLineGuides()
