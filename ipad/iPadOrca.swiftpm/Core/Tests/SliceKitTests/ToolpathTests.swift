import XCTest
@testable import SliceKit

extension SlicingTests {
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

    func testTravelPreservesOpenPathsAndHoles() throws {
        let hole = cube(Vertex(7,7,0), width: 6, height: 4).reversed()
        let model = try shells(cube(.zero, height: 4) + hole)
        var improved = false
        for i in 0..<model.count {
            let layer = try XCTUnwrap(model.layer(at: i))
            let plan = try XCTUnwrap(layer.toolpath)
            var remaining = layer.paths.filter { $0.kind != .contour }
            for path in plan.paths {
                let match = remaining.firstIndex { candidate in
                    candidate.kind == path.kind && (candidate.points == path.points ||
                        (!path.kind.isClosed && candidate.points.elementsEqual(path.points.reversed())))
                }
                remaining.remove(at: try XCTUnwrap(match))
            }
            XCTAssertTrue(remaining.isEmpty)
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
