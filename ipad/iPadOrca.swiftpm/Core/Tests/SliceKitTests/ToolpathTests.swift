import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import SliceKit

extension SlicingTests {
    func testSharedEndpointSkipsOnlyZeroLengthTravel() throws {
        let join = CGPoint(x: 2, y: 1)
        let end = CGPoint(x: 4, y: 1)
        let next = CGPoint(x: 4, y: 2)
        let paths = [
            SlicePath(kind: .topShell, points: [.zero, join]),
            SlicePath(kind: .topShell, points: [join, end]),
            SlicePath(kind: .topShell, points: [next, CGPoint(x: 6, y: 2)])
        ]
        let layer = Layer(sliceZ: 0.1, printZ: 0.2, area: 20, wallLengthMM: 0,
                          wallVolumeMM3: 0, paths: paths, outerFirst: false)
        let plan = try XCTUnwrap(layer.toolpath)
        XCTAssertEqual(plan.paths.count, 3)
        XCTAssertEqual(plan.travels.count, 1)
        XCTAssertEqual(plan.travels.first?.start, end)
        XCTAssertEqual(plan.travels.first?.end, next)
        XCTAssertEqual(plan.travelMM, 1)
    }

    func testWallOrderAndEmptyTip() throws {
        for sequence in WallSequence.allCases {
            let model = try SlicedModel(mesh: Mesh.pyramid(), printer: printer, preset: printer.defaultPreset,
                                        wallSequence: sequence)
            for i in [0, 1] {
                let plan = try XCTUnwrap(model.layer(at: i)?.toolpath)
                let outerFirst = sequence == .outerInner || (i > 0 && sequence == .innerOuterInner)
                XCTAssertEqual(plan.paths.map(\.kind), outerFirst ? [.outerWall, .innerWall] : [.innerWall, .outerWall])
                XCTAssertEqual(plan.travels.count, 1)
                XCTAssertEqual(plan.travels.first?.start, plan.paths.first?.points.first)
                XCTAssertEqual(plan.travels.first?.end, plan.paths.last?.points.first)
            }
            XCTAssertEqual(model.layer(at: 99)?.toolpath?.paths.count, 0)
            XCTAssertEqual(model.layer(at: 99)?.toolpath?.travelMM, 0)
        }
    }

    func testExactChainAgainstAllOrdersAndDirections() {
        let paths = [(5, 6), (19, 13), (4, 2), (9, 10)].map { x, y in
            SlicePath(kind: .gyroid, points: [CGPoint(x: x, y: y), CGPoint(x: y, y: x + 1)])
        }
        func minimum(_ remaining: [SlicePath], from point: CGPoint) -> Double {
            if remaining.isEmpty { return 0 }
            var best = Double.infinity
            for i in remaining.indices {
                var rest = remaining
                let path = rest.remove(at: i)
                for k in 0...1 {
                    let travel = Travel(start: point, end: path.points[k]).lengthMM
                    best = min(best, travel + minimum(rest, from: path.points[1-k]))
                }
            }
            return best
        }
        let start = CGPoint(x: 12, y: 1)
        let result = Toolpath.chain(paths, from: start)
        var point = start, cost = 0.0
        for line in result {
            cost += Travel(start: point, end: line.points[0]).lengthMM
            point = line.points[1]
        }
        XCTAssertEqual(cost, minimum(paths, from: start), accuracy: 1e-10)
        let many = Array(repeating: paths, count: 17).flatMap { $0 }
        XCTAssertEqual(Toolpath.chain(many, from: start).map(\.points), many.map(\.points))
    }

    private func assertMaterialPathsPreserved(_ layer: Layer, _ plan: Toolpath) throws {
        var remaining = layer.paths.filter { $0.kind != .contour }
        for path in plan.paths {
            let match = remaining.firstIndex { candidate in
                candidate.kind == path.kind && (candidate.points == path.points ||
                    ((path.kind == .gyroid || path.kind == .bottomShell) &&
                     candidate.points.elementsEqual(path.points.reversed())))
            }
            remaining.remove(at: try XCTUnwrap(match))
        }
        XCTAssertTrue(remaining.isEmpty)
    }

    func testBridgeAndGyroidOnSeparateIslandsWithThroughHole() throws {
        let hole = cube(Vertex(7,7,0), width: 6, height: 4).reversed()
        let model = try shells(cube(.zero, height: 4) + Array(hole) + cube(Vertex(25,0,0), height: 6))
        let layer = try XCTUnwrap(model.layer(at: 15))
        let plan = try XCTUnwrap(layer.toolpath)
        try assertMaterialPathsPreserved(layer, plan)
        XCTAssertTrue(plan.paths.contains { $0.kind == .internalBridge })
        XCTAssertTrue(plan.paths.contains { $0.kind == .gyroid })

        // All material stays on one island per path. Bridge passes must
        // split at the hole even when their endpoints lie outside it.
        for path in plan.paths {
            XCTAssertTrue(path.points.allSatisfy { $0.x <= 20 } || path.points.allSatisfy { $0.x >= 25 })
            if path.kind != .internalBridge { continue }
            XCTAssertEqual(path.points.count, 2)
            let p = try XCTUnwrap(path.points.first)
            let q = try XCTUnwrap(path.points.last)
            let dx = q.x - p.x, dy = q.y - p.y
            let t = min(1, max(0, ((10-p.x)*dx + (10-p.y)*dy) / (dx*dx + dy*dy)))
            XCTAssertGreaterThanOrEqual(hypot(p.x+t*dx-10, p.y+t*dy-10), 4.014)
        }

        // Every discontinuity, including the jump between islands, must
        // be represented exactly once and only as a travel move.
        var moves = plan.travels.makeIterator()
        for (a, b) in zip(plan.paths, plan.paths.dropFirst()) {
            let exit = try XCTUnwrap(a.kind.isClosed ? a.points.first : a.points.last)
            let entry = try XCTUnwrap(b.points.first)
            if exit != entry {
                let move = try XCTUnwrap(moves.next())
                XCTAssertEqual(move.start, exit)
                XCTAssertEqual(move.end, entry)
            }
        }
        XCTAssertNil(moves.next())
        XCTAssertTrue(plan.travels.contains { ($0.start.x < 22) != ($0.end.x < 22) })
    }

    func testGyroidLookaheadKeepsAlignedSeamsAndReducesTotalTravel() throws {
        for sequence in WallSequence.allCases {
            let model = try SlicedModel(mesh: Mesh(cube(.zero, height: 6.06)), printer: printer,
                preset: printer.defaultPreset, preciseZHeight: true, wallSequence: sequence,
                gyroidPercent: 15, solidShells: true)
            var baseline = MotionSummary(), planned = MotionSummary()
            for i in 0..<model.count {
                var layer = try XCTUnwrap(model.layer(at: i))
                let route = try XCTUnwrap(layer.toolpath)
                let next = model.layer(at: i+1)?.toolpath
                XCTAssertEqual(layer.nextWallEntry, next?.paths.first?.points.first)
                if let next { XCTAssertEqual(layer.nextPrintRise, next.printZ - layer.printZ) }
                try assertMaterialPathsPreserved(layer, route)
                layer.nextWallEntry = nil
                let raw = try XCTUnwrap(layer.toolpath)
                XCTAssertEqual(raw.paths.filter { $0.kind != .gyroid }.map(\.points),
                               route.paths.filter { $0.kind != .gyroid }.map(\.points))
                _ = try baseline.append(raw)
                _ = try planned.append(route)
            }
            XCTAssertEqual(baseline.materialMM, planned.materialMM, accuracy: 1e-7)
            XCTAssertLessThan(planned.travelMM, baseline.travelMM)
        }
    }

    func testLongChainLookaheadConservesAllStrokes() {
        let waves = (0..<64).map { i in
            SlicePath(kind: .gyroid, points: [CGPoint(x: (i*17)%64, y: 0), CGPoint(x: (i*17)%64, y: 2)])
        }
        let end = CGPoint(x: 63, y: 0)
        let route = Toolpath.chain(waves, from: .zero, toward: end, rise: 0.2)
        XCTAssertEqual(route.count, 64)
        for (i, path) in route.enumerated() {
            XCTAssertEqual(path.points.first?.x, CGFloat(i))
            XCTAssertEqual(path.points.last?.x, CGFloat(i))
            XCTAssertEqual(path.points.first?.y, i.isMultiple(of: 2) ? 0 : 2)
        }
        let tooMany = waves + [waves[0]]
        XCTAssertEqual(Toolpath.chain(tooMany, from: .zero, toward: end).map(\.points), tooMany.map(\.points))
    }

    func testTravelPreservesOpenPathsAndHoles() throws {
        let hole = cube(Vertex(7,7,0), width: 6, height: 4).reversed()
        let model = try shells(cube(.zero, height: 4) + hole)
        var improved = false
        for i in 0..<model.count {
            let layer = try XCTUnwrap(model.layer(at: i))
            let plan = try XCTUnwrap(layer.toolpath)
            try assertMaterialPathsPreserved(layer, plan)
            let raw = layer.paths.filter { $0.kind == .gyroid }
            if raw.isEmpty { continue }
            let ordered = plan.paths.filter { $0.kind == .gyroid }
            let previous = try XCTUnwrap(plan.paths.last { $0.kind != .gyroid })
            let anchor = try XCTUnwrap(previous.kind.isClosed ? previous.points.first : previous.points.last)
            func distance(_ paths: [SlicePath]) -> Double {
                var p = anchor, total = 0.0
                for path in paths {
                    total += Travel(start: p, end: path.points.first!).lengthMM
                    p = path.points.last!
                }
                return total
            }
            XCTAssertLessThanOrEqual(distance(ordered), distance(raw))
            if distance(ordered) < distance(raw) { improved = true }
        }
        XCTAssertTrue(improved)
    }
}
