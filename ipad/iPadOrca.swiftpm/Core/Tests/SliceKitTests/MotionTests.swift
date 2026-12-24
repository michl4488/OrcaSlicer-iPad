// AGPL v3
import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import SliceKit

extension SlicingTests {
    private func plan(_ z: Double, _ paths: [SlicePath]) throws -> Toolpath {
        try XCTUnwrap(Layer(sliceZ: z - 0.1, printZ: z, area: 1, wallLengthMM: 0,
                            wallVolumeMM3: 0, paths: paths, outerFirst: false).toolpath)
    }

    func testMotionClosureAndLayerChangesAcrossEmptySlice() throws {
        let a = CGPoint(x: 3, y: 0), b = CGPoint(x: 3, y: 4)
        let wall = SlicePath(kind: .outerWall, points: [.zero, a, b])
        let ring = SlicePath(kind: .solidInfill, points: [a, b, .zero, a])
        let line = SlicePath(kind: .internalBridge, points: [b, .zero])
        var summary = MotionSummary()
        let first = try summary.append(plan(1, [wall]))
        XCTAssertEqual(first.materialByRoleMM, ["outerWall": 12])
        XCTAssertNil(first.incoming)
        let empty = try summary.append(plan(2, [SlicePath(kind: .contour, points: wall.points)]))
        XCTAssertNil(empty.incoming)
        XCTAssertTrue(empty.materialByRoleMM.isEmpty)
        let second = try summary.append(plan(5, [ring]))
        let change = try XCTUnwrap(second.incoming)
        XCTAssertEqual(change.start, .zero)
        XCTAssertEqual(change.end, a)
        XCTAssertEqual(change.fromZ, 1)
        XCTAssertEqual(change.lengthMM, 5)
        XCTAssertEqual(second.materialByRoleMM, ["solidInfill": 12])
        let third = try summary.append(plan(8, [line]))
        XCTAssertEqual(third.incoming?.lengthMM, 5)
        XCTAssertEqual(third.materialByRoleMM, ["internalBridge": 5])
        let fourth = try summary.append(plan(9, [wall, ring]))
        XCTAssertEqual(fourth.incoming?.lengthMM, 1)
        XCTAssertEqual(summary.materialMM, 53)
        XCTAssertEqual(summary.changeCount, 3)
        XCTAssertEqual(summary.inLayerTravelMM, 3)
        XCTAssertEqual(summary.travelMM, 14)
        for z in [Double.nan, .infinity, 9, 8, 0] {
            XCTAssertThrowsError(try summary.append(plan(z, [wall])))
        }
        XCTAssertEqual(summary.changeCount, 3)
        XCTAssertEqual(summary.materialMM, 53)
    }

    func testPreciseZAndGeneratedMaterialTotals() throws {
        let model = try shells(cube(.zero, height: 3.94), precise: true)
        var summary = MotionSummary()
        var previous: CGPoint?
        var height = 0.0
        var material = [MaterialEstimate]()
        for i in 0..<model.count {
            let plan = try XCTUnwrap(model.layer(at: i)?.toolpath)
            let row = try summary.append(plan)
            if let previous {
                let link = try XCTUnwrap(row.incoming)
                XCTAssertEqual(link.start, previous)
                XCTAssertEqual(link.end, plan.paths.first?.points.first)
                height += link.toZ - link.fromZ
            }
            let end = try XCTUnwrap(plan.paths.last)
            previous = end.kind.isClosed ? end.points.first : end.points.last
            material.append(try XCTUnwrap(model.materialEstimate(at: i)))
        }
        XCTAssertEqual(height, 3.94 - 0.2, accuracy: 0.00001)
        XCTAssertEqual(summary.changeCount, model.count - 1)
        let estimate = try XCTUnwrap(model.estimatedModelMaterial)
        XCTAssertEqual(estimate.volumeByRoleMM3, MaterialEstimate.combined(material)?.volumeByRoleMM3)
        XCTAssertNil(estimate.filamentLengthMM)
        XCTAssertGreaterThan(estimate.volumeByRoleMM3["gyroid"] ?? 0, 0)
    }

    func testWallOnlyModelEstimateForEveryPreset() throws {
        let mesh = try Mesh(cube(.zero, height: 2))
        for machine in a1Printers {
            for preset in machine.presets {
                let job = try SlicedModel(mesh: mesh, printer: machine, preset: preset)
                let sum = try (0..<job.count).reduce(0.0) { try $0 + XCTUnwrap(job.layer(at: $1)).wallVolumeMM3 }
                let estimate = try XCTUnwrap(job.estimatedModelMaterial)
                XCTAssertEqual(estimate.modelVolumeMM3, sum, accuracy: 0.00001)
                XCTAssertEqual(estimate.missingInputs, ["filamentDiameterMM"])
            }
        }
    }
}
