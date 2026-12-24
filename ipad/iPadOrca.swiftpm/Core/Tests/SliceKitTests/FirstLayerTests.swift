// AGPL v3
import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import SliceKit

extension SlicingTests {
    private func leftEdges(_ layer: Layer, _ kind: PathKind) -> [Double] {
        layer.paths.filter { $0.kind == kind }.compactMap { path in
            path.points.map { Double($0.x) }.min()
        }.sorted()
    }

    func testFirstLayerInsetDoesNotChangeTheMeshOrUpperWalls() throws {
        for density in [0, 15] {
            let model = try shells(cube(.zero, height: 4), density: density)
            let first = try XCTUnwrap(model.layer(at: 0))
            let second = try XCTUnwrap(model.layer(at: 1))
            XCTAssertEqual(first.area, 400, accuracy: 1e-5)
            XCTAssertEqual(leftEdges(first, .contour), [0])
            XCTAssertEqual(try XCTUnwrap(leftEdges(first, .outerWall).first), 0.325, accuracy: 2e-6)
            XCTAssertEqual(try XCTUnwrap(leftEdges(first, .innerWall).first), 0.825, accuracy: 2e-6)
            XCTAssertEqual(try XCTUnwrap(leftEdges(second, .outerWall).first), 0.21, accuracy: 2e-6)
            let length = 4 * (19.35 + 18.35)
            let area = 0.2 * (0.50 - 0.2) + Double.pi * 0.01
            XCTAssertEqual(first.wallLengthMM, length, accuracy: 1e-5)
            XCTAssertEqual(first.wallVolumeMM3, length * area, accuracy: 1e-5)
            let firstFill = try XCTUnwrap(leftEdges(first, .bottomShell).first)
            XCTAssertEqual(firstFill, 0.825 + 0.75 * area / 0.2, accuracy: 2e-6)
        }
    }

    func testFirstLayerHoleAndLimitedWebCompensation() throws {
        let minimum = 0.50 + (0.50 - 0.20 * (1 - Double.pi / 4))
        for web in [0.90, 1.00, 1.12, 6.0] {
            let hole = cube(Vertex(web,web,0), width: 20 - 2*web, height: 4)
            let model = try shells(cube(.zero, height: 4) + hole.reversed())
            let layer = try XCTUnwrap(model.layer(at: 0))
            let edges = leftEdges(layer, .outerWall)
            guard edges.count == 2 else { return XCTFail("Lost boundary at web width \(web)") }
            let inset = min(0.075, max(0, (web - minimum) / 2))
            XCTAssertEqual(edges[0], 0.25 + inset, accuracy: 3e-6)
            XCTAssertEqual(edges[1], web - 0.25 - inset, accuracy: 3e-6)
            XCTAssertEqual(layer.area, 400 - pow(20 - 2*web, 2), accuracy: 0.0001)
        }
    }

    func testFirstLayerCompensatesIslandsIndependently() throws {
        let vertices = cube(.zero, height: 4) + cube(Vertex(24,0,0), width: 2, height: 4)
        let model = try shells(vertices)
        let first = try XCTUnwrap(model.layer(at: 0))
        let edges = leftEdges(first, .outerWall)
        XCTAssertEqual(try XCTUnwrap(edges.first), 0.325, accuracy: 2e-6)
        XCTAssertEqual(try XCTUnwrap(edges.last), 24.25, accuracy: 2e-6)
        let diagonal = cube(.zero, height: 4).map { Vertex($0.x-$0.y, $0.x+$0.y, $0.z) }
        let rotated = try shells(diagonal)
        let raw = try slice(diagonal)
        XCTAssertEqual(try XCTUnwrap(rotated.layer(at: 0)).wallLengthMM,
                       try XCTUnwrap(raw.layer(at: 0)).wallLengthMM, accuracy: 1e-6)
    }
}
