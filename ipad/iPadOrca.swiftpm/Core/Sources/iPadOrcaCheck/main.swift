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
    let motion: LayerMotion
    let estimatedMaterial: MaterialEstimate
    init(index: Int, layer: Layer, plan: Toolpath, estimate: MaterialEstimate, motion: LayerMotion) {
        self.motion = motion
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

struct CheckError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

do {
    var args = Array(CommandLine.arguments.dropFirst())
    var diameter: Double?
    if args.first == "--filament-diameter-mm" {
        guard args.count >= 2, let d = Double(args[1]), d.isFinite, d > 0 else {
            throw CheckError(message: "Expected a positive filament diameter in mm.")
        }
        diameter = d
        args.removeFirst(2)
    }
    guard args.count <= 2 else {
        throw CheckError(message: "Usage: iPadOrcaCheck [--filament-diameter-mm D] [model.stl [layers.json]]")
    }
    let mesh = try !args.isEmpty ? Mesh.read(URL(fileURLWithPath: args[0])) : Mesh.pyramid()
    let printer = a1Printers[1]
    let job = try SlicedModel(mesh: mesh, printer: printer, preset: printer.defaultPreset, gyroidPercent: 15, solidShells: true)
    print("\(printer.name) · \(job.preset.name)")
    print("\(mesh.triangleCount) triangles · \(job.count) layers")
    var motion = MotionSummary()
    let report = try (0..<job.count).map { i -> ReportLayer in
        guard let layer = job.layer(at: i), let plan = layer.toolpath,
              let estimate = job.materialEstimate(at: i, filamentDiameterMM: diameter) else {
            throw CheckError(message: "Incomplete material data on layer \(i + 1).")
        }
        return ReportLayer(index: i, layer: layer, plan: plan, estimate: estimate, motion: try motion.append(plan))
    }
    for i in Set([0, (job.count-1)/2, job.count-1]).sorted() {
        let l = report[i]
        print(String(format: "#%d   slice %.3f mm   print %.3f mm   area %.4f mm²   walls %d",
                     i+1, l.sliceZ, l.printZ, l.area, l.outer.count+l.inner.count))
    }
    let json = JSONEncoder()
    json.outputFormatting = .sortedKeys
    guard let total = MaterialEstimate.combined(report.map(\.estimatedMaterial)) else {
        throw CheckError(message: "No layers to estimate.")
    }
    print("Estimated model material " + String(decoding: try json.encode(total), as: UTF8.self))
    print(String(format: "In-layer travel %.3f mm", motion.inLayerTravelMM))
    print(String(format: "Straight layer changes %d · %.3f mm · Total travel %.3f mm · Material paths %.3f mm",
                 motion.changeCount, motion.layerChangeMM, motion.travelMM, motion.materialMM))
    if args.count == 2 {
        try json.encode(report).write(to: URL(fileURLWithPath: args[1]), options: .atomic)
    }
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
