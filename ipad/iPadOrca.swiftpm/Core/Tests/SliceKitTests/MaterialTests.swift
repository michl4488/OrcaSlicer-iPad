import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import SliceKit

extension SlicingTests {
    private func length(_ paths: [SlicePath], _ kind: PathKind) -> Double {
        var mm = 0.0
        for path in paths where path.kind == kind {
            for (p, q) in zip(path.points, path.points.dropFirst()) {
                mm += hypot(p.x-q.x, p.y-q.y)
            }
            if kind.isClosed, let p = path.points.first, let q = path.points.last {
                mm += hypot(p.x-q.x, p.y-q.y)
            }
        }
        return mm
    }

    func testNominalMaterialForSolidSparseAndRoundBridge() throws {
        for density in [0, 15] {
            let job = try shells(cube(.zero, height: 4), density: density)
            XCTAssertNil(job.materialEstimate(at: -1))
            XCTAssertNil(job.materialEstimate(at: job.count))
            for i in 0..<job.count {
                let layer = try XCTUnwrap(job.layer(at: i))
                let estimate = try XCTUnwrap(job.materialEstimate(at: i))
                let roles = estimate.volumeByRoleMM3
                XCTAssertEqual(roles.count, 7)
                XCTAssertNil(roles["contour"])
                XCTAssertNil(roles["travel"])
                XCTAssertNil(estimate.filamentLengthMM)
                XCTAssertEqual(try XCTUnwrap(roles["innerWall"]) + XCTUnwrap(roles["outerWall"]),
                               layer.wallVolumeMM3, accuracy: 0.000001)
                var expected = layer.wallVolumeMM3
                for kind in [PathKind.gyroid, .bottomShell, .topShell, .solidInfill, .internalBridge] {
                    let width = i == 0 ? 0.50 : (kind == .gyroid ? 0.45 : 0.42)
                    let crossSection = kind == .internalBridge ? Double.pi * 0.2 * 0.2 :
                        (width-0.2) * 0.2 + Double.pi * 0.1 * 0.1
                    let volume = length(layer.paths, kind) * crossSection
                    XCTAssertEqual(try XCTUnwrap(roles[String(describing: kind)]), volume, accuracy: 0.0001)
                    expected += volume
                }
                XCTAssertEqual(estimate.modelVolumeMM3, expected, accuracy: 0.0001)
                if i == 15 { XCTAssertEqual(try XCTUnwrap(roles["internalBridge"]) > 0, density > 0) }
                if i == 8 { XCTAssertEqual(try XCTUnwrap(roles["gyroid"]) > 0, density > 0) }
            }
        }
    }

    func testIslandWallTravelAndMaterial() throws {
        // The default groups visit both islands in the same order.
        // Reordering the second set can avoid the middle traverse.
        var raw = 0.0, planned = 0.0
        for gap in [5.0, 35.0] {
            let job = try shells(cube(.zero, height: 4) + cube(Vertex(20+gap,0,0), height: 4), density: 0)
            let layer = try XCTUnwrap(job.layer(at: 8))
            let plan = try XCTUnwrap(layer.toolpath)
            let order = [PathKind.innerWall, .outerWall].flatMap { kind in
                layer.paths.filter { $0.kind == kind }
            }
            XCTAssertEqual(order.count, 4)
            XCTAssertEqual(plan.paths.map(\.kind), order.map(\.kind))
            for path in order {
                XCTAssertTrue(plan.paths.contains { $0.kind == path.kind && $0.points == path.points })
            }
            let baseline = zip(order, order.dropFirst()).reduce(0.0) {
                $0 + Travel(start: $1.0.points[0], end: $1.1.points[0]).lengthMM
            }
            XCTAssertLessThanOrEqual(plan.travelMM, baseline)
            raw += baseline
            planned += plan.travelMM
            let estimate = try XCTUnwrap(job.materialEstimate(at: 8))
            let one = try shells(cube(.zero, height: 4), density: 0)
            let single = try XCTUnwrap(one.materialEstimate(at: 8))
            XCTAssertEqual(estimate.modelVolumeMM3, 2 * single.modelVolumeMM3, accuracy: 0.00001)
        }
        print("Two-island wall travel, original \(raw) mm, planned \(planned) mm")
        XCTAssertLessThan(planned, raw)
    }
}

extension SlicingTests {
    func testMaterialTotalsRequireCommonDiameter() throws {
        let job = try shells(cube(.zero, height: 4))
        let layers = try (0..<job.count).map {
            try XCTUnwrap(job.materialEstimate(at: $0, filamentDiameterMM: 1.75))
        }
        let total = try XCTUnwrap(MaterialEstimate.combined(layers))
        XCTAssertTrue(total.missingInputs.isEmpty)
        let volume = layers.reduce(0.0) { $0 + $1.modelVolumeMM3 }
        XCTAssertEqual(total.modelVolumeMM3, volume, accuracy: 1e-8)
        XCTAssertEqual(try XCTUnwrap(total.filamentLengthMM), volume / (0.875 * 0.875 * Double.pi), accuracy: 1e-8)
        XCTAssertNil(MaterialEstimate.combined([]))
        for diameter: Double? in [nil, 0, -1, .nan, .infinity, 2.85] {
            let other = try XCTUnwrap(job.materialEstimate(at: 0, filamentDiameterMM: diameter))
            let mixed = try XCTUnwrap(MaterialEstimate.combined([layers[1], other, layers[2]]))
            XCTAssertNil(mixed.filamentLengthMM)
            XCTAssertEqual(mixed.missingInputs, ["filamentDiameterMM"])
            XCTAssertEqual(mixed.modelVolumeMM3, layers[0...2].reduce(0.0) { $0 + $1.modelVolumeMM3 }, accuracy: 1e-8)
        }
    }

    func testPreciseZFillVolumeAndThickBridge() throws {
        let short = try shells(cube(.zero, height: 3.94), precise: true)
        let top = try XCTUnwrap(short.layer(at: 19))
        let before = try XCTUnwrap(short.layer(at: 18))
        let h = top.printZ - before.printZ
        XCTAssertEqual(h, 0.188, accuracy: 1e-6)
        let cap = try XCTUnwrap(short.materialEstimate(at: 19))
        let section = h * (0.42 - h) + Double.pi * h * h / 4
        let fill = length(top.paths, .topShell)
        XCTAssertGreaterThan(fill, 0)
        XCTAssertEqual(try XCTUnwrap(cap.volumeByRoleMM3["topShell"]), section * fill, accuracy: 0.0001)
        XCTAssertEqual(cap.modelVolumeMM3, section * (fill + 4 * (20.0 - 0.42)), accuracy: 0.0001)

        // Flow.cpp:226-238, thick bridges keep a 0.4 mm circle even
        // when Precise Z distributes excess height over the last five layers.
        for height in [4.0, 4.06] {
            let job = try shells(cube(.zero, height: height), precise: true)
            let layer = try XCTUnwrap(job.layer(at: 15))
            let base = try XCTUnwrap(job.layer(at: 14))
            XCTAssertEqual(layer.printZ - base.printZ, (height-3) / 5, accuracy: 1e-6)
            let mm = length(layer.paths, .internalBridge)
            XCTAssertGreaterThan(mm, 0)
            let estimate = try XCTUnwrap(job.materialEstimate(at: 15))
            let volume = try XCTUnwrap(estimate.volumeByRoleMM3["internalBridge"])
            XCTAssertEqual(volume / mm, Double.pi * 0.04, accuracy: 1e-7)
        }
    }

    func testImplicitWallClosureAndExplicitRingReturn() throws {
        let job = try shells(cube(.zero, height: 4))
        let layer = try XCTUnwrap(job.layer(at: 14))
        let ring = try XCTUnwrap(layer.paths.first { $0.kind == .solidInfill })
        XCTAssertEqual(ring.points.first, ring.points.last)
        let estimate = try XCTUnwrap(job.materialEstimate(at: 14))
        let area = 0.2 * (0.42 - 0.2) + Double.pi * 0.01
        let outer = try XCTUnwrap(estimate.volumeByRoleMM3["outerWall"])
        XCTAssertEqual(outer / area, 4 * (20 - 0.42), accuracy: 0.0001)
        let side = try XCTUnwrap(ring.points.map(\.x).max()) - XCTUnwrap(ring.points.map(\.x).min())
        let solid = try XCTUnwrap(estimate.volumeByRoleMM3["solidInfill"])
        XCTAssertEqual(solid / area, 4 * side, accuracy: 0.0001)
    }
}
