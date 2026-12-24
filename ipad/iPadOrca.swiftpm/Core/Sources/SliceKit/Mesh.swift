// AGPL v3. STL import, units in millimeters.
import Foundation

public typealias Vertex = SIMD3<Double>
public struct Mesh: Sendable {
    public let points: [Vertex]
    public let low, high: Vertex
    public var triangleCount: Int { points.count / 3 }
    public var size: Vertex { high - low }

    enum Failure: LocalizedError {
        case format, limit
        var errorDescription: String? {
            switch self {
            case .format: return "Invalid STL or model with zero extent."
            case .limit: return "Choose an STL up to 32 MiB with at most 500,000 triangles."
            }
        }
    }

    public init(_ vertices: [Vertex]) throws {
        guard vertices.count <= 1500000 else { throw Failure.limit }
        guard let first = vertices.first, vertices.count % 3 == 0 else { throw Failure.format }
        var a = first, b = first
        for v in vertices {
            for i in 0..<3 {
                guard v[i].isFinite, abs(v[i]) <= 1e6 else { throw Failure.format }
                a[i] = min(a[i], v[i])
                b[i] = max(b[i], v[i])
            }
        }
        guard b.x > a.x, b.y > a.y, b.z > a.z else { throw Failure.format }
        low = a
        high = b
        points = vertices
    }

    public static func read(_ url: URL) throws -> Mesh {
        #if canImport(Darwin)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #endif
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let limit = 32 * 1024 * 1024
        var data = Data()
        while data.count <= limit, let chunk = try file.read(upToCount: min(1 << 20, limit+1-data.count)), !chunk.isEmpty {
            data.append(chunk)
        }
        guard data.count <= limit else { throw Failure.limit }
        var vertices = [Vertex]()
        if data.count >= 84 {
            func word(_ i: Int) -> UInt32 {
                data.withUnsafeBytes { UInt32(littleEndian: $0.loadUnaligned(fromByteOffset: i, as: UInt32.self)) }
            }
            let count = Int(word(80))
            if data.count == 84 + 50 * count {
                guard count <= 500000 else { throw Failure.limit }
                vertices.reserveCapacity(3 * count)
                func number(_ i: Int) -> Double { Double(Float(bitPattern: word(i))) }
                for n in 0..<count {
                    for j in 0..<3 {
                        let i = 96 + 50*n + 12*j
                        vertices.append(Vertex(number(i), number(i+4), number(i+8)))
                    }
                }
                return try Mesh(vertices)
            }
        }
        guard let source = String(data: data, encoding: .utf8) else { throw Failure.format }
        // Keep facet boundaries. A missing vertex must never borrow one
        // from the next triangle, even when the total is a multiple of 3.
        enum State { case outside, solid, facet, loop, endFacet, invalid }
        var state = State.outside
        var count = 0
        source.enumerateLines { line, stop in
            let fields = line.split(maxSplits: 5, whereSeparator: { $0.isWhitespace })
            guard let token = fields.first else { return }
            switch (state, token) {
            case (.outside, "solid"):
                state = .solid
            case (.solid, "endsolid"):
                state = .outside
            case (.solid, "facet") where fields.count == 5 && fields[1] == "normal"
                    && fields.dropFirst(2).allSatisfy({ Double($0)?.isFinite == true }):
                state = .facet
            case (.facet, "outer") where fields.count == 2 && fields[1] == "loop":
                state = .loop
                count = 0
            case (.loop, "vertex") where count < 3 && fields.count == 4:
                guard let x = Double(fields[1]), let y = Double(fields[2]), let z = Double(fields[3])
                else { state = .invalid; stop = true; return }
                vertices.append(Vertex(x,y,z))
                count += 1
                if vertices.count > 1500000 { stop = true }
            case (.loop, "endloop") where count == 3 && fields.count == 1:
                state = .endFacet
            case (.endFacet, "endfacet") where fields.count == 1:
                state = .solid
            default:
                state = .invalid
                stop = true
            }
        }
        if vertices.count > 1500000 { throw Failure.limit }
        guard state == .outside else { throw Failure.format }
        return try Mesh(vertices)
    }

    // Also available without iCloud, the Files picker or an external STL.
    public static func pyramid() throws -> Mesh {
        let v = [Vertex(0,0,0), Vertex(20,0,0), Vertex(20,20,0), Vertex(0,20,0), Vertex(10,10,20)]
        return try Mesh([0,2,1, 0,3,2, 0,1,4, 1,2,4, 2,3,4, 3,0,4].map { v[$0] })
    }
}
