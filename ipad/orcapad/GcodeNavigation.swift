// SPDX-License-Identifier: AGPL-3.0-only
// Adapted from OrcaSlicer #17171 by Noisyfox, yw4z and raistlin7447.
import Foundation

/// Source lines are one-based. A segment index is zero-based, Metal progress is a count.
struct GcodeNavigation: Sendable {
    struct Destination: Equatable, Sendable {
        let layer: Int
        let progress: Int
        let segment: Int
    }

    let lines: [UInt32]
    private let starts: [Int]
    private let runs: [Range<Int>]

    init(lines: [UInt32], starts: [Int]) {
        self.lines = lines
        self.starts = starts
        // Keep the common sorted case allocation-light. A special event can refer
        // to an earlier line. Split there instead of sorting millions of segments.
        var spans: [Range<Int>] = []
        var start = 0
        for i in lines.indices.dropFirst() where lines[i] < lines[i - 1] {
            spans.append(start..<i)
            start = i
        }
        if start < lines.count { spans.append(start..<lines.count) }
        runs = spans
    }

    private func upperBound(_ range: Range<Int>, _ matches: (Int) -> Bool) -> Int {
        var low = range.lowerBound, high = range.upperBound
        while low < high {
            let mid = low + (high - low) / 2
            if matches(mid) { low = mid + 1 } else { high = mid }
        }
        return low
    }

    /// Pin a comment to the preceding command, or the first command in this plate's header.
    /// Pick the LAST vertex of the command, including acceleration subdivisions and arcs.
    func destination(line: Int, scope: Range<Int>) -> Destination? {
        guard line > 0, scope.contains(line), starts.first == 0 else { return nil }
        var before: Int?, after: Int?
        for run in runs {
            let next = upperBound(run) { Int(lines[$0]) <= line }
            if next > run.lowerBound {
                let i = next - 1
                if lines[i] != 0, scope.contains(Int(lines[i])),
                   before.map({ lines[i] >= lines[$0] }) ?? true { before = i }
            }
            if before == nil, next < run.upperBound, scope.contains(Int(lines[next])),
               after.map({ lines[next] <= lines[$0] }) ?? true {
                after = upperBound(next..<run.upperBound) { lines[$0] <= lines[next] } - 1
            }
        }
        guard let segment = before ?? after else { return nil }
        let layer = upperBound(starts.indices) { starts[$0] <= segment } - 1
        guard starts.indices.contains(layer) else { return nil }
        return Destination(layer: layer, progress: segment - starts[layer] + 1, segment: segment)
    }

    /// Sparse byte offsets let the existing reader seek directly into long layers.
    struct Pages: Sendable, Equatable {
        static let size = 200
        private(set) var offsets: [UInt64] = []

        mutating func record(line: Int, offset: UInt64) {
            if line % Self.size == 0 { offsets.append(offset) }
        }

        func position(line: Int, count: Int) -> Int? {
            guard line > 0, line <= count else { return nil }
            let page = (line - 1) / Self.size
            return offsets.indices.contains(page) ? page : nil
        }

        func bytes(page: Int, size: UInt64) -> Range<UInt64>? {
            guard offsets.indices.contains(page) else { return nil }
            let end = page + 1 < offsets.count ? offsets[page + 1] : size
            guard offsets[page] < end, end <= size else { return nil }
            return offsets[page]..<end
        }
    }
}
