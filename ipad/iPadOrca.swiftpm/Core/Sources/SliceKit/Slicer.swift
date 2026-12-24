// AGPL v3
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
import OrcaCore

public enum WallSequence: String, CaseIterable, Sendable {
    case innerOuter = "Inner/Outer"
    case outerInner = "Outer/Inner"
    case innerOuterInner = "Inner/Outer/Inner"
}

public struct ProcessPreset: Sendable, Hashable {
    public let name: String
    public let height, firstHeight, outer, inner, firstWidth: Double
    public let walls: Int
    public var supportsFillPreview: Bool { name == "0.20mm Standard @BBL A1" }
    public var supportsGyroidPreview: Bool { supportsFillPreview }
}

public struct Printer: Sendable {
    public let name: String
    public let minHeight, maxHeight: Double
    public let defaultName: String
    public let presets: [ProcessPreset]
    public var defaultPreset: ProcessPreset {
        // Checked against the upstream JSON at generation time.
        presets.first { $0.name == defaultName } ?? presets[0]
    }
}

public enum PathKind: Int32, CaseIterable, Sendable {
    case contour = 0, outerWall, innerWall, gyroid, bottomShell, topShell, solidInfill, internalBridge
    public var isClosed: Bool { self == .contour || self == .outerWall || self == .innerWall }
}

public struct SlicePath: Sendable {
    public let kind: PathKind
    public let points: [CGPoint]
}

public struct Layer: Sendable {
    public let sliceZ, printZ, area: Double
    public let wallLengthMM, wallVolumeMM3: Double
    public let paths: [SlicePath]
    let outerFirst: Bool?
    var nextWallEntry: CGPoint? = nil
    var nextPrintRise: Double = 0
    public var toolpath: Toolpath? { outerFirst.map { Toolpath(layer: self, outerFirst: $0) } }
}

public struct SliceError: LocalizedError {
    let message: String
    public var errorDescription: String? { message }
}

// Owns a frozen C++ result. No mutations after oc_slice returns and no raw
// pointers escape. Copy only the requested layer for SwiftUI.
public final class SlicedModel: @unchecked Sendable {
    private let handle: OpaquePointer
    public let count: Int
    public let size: Vertex
    public let preset: ProcessPreset
    public let gyroidPercent: Int
    public let solidShells: Bool
    public let wallSequence: WallSequence
    /// Generated paths only, calculated once on the slicing worker.
    public let estimatedModelMaterial: MaterialEstimate?

    public init(mesh: Mesh, printer: Printer, preset: ProcessPreset, preciseZHeight: Bool = false,
                preciseWall: Bool = true, wallSequence: WallSequence = .innerOuter,
                gyroidPercent: Int = 0, solidShells: Bool = false) throws {
        guard (0...40).contains(gyroidPercent), (gyroidPercent == 0 && !solidShells) || preset.supportsFillPreview else {
            throw SliceError(message: "Fill preview requires 0.20mm Standard @BBL A1 and density up to 40%.")
        }
        self.gyroidPercent = gyroidPercent
        self.solidShells = solidShells
        self.wallSequence = wallSequence
        guard printer.presets.contains(preset), (1...10).contains(preset.walls) else {
            throw SliceError(message: "Choose a process compatible with this nozzle.")
        }
        try Task.checkCancellation()
        var vertices: [OCVertex] = []
        vertices.reserveCapacity(mesh.points.count)
        for (i,p) in mesh.points.enumerated() {
            if i % 16384 == 0 { try Task.checkCancellation() }
            let v = p - mesh.low
            vertices.append(OCVertex(x: Float(v.x), y: Float(v.y), z: Float(v.z)))
        }
        let settings = OCSettings(height: preset.height, first_height: preset.firstHeight,
                                  min_height: printer.minHeight, max_height: printer.maxHeight,
                                  outer_width: preset.outer, inner_width: preset.inner,
                                  first_width: preset.firstWidth, walls: Int32(preset.walls),
                                  precise_z_height: preciseZHeight, precise_outer_wall: preciseWall,
                                  inner_outer_sequence: wallSequence == .innerOuter,
                                  gyroid_percent: UInt8(gyroidPercent), solid_shells: solidShells)
        var reason: UnsafePointer<CChar>?
        let result = vertices.withUnsafeBufferPointer {
            oc_slice($0.baseAddress, Int32($0.count), settings, { Task.isCancelled }, &reason)
        }
        guard let result else {
            try Task.checkCancellation()
            throw SliceError(message: reason.map { String(cString: $0) } ?? "Slicing failed.")
        }
        handle = result
        count = Int(oc_count(result))
        size = mesh.size
        self.preset = preset
        estimatedModelMaterial = Self.estimate(result, layers: 0..<count, diameter: nil)
    }

    deinit { oc_destroy(handle) }

    // The first wall group is fixed by the selected sequence. Read just
    // one destination without copying or planning the next layer.
    private func nextWall(after i: Int32) -> CGPoint? {
        let next = i + 1
        guard next < count, preset.walls == 2 else { return nil }
        let n = oc_layer(handle, next).path_count
        let order: [PathKind] = wallSequence == .innerOuter ? [.innerWall, .outerWall] : [.outerWall, .innerWall]
        for kind in order {
            for j in 0..<n {
                let path = oc_path(handle, next, j)
                if path.kind == kind.rawValue, path.count >= 2, let p = path.points?.pointee {
                    return CGPoint(x: Double(p.x), y: Double(p.y))
                }
            }
        }
        return nil
    }

    public func layer(at index: Int) -> Layer? {
        guard (0..<count).contains(index) else { return nil }
        return withExtendedLifetime(self) {
            let i = Int32(index)
            let layer = oc_layer(handle, i)
            let paths: [SlicePath] = (0..<layer.path_count).compactMap { j in
                let path = oc_path(handle, i, j)
                guard let kind = PathKind(rawValue: path.kind), let start = path.points else { return nil }
                let points = UnsafeBufferPointer(start: start, count: Int(path.count)).map {
                    CGPoint(x: Double($0.x), y: Double($0.y))
                }
                return SlicePath(kind: kind, points: points)
            }
            // PerimeterGenerator.cpp reverses the order after layer one
            // in sandwich mode when only two walls are available.
            let outerFirst = wallSequence == .outerInner || (wallSequence == .innerOuterInner && index > 0)
            return Layer(sliceZ: layer.slice_z, printZ: layer.print_z, area: layer.area,
                         wallLengthMM: layer.wall_length_mm, wallVolumeMM3: layer.wall_volume_mm3,
                         paths: paths, outerFirst: preset.walls == 2 ? outerFirst : nil,
                         nextWallEntry: nextWall(after: i),
                         nextPrintRise: index + 1 < count ? oc_layer(handle, i + 1).print_z - layer.print_z : 0)
        }
    }
}

extension SlicedModel {
    /// Nominal volume of generated paths only. Travel and contours have no material.
    public func materialEstimate(at index: Int, filamentDiameterMM: Double? = nil) -> MaterialEstimate? {
        guard (0..<count).contains(index) else { return nil }
        return withExtendedLifetime(self) {
            Self.estimate(handle, layers: index..<(index + 1), diameter: filamentDiameterMM)
        }
    }

    private static func estimate(_ result: OpaquePointer, layers: Range<Int>, diameter: Double?) -> MaterialEstimate? {
        var volumes: [String: Double] = [:]
        for kind in PathKind.allCases where kind != .contour {
            var total = 0.0
            for index in layers {
                let value = oc_volume_mm3(result, Int32(index), kind.rawValue)
                guard value.isFinite, value >= 0 else { return nil }
                total += value
            }
            volumes[String(describing: kind)] = total
        }
        return MaterialEstimate(volumes: volumes, diameter: diameter)
    }
}
