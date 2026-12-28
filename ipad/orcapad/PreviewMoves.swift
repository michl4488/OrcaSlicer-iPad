// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. See ../AUTHORS.md.
import Foundation

/// Metal draws a prefix of this layer. Position zero is before its first segment.
struct PreviewMoves {
    let first: Int
    let count: Int

    init?(first: Int, count: Int, total: Int) {
        guard first >= 0, first <= total, count > 0, count <= total - first else { return nil }
        self.first = first
        self.count = count
    }

    func position(_ text: String) -> Int? {
        guard let value = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)),
              (0...count).contains(value) else { return nil }
        return value
    }

    func percentage(_ percent: Int) -> Int? {
        guard (0...100).contains(percent) else { return nil }
        // Round to the nearest segment without overflowing count * percent.
        return (count / 100) * percent + ((count % 100) * percent + 50) / 100
    }

    func segment(at position: Int) -> Int? {
        guard (1...count).contains(position) else { return nil }
        return first + (position - 1)
    }

    /// Float bounds match the precision used by the engine's toolpath fields.
    struct Limits {
        let minimum: Float?
        let maximum: Float?

        init?(_ lower: Double?, _ upper: Double?) {
            minimum = lower.map { Float($0) }
            maximum = upper.map { Float($0) }
            if let minimum, !minimum.isFinite { return nil }
            if let maximum, !maximum.isFinite { return nil }
            if let lower, let upper, lower > upper { return nil }
        }

        func includes(_ value: Float) -> Bool {
            value.isFinite && value >= (minimum ?? -.infinity) && value <= (maximum ?? .infinity)
        }
    }

    /// Keep the first occurrence of a tie. Never retain a list of matching moves.
    func extreme(highest: Bool, value: (Int) -> Float?) -> Int? {
        var best: Float?
        var position: Int?
        for offset in 0..<count {
            guard let candidate = value(first + offset), candidate.isFinite else { continue }
            if let best, highest ? candidate <= best : candidate >= best { continue }
            best = candidate
            position = offset + 1
        }
        return position
    }

    static func length(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Double? {
        let delta = SIMD3<Double>(end) - SIMD3<Double>(start)
        let distance = hypot(hypot(delta.x, delta.y), delta.z)
        return distance.isFinite ? distance : nil
    }

    /// Check only on request, without copying or indexing the whole toolpath.
    func seek(from position: Int, forward: Bool, matches: (Int) -> Bool) -> Int? {
        guard (0...count).contains(position) else { return nil }
        var cursor = position
        while forward ? cursor < count : cursor > 1 {
            cursor += forward ? 1 : -1
            if matches(first + (cursor - 1)) { return cursor }
        }
        return nil
    }
}

/// One streaming pass over a layer selection. Only per-tool and per-role totals survive.
struct MoveInterval {
    enum Kind { case extrusion, travel, retract, toolChange, other }

    struct Sample {
        let kind: Kind
        let tool: UInt8
        let role: UInt8
        let start: SIMD3<Float>
        let end: SIMD3<Float>
        let point: Bool
        let seconds: Float
        let flow: Float
    }

    struct Peak {
        let position: Int
        let value: Double
    }

    struct Total {
        var count = 0
        var distance = 0.0
        var first: Int?
        var last: Int?

        mutating func record(_ position: Int, _ length: Double) {
            if first == nil { first = position }
            last = position
            count += 1
            distance += length
        }
    }

    let range: ClosedRange<Int>
    private(set) var extrusions = Total()
    private(set) var travel = Total()
    private(set) var tools = [UInt8: Total]()
    private(set) var roles = [UInt8: Total]()
    private(set) var retractions = 0
    private(set) var changes = 0
    private(set) var longestTravel: Peak?
    private(set) var longestTime: Peak?
    private(set) var peakFlow: Peak?
    private(set) var seconds = 0.0
    private(set) var unknownTime = 0
    private(set) var low: SIMD3<Float>?
    private(set) var high: SIMD3<Float>?
    private(set) var processed = 0

    init?(_ first: Int, _ last: Int, in moves: PreviewMoves) {
        guard first > 0, first <= last, last <= moves.count else { return nil }
        range = first...last
    }

    mutating func append(_ sample: Sample) -> Bool {
        guard processed < range.count else { return false }
        let position = range.lowerBound + processed
        let length: Double
        if sample.point {
            length = 0
        } else {
            guard let distance = PreviewMoves.length(from: sample.start, to: sample.end) else { return false }
            length = distance
        }
        switch sample.kind {
        case .travel:
            travel.record(position, length)
            if length > (longestTravel?.value ?? 0) {
                longestTravel = Peak(position: position, value: length)
            }
        case .extrusion:
            guard !sample.point else { return false }
            extrusions.record(position, length)
            tools[sample.tool, default: Total()].record(position, length)
            roles[sample.role, default: Total()].record(position, length)
            let flow = Double(sample.flow)
            if flow.isFinite, flow > (peakFlow?.value ?? 0) {
                peakFlow = Peak(position: position, value: flow)
            }
            var lower = low ?? sample.start
            var upper = high ?? sample.start
            for axis in 0..<3 {
                lower[axis] = min(lower[axis], sample.start[axis], sample.end[axis])
                upper[axis] = max(upper[axis], sample.start[axis], sample.end[axis])
            }
            low = lower
            high = upper
        case .retract: retractions += 1
        case .toolChange: changes += 1
        case .other: break
        }
        let time = Double(sample.seconds)
        if time.isFinite, time >= 0 {
            seconds += time
            if time > (longestTime?.value ?? 0) { longestTime = Peak(position: position, value: time) }
        } else { unknownTime += 1 }
        processed += 1
        return true
    }
}

/// Playback navigates a prefix of one engine layer. No toolpath data is copied.
struct PreviewPlayback {
    enum Rate: Int, CaseIterable {
        case half = 100, normal = 50, double = 25
        var label: String {
            switch self {
            case .half: "0.5×"
            case .normal: "1×"
            case .double: "2×"
            }
        }
    }

    let bounds: ClosedRange<Int>
    let reverse: Bool
    let step: Int

    init?(count: Int, range: ClosedRange<Int>?, reverse: Bool, precise: Bool) {
        guard count > 0 else { return nil }
        let limits = range ?? 0...count
        guard limits.lowerBound >= 0, limits.upperBound <= count,
              limits.lowerBound < limits.upperBound else { return nil }
        bounds = limits
        self.reverse = reverse
        let length = limits.upperBound - limits.lowerBound
        step = precise ? 1 : (length - 1) / 240 + 1
    }

    func start(at cursor: Int) -> Int {
        if bounds.contains(cursor), cursor != (reverse ? bounds.lowerBound : bounds.upperBound) {
            return cursor
        }
        return reverse ? bounds.upperBound : bounds.lowerBound
    }

    func next(after cursor: Int) -> Int? {
        guard bounds.contains(cursor) else { return nil }
        let distance = reverse ? cursor - bounds.lowerBound : bounds.upperBound - cursor
        guard distance > 0 else { return nil }
        let amount = min(step, distance)
        return reverse ? cursor - amount : cursor + amount
    }
}

#if os(iOS)
import SwiftUI
import OrcaBridge

private struct MoveIntervalView: View {
    let store: GcodePreviewStore
    let moves: PreviewMoves
    let cursor: Int?
    let jump: (Int) -> Void
    private let identity: String?
    private let layer: Int
    @State private var first: String
    @State private var last: String
    @State private var report: MoveInterval?
    @State private var request: UUID?
    @State private var errorText: String?

    init(store: GcodePreviewStore, moves: PreviewMoves, cursor: Int?, jump: @escaping (Int) -> Void) {
        self.store = store
        self.moves = moves
        self.cursor = cursor
        self.jump = jump
        identity = store.loadedIdentity
        layer = store.upperLayer
        _first = State(initialValue: "1")
        _last = State(initialValue: String(moves.count))
    }

    private var current: Bool {
        guard let identity, identity == store.loadedIdentity, store.upperLayer == layer,
              let info = store.layer(at: layer) else { return false }
        return info.firstSegment == moves.first && info.segmentCount == moves.count
    }

    private var selection: MoveInterval? {
        guard let a = moves.position(first), let b = moves.position(last) else { return nil }
        return MoveInterval(a, b, in: moves)
    }

    var body: some View {
        Form {
            if current {
                Section {
                    LabeledContent("First move") { TextField("First", text: $first) }
                    LabeledContent("Last move") { TextField("Last", text: $last) }
                    HStack {
                        Button("Whole layer") { first = "1"; last = String(moves.count) }
                        if let cursor, cursor > 0 {
                            Spacer()
                            Button("Through \(cursor)") { first = "1"; last = String(cursor) }
                            Spacer()
                            Button("From \(cursor)") { first = String(cursor); last = String(moves.count) }
                        }
                    }
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
                } header: {
                    Text("Layer \(layer + 1) · Moves 1–\(moves.count)")
                } footer: {
                    Text("Both endpoints are included. Measures the original paths, including moves hidden in Preview. Jumping keeps your filters.")
                }
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .disabled(request != nil)
                if request != nil {
                    ProgressView("Measuring moves…")
                    Button("Cancel measurement") { request = nil }
                } else {
                    Button("Measure range") { report = nil; errorText = nil; request = UUID() }
                        .disabled(selection == nil)
                        .accessibilityIdentifier("preview.measureRange")
                    if selection == nil { Text("Enter two moves in ascending order, starting at 1.") }
                    if let errorText { Text(errorText).foregroundStyle(.red) }
                }
                if let report { results(report) }
            } else {
                Text("The preview changed. Reopen this panel on the desired layer.")
            }
        }
        .navigationTitle("Measure toolpaths")
        .onChange(of: first) { report = nil; errorText = nil }
        .onChange(of: last) { report = nil; errorText = nil }
        .task(id: request) {
            guard let request else { return }
            await measure(request)
        }
    }

    private func measure(_ token: UUID) async {
        defer { if request == token { request = nil } }
        guard var summary = selection, current, let path = store.toolpath else { return }
        for position in summary.range {
            if summary.processed % 1024 == 0 {
                await Task.yield()
                guard request == token, !Task.isCancelled, current else { return }
            }
            guard let index = moves.segment(at: position), index < path.segments.count else {
                errorText = "The selected path is incomplete."
                return
            }
            let segment = path.segments[index]
            let kind: MoveInterval.Kind
            switch segment.moveType {
            case .extrude: kind = .extrusion
            case .travel: kind = .travel
            case .retract: kind = .retract
            case .toolChange: kind = .toolChange
            default: kind = .other
            }
            guard summary.append(.init(kind: kind, tool: segment.extruder, role: segment.role,
                                       start: segment.start, end: segment.end, point: segment.isPoint,
                                       seconds: segment.timeSeconds, flow: segment.actualVolumetricRate)) else {
                errorText = "Invalid path geometry. No partial totals are shown."
                return
            }
        }
        if current && !Task.isCancelled && request == token { report = summary }
    }

    @ViewBuilder
    private func results(_ result: MoveInterval) -> some View {
        Section {
            LabeledContent("Extruding path", value: distance(result.extrusions))
            LabeledContent("Travel", value: distance(result.travel))
            LabeledContent("Retractions", value: String(result.retractions))
            LabeledContent("Tool changes", value: String(result.changes))
            LabeledContent("Known move time", value: String(format: "%.3f s", result.seconds))
            if result.unknownTime > 0 {
                Text("\(result.unknownTime) moves have invalid time estimates.")
            }
            if let low = result.low, let high = result.high {
                ForEach(0..<3, id: \.self) { axis in
                    LabeledContent("Extrusion \(["X", "Y", "Z"][axis])", value:
                        String(format: "%.3f … %.3f mm", low[axis], high[axis]))
                }
            }
        } header: {
            Text("Moves \(result.range.lowerBound)–\(result.range.upperBound)")
        } footer: {
            Text("Distances follow preview segment centerlines, without bead width. They are not filament consumption. Time and flow are engine estimates. Zero can mean unavailable.")
        }
        Section("Jump to move") {
            jumpButton("First", result.range.lowerBound)
            jumpButton("Last", result.range.upperBound)
            peak("Longest travel", result.longestTravel, "mm")
            peak("Longest move time", result.longestTime, "s")
            peak("Peak actual flow", result.peakFlow, "mm³/s")
        }
        if !result.tools.isEmpty {
            Section("Extrusion by tool") {
                ForEach(result.tools.keys.sorted(), id: \.self) { tool in
                    if let total = result.tools[tool] { breakdown("T\(tool)", total) }
                }
            }
            Section("Extrusion by line type") {
                ForEach(result.roles.keys.sorted(), id: \.self) { role in
                    if let total = result.roles[role] { breakdown(ToolpathRole.name(role), total) }
                }
            }
        }
    }

    private func distance(_ total: MoveInterval.Total) -> String {
        String(format: "%.3f mm", total.distance) + " · \(total.count) moves"
    }

    private func breakdown(_ label: String, _ total: MoveInterval.Total) -> some View {
        DisclosureGroup {
            if let first = total.first { jumpButton("First", first) }
            if let last = total.last, last != total.first { jumpButton("Last", last) }
        } label: {
            VStack(alignment: .leading) {
                Text(label)
                Text(distance(total)).font(.caption)
            }
        }
    }

    @ViewBuilder
    private func peak(_ name: String, _ peak: MoveInterval.Peak?, _ unit: String) -> some View {
        if let peak {
            jumpButton(name + " · " + String(format: "%.3f", peak.value) + " " + unit, peak.position)
        }
    }

    private func jumpButton(_ title: String, _ position: Int) -> some View {
        Button {
            guard current else { return }
            jump(position)
        } label: {
            LabeledContent(title, value: "#\(position)").frame(minHeight: 44)
        }
    }
}

struct PreviewMovesView: View {
    private typealias Kind = ToolpathSegment.MoveType
    private let store: GcodePreviewStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String
    @State private var kind: Kind = .seam
    @State private var role: UInt8?
    @State private var message: String?
    @State private var visibleOnly = false
    @State private var searchTool: UInt8?
    @State private var metric: ToolpathColorMode = .speed
    @State private var minimum = ""
    @State private var maximum = ""

    private static let metrics: [ToolpathColorMode] = [
        .speed, .actualSpeed, .volumetricRate, .actualVolumetricRate, .lineWidth, .layerHeight,
        .fanSpeed, .temperature, .pressureAdvance, .acceleration, .jerk, .layerTime
    ]

    private func reading(_ mode: ToolpathColorMode, _ segment: ToolpathSegment) -> Float {
        switch mode {
        case .speed: segment.feedrate
        case .actualSpeed: segment.actualFeedrate
        case .volumetricRate: segment.volumetricRate
        case .actualVolumetricRate: segment.actualVolumetricRate
        case .lineWidth: segment.width
        case .layerHeight: segment.height
        case .fanSpeed: segment.fanSpeed
        case .temperature: segment.temperature
        case .pressureAdvance: segment.pressureAdvance
        case .acceleration: segment.acceleration
        case .jerk: segment.jerk
        case .layerTime, .layerTimeLog: segment.layerDuration
        case .tool: Float(segment.extruder)
        case .feature, .colorPrint: .nan
        }
    }

    private func bound(_ input: String) -> Double? {
        input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : CalibrationNumber.parse(input) ?? .nan
    }

    private var limits: PreviewMoves.Limits? {
        PreviewMoves.Limits(bound(minimum), bound(maximum))
    }

    init(store: GcodePreviewStore) {
        self.store = store
        _draft = State(initialValue: String(store.topLayerProgress))
    }

    private static let kinds: [Kind] = [
        .seam, .retract, .unretract, .travel, .wipe, .extrude,
        .toolChange, .colorChange, .pausePrint, .customGCode
    ]

    private func title(_ type: Kind) -> String {
        switch type {
        case .seam: return "Seam"
        case .retract: return "Retract"
        case .unretract: return "Unretract"
        case .travel: return "Travel"
        case .wipe: return "Wipe"
        case .extrude: return "Extrusion"
        case .toolChange: return "Tool change"
        case .colorChange: return "Color change"
        case .pausePrint: return "Pause"
        case .customGCode: return "Custom G-code"
        @unknown default: return "Unknown"
        }
    }

    private func hiddenByFilter(_ segment: ToolpathSegment) -> Bool {
        switch segment.moveType {
        case .seam: return !store.showSeams
        case .retract, .unretract: return !store.showRetractions
        case .toolChange, .colorChange, .pausePrint, .customGCode: return !store.showToolChanges
        case .wipe: return !store.showWipes
        case .travel: return !store.showTravel
        case .extrude: return store.hiddenRoles.contains(segment.role)
        @unknown default: return false
        }
    }

    private var moves: PreviewMoves? {
        guard let layer = store.layer(at: store.upperLayer), let path = store.toolpath else { return nil }
        return PreviewMoves(first: layer.firstSegment, count: layer.segmentCount, total: path.segments.count)
    }

    private func matches(_ segment: ToolpathSegment) -> Bool {
        segment.moveType == kind && (kind != .extrude || role == nil || segment.role == role)
            && (searchTool == nil || searchTool == segment.extruder)
            && (!visibleOnly || !hiddenByFilter(segment))
    }

    private func findExtreme(highest: Bool) {
        guard let moves, let path = store.toolpath, let limits else { return }
        let match = moves.extreme(highest: highest) { index in
            let segment = path.segments[index]
            guard matches(segment) else { return nil }
            let value = reading(metric, segment)
            return limits.includes(value) ? value : nil
        }
        guard let match else {
            message = "No matching extrusion on this layer."
            return
        }
        message = nil
        draft = String(match)
    }

    private func search(_ forward: Bool) {
        guard let moves, let cursor = moves.position(draft), let path = store.toolpath else { return }
        let selected = metric
        let interval = limits
        let match = moves.seek(from: cursor, forward: forward) { index in
            let segment = path.segments[index]
            guard matches(segment) else { return false }
            if kind != .extrude { return true }
            guard let interval else { return false }
            return (interval.minimum == nil && interval.maximum == nil)
                || interval.includes(reading(selected, segment))
        }
        guard let match else {
            message = forward ? "No later match on this layer." : "No earlier match on this layer."
            return
        }
        draft = String(match)
    }

    private func apply() {
        guard let position = moves?.position(draft) else { return }
        store.setTopLayerProgress(position)
        dismiss()
    }

    var body: some View {
        NavigationStack {
            Form {
                if let moves {
                    let cursor = moves.position(draft)
                    Section("Layer \(store.upperLayer + 1) · Moves 0–\(moves.count)") {
                        HStack {
                            Button("Start") { draft = "0" }.frame(minHeight: 44)
                            TextField("Move", text: $draft)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.center)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit(apply)
                                .accessibilityIdentifier("preview.moveInput")
                            Button("End") { draft = String(moves.count) }.frame(minHeight: 44)
                        }
                        .buttonStyle(.borderless)
                        HStack {
                            ForEach([25, 50, 75], id: \.self) { percent in
                                Button("\(percent)%") {
                                    if let value = moves.percentage(percent) { draft = String(value) }
                                }
                                .frame(maxWidth: .infinity, minHeight: 44)
                            }
                        }
                        .buttonStyle(.borderless)
                        if cursor == nil {
                            Text("Enter a whole number in the range above.")
                        }
                    }
                    NavigationLink {
                        MoveIntervalView(store: store, moves: moves, cursor: cursor) { target in
                            store.setTopLayerProgress(target)
                            dismiss()
                        }
                    } label: {
                        Label("Measure toolpaths…", systemImage: "ruler")
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("preview.moveRange")
                    Section("Find on this layer") {
                        Picker("Move type", selection: $kind) {
                            ForEach(Self.kinds, id: \.self) { type in
                                Text(title(type)).tag(type)
                            }
                        }
                        if kind == .extrude {
                            Picker("Line type", selection: $role) {
                                Text("All").tag(nil as UInt8?)
                                ForEach(store.roles) { item in
                                    Text(ToolpathRole.name(item.role)).tag(Optional(item.role))
                                }
                            }
                        }
                        if kind == .extrude { metricControls }
                        Toggle("Visible moves only", isOn: $visibleOnly)
                        if let searchTool {
                            Button("Search all tools instead of T\(searchTool)") { self.searchTool = nil }
                        } else if let cursor, let index = moves.segment(at: cursor), let path = store.toolpath {
                            let tool = path.segments[index].extruder
                            Button("Search only T\(tool)") { searchTool = tool }
                        }
                        HStack {
                            Button("Previous") { search(false) }.frame(minHeight: 44)
                            Spacer()
                            Button("Next") { search(true) }.frame(minHeight: 44)
                        }
                        .buttonStyle(.borderless)
                        .disabled(cursor == nil || (kind == .extrude && limits == nil))
                        if let message { Text(message).foregroundStyle(.secondary) }
                    }
                    if let cursor, let index = moves.segment(at: cursor), let path = store.toolpath {
                        details(path.segments[index])
                    } else if cursor == 0 {
                        Text("Start of layer, before the first move.")
                    }
                }
            }
            .navigationTitle("Jump to move")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Go", action: apply).disabled(moves?.position(draft) == nil)
                }
            }
            .onChange(of: draft) { message = nil }
            .onChange(of: kind) { message = nil }
            .onChange(of: role) { message = nil }
            .onChange(of: visibleOnly) { message = nil }
            .onChange(of: searchTool) { message = nil }
            .onChange(of: metric) {
                minimum = ""
                maximum = ""
                message = nil
            }
            .onChange(of: minimum) { message = nil }
            .onChange(of: maximum) { message = nil }
        }
    }

    @ViewBuilder
    private var metricControls: some View {
        Picker("Measure", selection: $metric) {
            ForEach(Self.metrics) { mode in
                Text("\(mode.rawValue) (\(mode.unit))").tag(mode)
            }
        }
        HStack {
            TextField("Minimum", text: $minimum)
            TextField("Maximum", text: $maximum)
            Text(metric.unit)
        }
        .textFieldStyle(.roundedBorder)
        .keyboardType(.numbersAndPunctuation)
        if limits == nil {
            Text("Enter valid limits in ascending order or leave either field blank.")
        }
        HStack {
            Button("Lowest") { findExtreme(highest: false) }
            Spacer()
            Button("Highest") { findExtreme(highest: true) }
        }
        .frame(minHeight: 44)
        .buttonStyle(.borderless)
        .disabled(limits == nil)
    }

    private func coordinates(_ point: SIMD3<Float>) -> String {
        guard point.x.isFinite, point.y.isFinite, point.z.isFinite else { return "Unavailable" }
        return String(format: "X %.3f  Y %.3f  Z %.3f", point.x, point.y, point.z)
    }

    private func measurement(_ mode: ToolpathColorMode, _ segment: ToolpathSegment) -> some View {
        let value = reading(mode, segment)
        return LabeledContent(mode.rawValue,
            value: value.isFinite ? String(format: "%.3f", value) + " " + mode.unit : "Unavailable")
    }

    @ViewBuilder
    private func details(_ segment: ToolpathSegment) -> some View {
        Section("Selected move") {
            LabeledContent("Move type", value: title(segment.moveType))
            LabeledContent("Tool", value: "T\(segment.extruder)")
            if segment.isExtrusion {
                LabeledContent("Line type", value: ToolpathRole.name(segment.role))
                measurement(.lineWidth, segment)
                measurement(.layerHeight, segment)
            }
            if !segment.isPoint {
                LabeledContent("Start (mm)", value: coordinates(segment.start))
                LabeledContent("Change (mm)", value: coordinates(segment.end - segment.start))
                if let length = PreviewMoves.length(from: segment.start, to: segment.end) {
                    LabeledContent("Segment length", value: String(format: "%.3f mm", length))
                }
            }
            LabeledContent("End (mm)", value: coordinates(segment.end))
            if hiddenByFilter(segment) {
                Text("This move is hidden by the current preview filters. Go keeps those filters.")
                    .foregroundStyle(.secondary)
            }
        }
        if !segment.isPoint {
            Section {
                if segment.timeSeconds.isFinite, segment.timeSeconds >= 0 {
                    LabeledContent("Move time", value: String(format: "%.4f s", segment.timeSeconds))
                }
                measurement(.layerTime, segment)
                measurement(.speed, segment)
                measurement(.actualSpeed, segment)
                if segment.isExtrusion {
                    measurement(.volumetricRate, segment)
                    measurement(.actualVolumetricRate, segment)
                    measurement(.temperature, segment)
                    measurement(.fanSpeed, segment)
                    measurement(.pressureAdvance, segment)
                }
                measurement(.acceleration, segment)
                measurement(.jerk, segment)
            } header: {
                Text("Engine estimates")
            } footer: {
                Text("Actual Speed and Actual Flow are calculated by OrcaSlicer. No printer telemetry is used. Zero may indicate missing data.")
            }
        }
    }
}
#endif
