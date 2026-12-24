import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import SliceKit

final class SlicingTests: XCTestCase {
    let printer = a1Printers[1]
    func cube(_ origin: Vertex, width: Double = 20, height: Double = 20) -> [Vertex] {
        let v = [Vertex(0,0,0), Vertex(width,0,0), Vertex(width,width,0), Vertex(0,width,0),
                 Vertex(0,0,height), Vertex(width,0,height), Vertex(width,width,height), Vertex(0,width,height)]
        return [0,2,1, 0,3,2, 4,5,6, 4,6,7, 0,1,5, 0,5,4, 1,2,6, 1,6,5,
                2,3,7, 2,7,6, 3,0,4, 3,4,7].map { v[$0] + origin }
    }

    func slice(_ vertices: [Vertex]) throws -> SlicedModel {
        try SlicedModel(mesh: Mesh(vertices), printer: printer, preset: printer.defaultPreset)
    }

    func testPyramidAllLayers() throws {
        let job = try SlicedModel(mesh: Mesh.pyramid(), printer: printer, preset: printer.defaultPreset)
        XCTAssertEqual(job.count, 100)
        XCTAssertNil(job.layer(at: -1))
        XCTAssertNil(job.layer(at: 100))
        for i in 0..<100 {
            let layer = try XCTUnwrap(job.layer(at: i))
            let z = 0.1 + Double(i)*0.2
            XCTAssertEqual(layer.sliceZ, z, accuracy: 0.000002)
            XCTAssertEqual(layer.printZ, z+0.1, accuracy: 0.000002)
            XCTAssertEqual(layer.area, (20-z)*(20-z), accuracy: 0.0001)
            let contour = try XCTUnwrap(layer.paths.first)
            XCTAssertEqual(contour.kind, .contour)
            XCTAssertEqual(contour.points.count, 4)
            for p in contour.points {
                XCTAssertEqual(abs(p.x-10), (20-z)/2, accuracy: 0.00001)
                XCTAssertEqual(abs(p.y-10), (20-z)/2, accuracy: 0.00001)
            }
        }
        XCTAssertEqual(job.layer(at: 99)?.paths.count, 1) // narrower than a wall
    }

    func testWallOffsetsAndTranslation() throws {
        let job = try slice(cube(Vertex(-20, 200, -2.75)))
        let first = try XCTUnwrap(job.layer(at: 0))
        XCTAssertEqual(first.paths.map(\.kind), [.contour,.outerWall,.innerWall])
        XCTAssertEqual(first.paths.map { $0.points.count }, [4,4,4])
        XCTAssertEqual(first.area, 400, accuracy: 0.00001)
        XCTAssertEqual(first.paths[1].points.map(\.x).min()!, 0.25, accuracy: 1e-5)
        let second = try XCTUnwrap(job.layer(at: 1))
        XCTAssertEqual(second.paths[1].points.map(\.x).min()!, 0.21, accuracy: 1e-5)
        XCTAssertEqual(second.paths[2].points.map(\.x).min()!, 0.21+0.435, accuracy: 1e-5)
    }

    func testPreciseWallSequenceAndFallback() throws {
        let mesh = try Mesh(cube(.zero, height: 1))
        for order in WallSequence.allCases {
            for precise in [false, true] {
                let job = try SlicedModel(mesh: mesh, printer: printer, preset: printer.defaultPreset,
                                          preciseWall: precise, wallSequence: order)
                let layer = try XCTUnwrap(job.layer(at: 1))
                let outer = try XCTUnwrap(layer.paths[1].points.map(\.x).min())
                let inner = try XCTUnwrap(layer.paths[2].points.map(\.x).min())
                // Classic PerimeterGenerator, 0.42/0.45 widths at 0.20 mm height.
                let gap = precise && order == .innerOuter ? 0.435 : 0.392079
                XCTAssertEqual(outer, 0.21, accuracy: 1e-7)
                XCTAssertEqual(inner - outer, gap, accuracy: 1e-7)
                XCTAssertEqual(layer.wallLengthMM, 8 * (19.58 - gap), accuracy: 1e-6)
            }
        }
    }

    func testSecondWallClearance() throws {
        // At 0.2 mm, minimum inner spacing is 60% of 0.407079 mm.
        // Classic first gap changes with Precise wall. The first layer
        // instead has two 0.50 mm lines and a 0.457079 mm flow spacing.
        for (index, precise, limit) in [(1, true, 1.534247), (1, false, 1.448405),
                                       (0, true, 1.774247)] {
            for delta in [-0.001, 0.001] {
                let width = limit + delta
                let mesh = try Mesh(cube(.zero, width: 1, height: 1).map { $0 * Vertex(width, 10, 1) })
                let model = try SlicedModel(mesh: mesh, printer: printer, preset: printer.defaultPreset,
                                            preciseWall: precise)
                let layer = try XCTUnwrap(model.layer(at: index))
                XCTAssertEqual(layer.paths.filter { $0.kind == .outerWall }.count, 1)
                XCTAssertEqual(layer.paths.filter { $0.kind == .innerWall }.count, delta > 0 ? 1 : 0)
                let outer = index == 0 ? 0.50 : 0.42
                let gap = index == 0 ? 0.50 : (precise ? 0.435 : 0.392079)
                let perimeter = 2 * (width + 10 - 2 * outer)
                let inner = delta > 0 ? perimeter - 8 * gap : 0
                XCTAssertEqual(layer.wallLengthMM, perimeter + inner, accuracy: 1e-5)
                let bead = { (w: Double) in (w - 0.2) * 0.2 + Double.pi * 0.01 }
                let volume = perimeter * bead(outer) + inner * bead(index == 0 ? 0.50 : 0.45)
                XCTAssertEqual(layer.wallVolumeMM3, volume, accuracy: 1e-5)
            }
        }
    }

    func gyroid(_ vertices: [Vertex], density: Int = 15) throws -> SlicedModel {
        try SlicedModel(mesh: Mesh(vertices), printer: printer, preset: printer.defaultPreset,
                        gyroidPercent: density)
    }

    func shells(_ vertices: [Vertex], density: Int = 15, precise: Bool = false) throws -> SlicedModel {
        try SlicedModel(mesh: Mesh(vertices), printer: printer, preset: printer.defaultPreset,
                        preciseZHeight: precise, gyroidPercent: density, solidShells: true)
    }

    func testSolidShellsAndSpacing() throws {
        let model = try shells(cube(.zero, height: 4))
        for i in 0..<20 {
            let layer = try XCTUnwrap(model.layer(at: i))
            let bottom = layer.paths.filter { $0.kind == .bottomShell }
            let top = layer.paths.filter { $0.kind == .topShell }
            XCTAssertEqual(!bottom.isEmpty, i < 3)
            XCTAssertEqual(!top.isEmpty, i >= 16)
            XCTAssertEqual(layer.paths.contains { $0.kind == .solidInfill }, i == 14)
            XCTAssertEqual(layer.paths.contains { $0.kind == .internalBridge }, i == 15)
            XCTAssertEqual(layer.paths.contains { $0.kind == .gyroid }, (3..<15).contains(i))
            let paths = bottom + top
            var rows: [[CGPoint]] = []
            for path in paths {
                XCTAssertTrue(path.points.count.isMultiple(of: 2))
                for j in stride(from: 0, to: path.points.count - 1, by: 2) {
                    rows.append([path.points[j], path.points[j+1]])
                    if j > 0 {
                        let a = path.points[j-1], b = path.points[j]
                        XCTAssertTrue(abs(a.x-b.x) < 0.00001 || abs(a.y-b.y) < 0.00001)
                        XCTAssertLessThan(hypot(a.x-b.x, a.y-b.y), 0.8)
                    }
                }
            }
            if rows.isEmpty { continue }
            let sign: CGFloat = i.isMultiple(of: 2) ? 1 : -1
            let nominal: CGFloat = (i == 0 ? 0.50 : 0.42) - 0.2 * (1 - .pi / 4)
            let internalInset: CGFloat = 0.645 + 0.425 * (nominal + 0.03) + 0.425 * nominal
            let lower: CGFloat = i == 0 ? 0.825 + 0.75 * nominal : (i == 19 ? 0.21 + 0.30 * nominal : internalInset)
            let span = (20 - 2 * lower) * sqrt(2.0)
            let intervals = floor(span / nominal)
            XCTAssertEqual(rows.count, Int(intervals))
            var previous: CGFloat?
            if i < 19 { XCTAssertLessThan(paths.count, rows.count) }
            if i == 19 { XCTAssertEqual(paths.count, rows.count) }
            for (j, row) in rows.enumerated() {
                let p = row[0], q = row[1]
                for v in [p.x, p.y, q.x, q.y] {
                    XCTAssertTrue(v >= lower - 0.00001 && v <= 20 - lower + 0.00001)
                }
                let forward = j.isMultiple(of: 2) != (i == 19)
                XCTAssertEqual(q.y > p.y, forward)
                XCTAssertEqual(q.x - p.x, sign * (q.y - p.y), accuracy: 0.00001)
                let position = (p.x - sign * p.y) / sqrt(2.0)
                if let previous {
                    XCTAssertEqual(position - previous, (i == 19 ? -span : span) / intervals, accuracy: 0.00001)
                }
                previous = position
            }
        }
    }

    func testBridgeOverGyroidAndSingleTopWall() throws {
        let model = try shells(cube(.zero, height: 20))
        let top = try XCTUnwrap(model.layer(at: 99))
        XCTAssertEqual(top.paths.filter { $0.kind.isClosed }.map(\.kind), [.contour, .outerWall])
        XCTAssertEqual(top.wallLengthMM, 78.32, accuracy: 0.001)
        XCTAssertTrue(try XCTUnwrap(model.layer(at: 98)).paths.contains { $0.kind == .innerWall })
        let rows = try XCTUnwrap(model.layer(at: 95)).paths.filter { $0.kind == .internalBridge }
        let row = try XCTUnwrap(rows.first)
        XCTAssertFalse(row.kind.isClosed)
        let p = try XCTUnwrap(row.points.first)
        let q = try XCTUnwrap(row.points.dropFirst().first)
        let angle = atan2(q.y - p.y, q.x - p.x) * 180 / CGFloat.pi
        XCTAssertEqual(angle < 0 ? angle + 180 : angle, 124.1, accuracy: 1.0)
    }

    func testStepBridgeProjectsContinuingWall() throws {
        // Extrude the L-shaped profile used by desktop_compare.py along Y.
        let front = [Vertex(0,0,0), Vertex(20,0,0), Vertex(20,0,10),
                     Vertex(10,0,10), Vertex(10,0,20), Vertex(0,0,20)]
        let back = front.map { $0 + Vertex(0,20,0) }
        let faces = [0,1,3, 1,2,3, 0,3,5, 3,4,5]
        var vertices = faces.map { front[$0] } + faces.reversed().map { back[$0] }
        for i in front.indices {
            let j = (i + 1) % front.count
            vertices += [front[i], back[i], back[j], front[i], back[j], front[j]]
        }
        let model = try shells(vertices)
        let layer = try XCTUnwrap(model.layer(at: 45))
        let rows = layer.paths.filter { $0.kind == .internalBridge }
        let waves = layer.paths.filter { $0.kind == .gyroid }
        let leftEdge = try XCTUnwrap(rows.flatMap(\.points).map(\.x).min())
        let rightEdge = try XCTUnwrap(waves.flatMap(\.points).map(\.x).max())
        // Bridge passes reach into the lower Gyroid, so the X ranges
        // overlap even though no same-layer segments intersect.
        XCTAssertLessThan(leftEdge, 8)
        XCTAssertGreaterThan(rightEdge, leftEdge)
        let below = try XCTUnwrap(model.layer(at: 44)).paths.filter { $0.kind == .gyroid }
        func crosses(_ line: SlicePath, _ others: [SlicePath]) -> Bool {
            func side(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) -> CGFloat {
                (b.x-a.x)*(c.y-a.y) - (b.y-a.y)*(c.x-a.x)
            }
            for (a,b) in zip(line.points, line.points.dropFirst()) {
                for other in others {
                    for (u,v) in zip(other.points, other.points.dropFirst()) {
                        if side(a,b,u)*side(a,b,v) < 0 && side(u,v,a)*side(u,v,b) < 0 { return true }
                    }
                }
            }
            return false
        }
        for row in rows {
            XCTAssertFalse(crosses(row, waves))
            if row.points.contains(where: { $0.x < 9.13 }) { XCTAssertTrue(crosses(row, below)) }
        }
        // OrcaSlicer 2.5.4, A1 Standard, 15% Gyroid, Z = 9.2 mm.
        let row = try XCTUnwrap(rows.first)
        let a = try XCTUnwrap(row.points.first)
        let b = try XCTUnwrap(row.points.last)
        let angle = atan2(b.y - a.y, b.x - a.x) * 180 / CGFloat.pi
        XCTAssertEqual(angle < 0 ? angle + 180 : angle, 53.1, accuracy: 2)
        for i in [44, 46] {
            XCTAssertFalse(try XCTUnwrap(model.layer(at: i)).paths.contains { $0.kind == .internalBridge })
        }
    }

    func testInternalBridgeStaysOnTheLowerIsland() throws {
        let model = try shells(cube(.zero, height: 4) + cube(Vertex(25,0,0), height: 6))
        let layer = try XCTUnwrap(model.layer(at: 15))
        let bridges = layer.paths.filter { $0.kind == .internalBridge }
        let waves = layer.paths.filter { $0.kind == .gyroid }
        XCTAssertFalse(bridges.isEmpty)
        XCTAssertFalse(waves.isEmpty)
        XCTAssertTrue(bridges.flatMap(\.points).allSatisfy { $0.x < 20 })
        XCTAssertTrue(waves.flatMap(\.points).allSatisfy { $0.x > 25 })
        XCTAssertFalse(try XCTUnwrap(model.layer(at: 16)).paths.contains { $0.kind == .internalBridge })
    }

    func testShellsSurviveZeroInfillAndDoNotDoubleFillThinParts() throws {
        let model = try shells(cube(.zero, height: 0.6), density: 0)
        XCTAssertEqual(model.count, 3)
        for i in 0..<model.count {
            let layer = try XCTUnwrap(model.layer(at: i))
            let kinds = Set(layer.paths.filter { !$0.kind.isClosed }.map(\.kind))
            XCTAssertEqual(kinds, [i == 0 ? .bottomShell : .topShell])
        }
        let tall = try shells(cube(.zero, height: 4), density: 0)
        XCTAssertTrue(try XCTUnwrap(tall.layer(at: 8)).paths.allSatisfy { $0.kind.isClosed })
        XCTAssertFalse(try XCTUnwrap(tall.layer(at: 15)).paths.contains { $0.kind == .internalBridge })
        XCTAssertTrue(try XCTUnwrap(tall.layer(at: 19)).paths.contains { $0.kind == .topShell })
        let shorter = try shells(cube(.zero, height: 3.94), density: 0, precise: true)
        // The last five layers cover only 0.94 mm. Include one more for the 1 mm roof.
        XCTAssertTrue(try XCTUnwrap(shorter.layer(at: 14)).paths.contains { $0.kind == .topShell })
        XCTAssertFalse(try XCTUnwrap(shorter.layer(at: 13)).paths.contains { $0.kind == .topShell })
    }

    // Clip each segment against both slabs. Endpoints alone cannot
    // detect a chord that cuts a corner of the hole.
    private func enters(_ hole: CGRect, _ a: CGPoint, _ b: CGPoint) -> Bool {
        var low: CGFloat = 0, high: CGFloat = 1
        for (start, delta, lo, hi) in [(a.x,b.x-a.x,hole.minX,hole.maxX),
                                       (a.y,b.y-a.y,hole.minY,hole.maxY)] {
            if delta == 0 {
                if start < lo || start > hi { return false }
                continue
            }
            let u = (lo-start)/delta, v = (hi-start)/delta
            low = max(low, min(u,v))
            high = min(high, max(u,v))
        }
        return low <= high
    }

    func testStaggeredVoidsStayClearAcrossSplitsAndMerges() throws {
        let holes = [CGRect(x: 3, y: 5, width: 4, height: 4),
                     CGRect(x: 11, y: 10, width: 5, height: 5)]
        var vertices = cube(.zero, height: 4)
        for hole in holes {
            let corner = Vertex(Double(hole.minX), Double(hole.minY), 0)
            vertices += cube(corner, width: Double(hole.width), height: 4).reversed()
        }
        let job = try shells(vertices)
        var turns = Set<PathKind>()
        for i in 0..<job.count {
            let layer = try XCTUnwrap(job.layer(at: i))
            for path in layer.paths where [.bottomShell, .topShell, .internalBridge].contains(path.kind) {
                for (j, pair) in zip(path.points, path.points.dropFirst()).enumerated() {
                    let (a,b) = pair
                    for hole in holes { XCTAssertFalse(enters(hole, a, b)) }
                    if !j.isMultiple(of: 2) {
                        turns.insert(path.kind)
                        XCTAssertLessThan(hypot(b.x-a.x, b.y-a.y), 1.0)
                        XCTAssertTrue(abs(a.x-b.x) < 0.00001 || abs(a.y-b.y) < 0.00001)
                    }
                }
            }
        }
        XCTAssertEqual(turns, [.bottomShell, .topShell, .internalBridge])
    }

    func testSolidShellsRespectHolesAndLocalRoofs() throws {
        let hole = cube(Vertex(7,7,0), width: 6, height: 4).reversed()
        let hollow = try shells(cube(.zero, height: 4) + hole)
        for i in [0, 1, 2, 15, 16, 17, 18, 19] {
            let rows = try XCTUnwrap(hollow.layer(at: i)).paths.filter { !$0.kind.isClosed }
            XCTAssertFalse(rows.isEmpty)
            let minimumRadius: CGFloat = i == 0 ? 4.1677 : (i == 15 ? 4.014 : (i == 19 ? 3.3230 : 3.978))
            if i == 19 { XCTAssertTrue(rows.allSatisfy { $0.points.count == 2 }) }
            else { XCTAssertTrue(rows.contains { $0.points.count > 2 }) }
            for row in rows {
                for (p,q) in zip(row.points, row.points.dropFirst()) {
                    // Check every stroke and turn, including the square corners.
                    let dx = q.x - p.x, dy = q.y - p.y
                    let t = min(1, max(0, ((10-p.x)*dx + (10-p.y)*dy) / (dx*dx + dy*dy)))
                    XCTAssertGreaterThanOrEqual(hypot(p.x+t*dx-10, p.y+t*dy-10), minimumRadius)
                    XCTAssertFalse(enters(CGRect(x: 7, y: 7, width: 6, height: 6), p, q))
                }
            }
        }
        let step = try shells(cube(.zero, height: 2) + cube(Vertex(5,5,2), width: 10, height: 2))
        let ledge = try XCTUnwrap(step.layer(at: 9))
        let roof = ledge.paths.filter { $0.kind == .topShell }
        let sparse = ledge.paths.filter { $0.kind == .gyroid }
        XCTAssertFalse(roof.isEmpty)
        XCTAssertFalse(sparse.isEmpty)
        for line in sparse {
            XCTAssertTrue(line.points.allSatisfy { (5...15).contains($0.x) && (5...15).contains($0.y) })
        }
        for row in roof {
            for (p,q) in zip(row.points, row.points.dropFirst()) {
                XCTAssertFalse((5.001...14.999).contains((p.x+q.x)/2) && (5.001...14.999).contains((p.y+q.y)/2))
            }
        }
    }

    func testSlopedShellAndSparseTransition() throws {
        // Desktop A1 reference: mixed layers 4...68, fully dense from
        // layer 69 to 88, no infill above the last concentric tip path.
        let model = try shells(Mesh.pyramid().points)
        for n in 4...100 {
            let layer = try XCTUnwrap(model.layer(at: n-1))
            let solid = layer.paths.filter { $0.kind == .solidInfill || $0.kind == .internalBridge }
            XCTAssertEqual(layer.paths.contains { $0.kind == .internalBridge }, n == 69)
            let sparse = layer.paths.filter { $0.kind == .gyroid }
            XCTAssertEqual(!solid.isEmpty, n <= 88, "Layer \(n)")
            XCTAssertEqual(!sparse.isEmpty, n <= 68, "Layer \(n)")
            if n <= 68 {
                let loop = try XCTUnwrap(solid.first?.points)
                XCTAssertEqual(solid.count, 1)
                XCTAssertEqual(loop.first, loop.last)
                let halfSide = (20 - layer.sliceZ) / 2
                for p in loop {
                    let inset = halfSide - max(abs(p.x-10), abs(p.y-10))
                    XCTAssertEqual(inset, 1.059, accuracy: 0.003)
                }
                let radius = try XCTUnwrap(sparse.flatMap(\.points).map { max(abs($0.x-10), abs($0.y-10)) }.max())
                XCTAssertGreaterThanOrEqual(halfSide - radius, 1.472 - 0.001)
                if n == 4 || n == 68 {
                    XCTAssertEqual(halfSide - radius, 1.472, accuracy: 0.001)
                }
            }
        }
    }

    func testSlopedShellStaysLocalWithoutSparseFill() throws {
        let vertices = try Mesh.pyramid().points + cube(Vertex(25,0,0))
        let model = try shells(vertices, density: 0)
        let layer = try XCTUnwrap(model.layer(at: 49))
        XCTAssertFalse(layer.paths.contains { $0.kind == .gyroid })
        let solids = layer.paths.filter { $0.kind == .solidInfill }
        XCTAssertEqual(solids.count, 1)
        XCTAssertTrue(solids.flatMap(\.points).allSatisfy { $0.x < 20 })
        // A sparse-only request still respects the space reserved for the shell.
        let sparseOnly = try gyroid(vertices)
        let preview = try XCTUnwrap(sparseOnly.layer(at: 49))
        XCTAssertFalse(preview.paths.contains { $0.kind == .solidInfill })
        let points = preview.paths.filter { $0.kind == .gyroid }.flatMap(\.points)
        XCTAssertTrue(points.contains { $0.x < 20 })
        XCTAssertTrue(points.contains { $0.x > 25 })
        for p in points where p.x < 20 {
            XCTAssertLessThanOrEqual(max(abs(p.x-10), abs(p.y-10)), 3.579)
        }
    }

    func testGyroidDensityAndShells() throws {
        let vertices = cube(.zero, height: 4)
        let empty = try gyroid(vertices, density: 0)
        let model = try gyroid(vertices)
        let dense = try gyroid(vertices, density: 40)
        XCTAssertThrowsError(try gyroid(vertices, density: -1))
        XCTAssertThrowsError(try gyroid(vertices, density: 41))
        XCTAssertThrowsError(try SlicedModel(mesh: Mesh(vertices), printer: a1Printers[0],
                                             preset: a1Printers[0].defaultPreset, gyroidPercent: 15))
        // Joining adjacent waves changes path count independently of density.
        func length(_ paths: [SlicePath]) -> Double {
            var total = 0.0
            for line in paths where line.kind == .gyroid {
                for (a,b) in zip(line.points, line.points.dropFirst()) {
                    total += hypot(a.x-b.x, a.y-b.y)
                }
            }
            return total
        }
        var sparseLength = 0.0, denseLength = 0.0
        for i in 0..<model.count {
            let layer = try XCTUnwrap(model.layer(at: i))
            let baseline = try XCTUnwrap(empty.layer(at: i))
            let lines = layer.paths.filter { $0.kind == .gyroid }
            XCTAssertFalse(baseline.paths.contains { $0.kind == .gyroid })
            XCTAssertEqual(layer.wallLengthMM, baseline.wallLengthMM)
            XCTAssertEqual(layer.wallVolumeMM3, baseline.wallVolumeMM3)
            XCTAssertEqual(!lines.isEmpty, (3..<15).contains(i))
            sparseLength += length(lines)
            denseLength += length(try XCTUnwrap(dense.layer(at: i)).paths)
            for line in lines {
                XCTAssertGreaterThanOrEqual(line.points.count, 2)
                XCTAssertNotEqual(line.points.first, line.points.last)
                for p in line.points {
                    XCTAssertTrue((0.9932...19.0068).contains(p.x) && (0.9932...19.0068).contains(p.y))
                }
            }
        }
        XCTAssertGreaterThan(denseLength, sparseLength)
    }

    func testGyroidDesktopCubeRegistration() throws {
        // OrcaSlicer 2.5.4, A1 Standard 15%, validation/DESKTOP.md.
        let model = try gyroid(cube(.zero))
        let layer = try XCTUnwrap(model.layer(at: 49))
        let waves = layer.paths.filter { $0.kind == .gyroid }
        XCTAssertEqual(waves.count, 1)
        let points = try XCTUnwrap(waves.first?.points)
        let left = try XCTUnwrap(points.map(\.x).min())
        let inner = try XCTUnwrap(layer.paths.first { $0.kind == .innerWall }?.points.map(\.x).min())
        XCTAssertEqual(left - inner, 0.348, accuracy: 0.001)
        var crossings: [CGFloat] = []
        for (a,b) in zip(points, points.dropFirst()) where min(a.x,b.x) <= 10 && max(a.x,b.x) > 10 {
            let y = a.y + (b.y-a.y) * (10-a.x) / (b.x-a.x)
            if abs(y-10) < 8 { crossings.append(y-10) }
        }
        let reference: [CGFloat] = [-7.615, -3.006, -0.627, 3.982, 6.362]
        XCTAssertEqual(crossings.count, reference.count)
        for (y, expected) in zip(crossings.sorted(), reference) {
            XCTAssertEqual(y, expected, accuracy: 0.002)
        }
        // The hooks follow the boundary around corners instead of taking
        // a diagonal shortcut. Either traversal direction is acceptable.
        for x in [CGFloat(0.993268), 19.006732] {
            XCTAssertTrue(points.contains { abs($0.x-x) < 0.00001 && abs($0.y-19.006732) < 0.00001 })
        }
        let moved = try gyroid(cube(Vertex(17, -23, 5)))
        let shifted = try XCTUnwrap(moved.layer(at: 49))
        XCTAssertEqual(shifted.paths.filter { $0.kind == .gyroid }.map(\.points), waves.map(\.points))
    }

    func testGyroidClipsHolesAndSeparateIslands() throws {
        let hole = cube(Vertex(7,7,0), width: 6, height: 4).reversed()
        let small = cube(Vertex(30,0,0), width: 5, height: 4)
        let tall = cube(Vertex(50,0,0), width: 15, height: 6)
        let model = try gyroid(cube(.zero, height: 4) + hole + small + tall)
        let layer = try XCTUnwrap(model.layer(at: 8))
        let lines = layer.paths.filter { $0.kind == .gyroid }
        XCTAssertTrue(lines.contains { $0.points[0].x < 20 })
        XCTAssertTrue(lines.contains { $0.points[0].x > 50 })
        for line in lines {
            for (p, q) in zip(line.points, line.points.dropFirst()) {
                for t in [CGFloat(0), 0.25, 0.5, 0.75, 1] {
                    let x = p.x + (q.x - p.x) * t
                    let y = p.y + (q.y - p.y) * t
                    XCTAssertTrue(x < 20 || x > 50)
                    XCTAssertFalse((6.007...13.993).contains(x) && (6.007...13.993).contains(y))
                }
            }
        }
        // The shorter island has entered its top shell. The taller one has not.
        let top = try XCTUnwrap(model.layer(at: 17)).paths.filter { $0.kind == .gyroid }
        XCTAssertFalse(top.isEmpty)
        XCTAssertTrue(top.allSatisfy { $0.points.allSatisfy { $0.x > 50 } })
    }

    func testClassicNarrowLoopThresholds() throws {
        // A1, second layer. Normal outer width 0.42 mm, scaled spacing
        // 0.377079 mm. PerimeterGenerator.cpp:1552-1557,1640-1659 uses
        // a 0.71412 mm collapse threshold and an area limit of 7.1412 mm².
        func rectangle(_ width: Double, _ length: Double) throws -> Layer {
            let triangles = cube(.zero, width: 1, height: 1).map { $0 * Vertex(width, length, 1) }
            return try XCTUnwrap(slice(triangles).layer(at: 1))
        }
        let reduced = 0.419999 - 0.11 * 0.377079
        for (width, length, line) in [(0.379, 4.0, reduced), (0.714, 4, reduced),
                                      (0.715, 4, 0.42), (0.40, 17.8, reduced),
                                      (0.50, 15, 0.42)] {
            let layer = try rectangle(width, length)
            XCTAssertEqual(layer.paths.map(\.kind), [.contour, .outerWall])
            let wall = try XCTUnwrap(layer.paths.last)
            XCTAssertEqual(try XCTUnwrap(wall.points.map(\.x).min()), line / 2, accuracy: 2e-6)
            let perimeter = 2 * (width + length - 2 * line)
            XCTAssertEqual(layer.wallLengthMM, perimeter, accuracy: 1e-5)
            let bead = 0.2 * (line - 0.2) + Double.pi * 0.01
            XCTAssertEqual(layer.wallVolumeMM3, perimeter * bead, accuracy: 2e-6)
        }
        for layer in [try rectangle(0.378, 4), try rectangle(0.40, 17.9)] {
            XCTAssertEqual(layer.paths.map(\.kind), [.contour])
            XCTAssertEqual(layer.wallLengthMM, 0)
            XCTAssertEqual(layer.wallVolumeMM3, 0)
        }
    }

    func testNarrowIslandInsideHole() throws {
        let shell = cube(.zero, height: 2) + cube(Vertex(5,5,0), width: 10, height: 2).reversed()
        let island = cube(Vertex(9,9,0), width: 0.4, height: 2)
        let model = try slice(shell + island)
        // The small square fits a reduced 0.42 mm line, but even a reduced
        // 0.50 mm first-layer line is too wide.
        let first = try XCTUnwrap(model.layer(at: 0))
        let second = try XCTUnwrap(model.layer(at: 1))
        XCTAssertEqual(first.paths.filter { $0.kind == .outerWall }.count, 2)
        XCTAssertEqual(second.paths.filter { $0.kind == .outerWall }.count, 3)
        XCTAssertEqual(second.paths.filter { $0.kind == .innerWall }.count, 2)
        XCTAssertEqual(second.area, 300.16, accuracy: 1e-5)
        XCTAssertEqual(second.wallLengthMM, 240 + 4 * (0.40 - 0.378520), accuracy: 1e-5)
    }

    func testClosedWallLengthAndFlow() throws {
        let job = try slice(cube(.zero))
        // Analytical oracle: a rectangle with two semicircular end caps.
        func area(_ width: Double) -> Double { (width - 0.2) * 0.2 + Double.pi * 0.01 }
        let first = try XCTUnwrap(job.layer(at: 0))
        let firstSpacing = 0.5
        let firstLength = 4 * (19.5 + 19.5 - 2 * firstSpacing)
        XCTAssertEqual(first.wallLengthMM, firstLength, accuracy: 1e-5)
        XCTAssertEqual(first.wallVolumeMM3, firstLength * area(0.5), accuracy: 1e-5)

        let second = try XCTUnwrap(job.layer(at: 1))
        let outer = 4 * (20.0 - 0.42)
        let inner = outer - 4 * (0.42 + 0.45)
        XCTAssertEqual(second.wallLengthMM, outer + inner, accuracy: 1e-5)
        XCTAssertEqual(second.wallVolumeMM3, outer * area(0.42) + inner * area(0.45), accuracy: 1e-5)
        let tip = try XCTUnwrap(slice(Mesh.pyramid().points).layer(at: 99))
        XCTAssertEqual(tip.wallLengthMM, 0)
        XCTAssertEqual(tip.wallVolumeMM3, 0)
    }

    func testCavityAndIslands() throws {
        let inside = cube(Vertex(5,5,5), width: 10, height: 10)
        let hollow = try slice(cube(.zero) + inside.reversed())
        XCTAssertEqual(hollow.layer(at: 0)?.area, 400)
        XCTAssertEqual(hollow.layer(at: 49)?.area, 300)
        // Each wall shrinks the 20 mm square and expands the 10 mm hole equally.
        XCTAssertEqual(try XCTUnwrap(hollow.layer(at: 49)).wallLengthMM, 240, accuracy: 1e-5)
        XCTAssertEqual(hollow.layer(at: 49)?.paths.filter { $0.kind == .contour }.count, 2)
        let islands = try slice(cube(.zero) + cube(Vertex(30,0,0)))
        XCTAssertEqual(islands.layer(at: 20)?.area, 800)
    }

    func testPlaneCoincidentWithHorizontalEdges() throws {
        let job = try slice(cube(.zero, height: 0.3) + cube(Vertex(25,0,0)))
        XCTAssertEqual(job.layer(at: 1)?.area, 800)
        XCTAssertEqual(job.layer(at: 2)?.area, 400)
    }

    func testPreciseZHeightChangesOnlyLastFiveLayersAndTheirFlow() throws {
        for height in [1.94, 2.06] {
            let shape = try Mesh(cube(.zero, height: height))
            let standard = try SlicedModel(mesh: shape, printer: printer, preset: printer.defaultPreset)
            let precise = try SlicedModel(mesh: shape, printer: printer, preset: printer.defaultPreset,
                                          preciseZHeight: true)
            XCTAssertEqual(standard.count, 10)
            XCTAssertEqual(precise.count, 10)
            XCTAssertEqual(try XCTUnwrap(standard.layer(at: 9)).printZ, 2, accuracy: 1e-6)
            let h = (height - 1) / 5
            for i in 0..<10 {
                let layer = try XCTUnwrap(precise.layer(at: i))
                if i < 5 {
                    let before = try XCTUnwrap(standard.layer(at: i))
                    XCTAssertEqual(layer.printZ, before.printZ)
                    XCTAssertEqual(layer.wallVolumeMM3, before.wallVolumeMM3)
                    continue
                }
                let top = 1 + Double(i - 4) * h
                XCTAssertEqual(layer.printZ, top, accuracy: 1e-6)
                XCTAssertEqual(layer.sliceZ, top - h/2, accuracy: 1e-6)
                let outer = 0.42 - h * (1 - Double.pi / 4)
                let inner = 0.45 - h * (1 - Double.pi / 4)
                let length = 4 * (20.0 - 0.42)
                let expected = h * (length * outer + (length - 4 * (0.42 + 0.45)) * inner)
                XCTAssertEqual(layer.wallVolumeMM3, expected, accuracy: 1e-5)
            }
        }
    }

    func testPreciseZFallsBackForShortStacks() throws {
        let job = try SlicedModel(mesh: Mesh(cube(.zero, height: 0.64)), printer: printer,
                                  preset: printer.defaultPreset, preciseZHeight: true)
        XCTAssertEqual(job.count, 3)
        XCTAssertEqual(try XCTUnwrap(job.layer(at: 2)).printZ, 0.6, accuracy: 1e-6)
    }

    func testAllA1Profiles() throws {
        XCTAssertEqual(a1Printers.count, 4)
        XCTAssertEqual(a1Printers.flatMap(\.presets).count, 29)
        let mesh = try Mesh(cube(.zero, height: 2))
        for printer in a1Printers {
            XCTAssertEqual(printer.defaultPreset.name, printer.defaultName)
            for preset in printer.presets {
                let job = try SlicedModel(mesh: mesh, printer: printer, preset: preset)
                let first = try XCTUnwrap(job.layer(at: 0))
                let second = try XCTUnwrap(job.layer(at: 1))
                XCTAssertEqual(first.printZ, preset.firstHeight, accuracy: 1e-6)
                XCTAssertEqual(second.printZ, preset.firstHeight + preset.height, accuracy: 1e-6)
                XCTAssertEqual(second.paths.count, 1+preset.walls)
                let offsets = try second.paths.dropFirst().map { try XCTUnwrap($0.points.map(\.x).min()) }
                XCTAssertEqual(offsets[1] - offsets[0], (preset.outer + preset.inner) / 2, accuracy: 2e-6)
                let spacing = preset.inner - preset.height * (1 - Double.pi / 4)
                for i in 2..<offsets.count {
                    XCTAssertEqual(offsets[i] - offsets[i-1], spacing, accuracy: 2e-6)
                }
            }
        }
    }

    func testRejectInvalidInput() throws {
        var open = cube(.zero)
        open.removeLast(3)
        XCTAssertThrowsError(try slice(open))
        var inverted = cube(.zero)
        inverted.swapAt(0, 1)
        XCTAssertThrowsError(try slice(inverted))
        XCTAssertThrowsError(try slice(cube(.zero, width: 257)))
        XCTAssertThrowsError(try slice(cube(.zero, height: 0.05)))
        XCTAssertThrowsError(try slice(cube(.zero) + cube(.zero)))
        XCTAssertThrowsError(try Mesh([.zero, Vertex(1,1,1), Vertex(0,1,.nan)]))
        XCTAssertThrowsError(try SlicedModel(mesh: Mesh.pyramid(), printer: printer, preset: a1Printers[0].defaultPreset))
    }

    func testASCIIImport() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let triangles = cube(.zero)
        let vertices = triangles.map { "vertex \($0.x) \($0.y) \($0.z)" }
        let facets = stride(from: 0, to: vertices.count, by: 3).map {
            "facet normal 0 0 0\nouter loop\n" + vertices[$0...$0+2].joined(separator: "\n") + "\nendloop\nendfacet"
        }
        try ("solid cube\n" + facets.joined(separator: "\n") + "\nendsolid cube").write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(try Mesh.read(url).triangleCount, 12)
        try Data([0,1,2]).write(to: url)
        XCTAssertThrowsError(try Mesh.read(url))
    }

    func testASCIIRejectsIncompleteAndMisgroupedFacets() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        func read(_ text: String) throws -> Mesh {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return try Mesh.read(url)
        }
        let vertices = "vertex 0 0 0\nvertex 1 0 0\nvertex 0 1 1\n"
        let start = "facet normal 0 0 1\nouter loop\n"
        let end = "endloop\nendfacet\n"
        let valid = "solid part\n" + start + vertices + end + "endsolid part\n"
        XCTAssertEqual(try read(valid + valid).triangleCount, 2)
        let mixed = start + "vertex 1 2 3\n" + vertices + end + start + "vertex 1 1 1\nvertex 1 0 1\n" + end
        for text in ["solid\n" + vertices + "endsolid", "solid\n" + mixed + "endsolid",
                     valid + vertices, valid.replacingOccurrences(of: "endsolid part", with: ""),
                     valid.replacingOccurrences(of: "endloop", with: ""),
                     valid.replacingOccurrences(of: "normal 0", with: "normal nan")] {
            XCTAssertThrowsError(try read(text))
        }
    }

    func testTallHollowCylinderAcrossBatches() throws {
        // 327,680 plane crossings require at least two batches.
        let n = 512
        var vertices: [Vertex] = []
        func point(_ i: Int, _ r: Double, _ z: Double) -> Vertex {
            let angle = Double(i % n) * 2 * Double.pi / Double(n)
            return Vertex(r*cos(angle), r*sin(angle), z)
        }
        func quad(_ a: Vertex, _ b: Vertex, _ c: Vertex, _ d: Vertex) {
            vertices.append(contentsOf: [a,b,c,a,c,d])
        }
        for i in 0..<n {
            let a = point(i, 20, 0), b = point(i+1, 20, 0)
            let c = point(i, 10, 0), d = point(i+1, 10, 0)
            let h = Vertex(0,0,32)
            quad(a,b,b+h,a+h)
            quad(d,c,c+h,d+h)
            quad(a+h,b+h,d+h,c+h)
            quad(a,c,d,b)
        }
        let job = try slice(vertices)
        XCTAssertEqual(job.count, 160)
        let expected = Double(n) * 0.5 * (400-100) * sin(2 * Double.pi / Double(n))
        for i in 0..<job.count {
            let layer = try XCTUnwrap(job.layer(at: i))
            XCTAssertEqual(layer.area, expected, accuracy: 0.001)
            XCTAssertEqual(layer.paths.count, 6)
        }
    }

    func testBinaryImport() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var data = Data(repeating: 0, count: 80)
        func word(_ v: UInt32) {
            withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) }
        }
        let shape = try Mesh.pyramid()
        word(UInt32(shape.triangleCount))
        for i in stride(from: 0, to: shape.points.count, by: 3) {
            word(0); word(0); word(0)
            for p in shape.points[i...i+2] {
                for k in 0..<3 { word(Float(p[k]).bitPattern) }
            }
            data.append(contentsOf: [0,0])
        }
        try data.write(to: url)
        XCTAssertEqual(try Mesh.read(url).points, shape.points)
        try data.dropLast().write(to: url)
        XCTAssertThrowsError(try Mesh.read(url))
    }
}
