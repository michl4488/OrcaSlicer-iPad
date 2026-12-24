import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import SliceKit

// Same path as the app from STL import through C++ and back. Optional JSON
// is a geometry report only, not a series of printable commands.
struct ReportLayer: Encodable {
    let index: Int
    let sliceZ, printZ, area: Double
    let wallLengthMM, wallVolumeMM3: Double
    let contours, outer, inner, gyroid, bottom, top, solid, bridge: [[CGPoint]]
    let travel: [[CGPoint]]
    let travelMM: Double
    let estimatedMaterial: MaterialEstimate
    init(index: Int, layer: Layer, plan: Toolpath, estimate: MaterialEstimate) {
        estimatedMaterial = estimate
        travel = plan.travels.map { [$0.start, $0.end] }
        travelMM = plan.travelMM
        self.index = index + 1
        sliceZ = layer.sliceZ
        printZ = layer.printZ
        area = layer.area
        wallLengthMM = layer.wallLengthMM
        wallVolumeMM3 = layer.wallVolumeMM3
        func loops(_ kind: PathKind) -> [[CGPoint]] {
            layer.paths.filter { $0.kind == kind }.map(\.points)
        }
        contours = loops(.contour)
        outer = loops(.outerWall)
        inner = loops(.innerWall)
        gyroid = loops(.gyroid)
        bottom = loops(.bottomShell)
        top = loops(.topShell)
        solid = loops(.solidInfill)
        bridge = loops(.internalBridge)
    }
}

do {
    let args = CommandLine.arguments
    let mesh = try args.count > 1 ? Mesh.read(URL(fileURLWithPath: args[1])) : Mesh.pyramid()
    let printer = a1Printers[1]
    let job = try SlicedModel(mesh: mesh, printer: printer, preset: printer.defaultPreset, gyroidPercent: 15, solidShells: true)
    print("\(printer.name) · \(job.preset.name)")
    print("\(mesh.triangleCount) triangles · \(job.count) layers")
    let report = try (0..<job.count).map { i -> ReportLayer in
        guard let layer = job.layer(at: i), let plan = layer.toolpath,
              let estimate = job.materialEstimate(at: i) else {
            throw CocoaError(.coderInvalidValue)
        }
        return ReportLayer(index: i, layer: layer, plan: plan, estimate: estimate)
    }
    for i in Set([0, (job.count-1)/2, job.count-1]).sorted() {
        let l = report[i]
        print(String(format: "#%d   slice %.3f mm   print %.3f mm   area %.4f mm²   walls %d",
                     i+1, l.sliceZ, l.printZ, l.area, l.outer.count+l.inner.count))
    }
    if args.count == 3 {
        let json = JSONEncoder()
        json.outputFormatting = .sortedKeys
        try json.encode(report).write(to: URL(fileURLWithPath: args[2]), options: .atomic)
    }
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
