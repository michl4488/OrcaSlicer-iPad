// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-28. See ../AUTHORS.md.
import Foundation

#if canImport(FoundationXML)
import FoundationXML
#endif

/// Archive metadata is descriptive only. Never use it to authorize an export
/// or substitute it for the locally generated engine report.
struct ArchivePlateInfo: Sendable {
    struct Warning: Sendable, Equatable {
        let code: String
        let message: String
        let level: String

        // ABI 45 exposes warning.msg as code and warning.error_code as message.
        // It collapses levels 2 and 3. Restore the original 2.5.4 levels for
        // the reviewable warnings before comparing with bbs_3mf.cpp output.
        static func fromBridge(code: String, message: String, level: Int32) -> Self {
            let original = level == 2 && (message == "1000C001" || message == "1000C003")
                ? "3" : String(level)
            return Self(code: message, message: code, level: original)
        }

        // Original archive levels differ from the live ABI 45 levels.
        var traditionalTimelapse: Bool {
            message == "not_support_traditional_timelapse" &&
                ((code == "10018003" && level == "2") || (code == "1000C003" && level == "3"))
        }

        // Desktop 2.5.4's _handle_start_config_warning reads msg and level only.
        // Explain an incomplete imported record without assigning it a code.
        var explainsTimelapse: Bool {
            traditionalTimelapse || (code.isEmpty && message == "not_support_traditional_timelapse"
                                     && (level == "2" || level == "3"))
        }

        var explainsBedTemperature: Bool {
            code == "1000C001" || (code.isEmpty && message == "bed_temperature_too_high_than_filament"
                                   && level == "3")
        }
    }
    struct Filament: Sendable {
        let slot: String
        let type: String
        let grams: String
    }

    // OrcaSlicer 2.5.4, PrintConfig.hpp and Format/bbs_3mf.cpp.
    // -1 is written when NOT_GENERATE_TIMELAPSE is present.
    enum Timelapse: String, Sendable {
        case unavailable = "-1"
        case traditional = "0"
        case smooth = "1"

        var title: String {
            switch self {
            case .unavailable: "Not generated"
            case .traditional: "Traditional"
            case .smooth: "Smooth"
            }
        }
    }

    var machine: String?
    var timelapse: Timelapse?
    var firstLayerSeconds: Double?
    var supports: Bool?
    var nozzle: String?
    var seconds: Double?
    var grams: Double?
    var outside: Bool?
    var warnings = [Warning]()
    var filaments = [Filament]()

    var timelapseCodes: [String] {
        warnings.filter(\.traditionalTimelapse).map(\.code)
    }

    var needsReview: Bool { outside != false || !warnings.isEmpty }
    var heading: String {
        if outside == true { return "Check plate bounds" }
        if !warnings.isEmpty && warnings.allSatisfy(\.explainsTimelapse) { return "Review timelapse" }
        if warnings.count == 1 && warnings.contains(where: { $0.code == "1000C001" }) { return "Review 1000C001" }
        if !warnings.isEmpty { return "Warnings (\(warnings.count))" }
        return outside == nil ? "Bounds unknown" : "Plate details"
    }

    // The local writer exports one plate as index 1, in processor warning order.
    // This is an additional integrity check after the live export decision.
    static func matchesLocalReport(_ data: Data?, expected: [Warning]) -> Bool {
        let reports = read(data)
        guard reports.count == 1, let plate = reports[1], plate.outside == false else { return false }
        return plate.warnings == expected
    }

    static func read(_ data: Data?) -> [Int: Self] {
        guard let data, !data.isEmpty, data.count <= 2 * 1024 * 1024,
              !data.contains(0), let xml = String(data: data, encoding: .utf8),
              !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY") else { return [:] }
        let parser = XMLParser(data: data)
        let reader = PlateInfoReader()
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse(), parser.parserError == nil, !reader.invalid, reader.stack.isEmpty else { return [:] }
        return reader.plates
    }
}

private final class PlateInfoReader: NSObject, XMLParserDelegate {
    var plates = [Int: ArchivePlateInfo]()
    var stack = [String]()
    var invalid = false
    private var entry = ArchivePlateInfo()
    private var keys = Set<String>()
    private var plate: Int?

    private func reject(_ parser: XMLParser) {
        invalid = true
        parser.abortParsing()
    }

    private func number(_ string: String) -> Double? {
        guard let value = Double(string), value.isFinite, value >= 0 else { return nil }
        return value
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes values: [String: String] = [:]) {
        guard stack.count < 16, !Task.isCancelled,
              !stack.isEmpty || name == "config" else { return reject(parser) }
        stack.append(name)
        if name == "plate" {
            guard stack == ["config", "plate"] else { return reject(parser) }
            entry = ArchivePlateInfo()
            keys.removeAll()
            plate = nil
            return
        }
        guard stack.count == 3, stack[1] == "plate" else {
            if name == "warning" { reject(parser) }
            return
        }
        switch name {
        case "metadata":
            guard let key = values["key"], let value = values["value"] else { return }
            guard ["index", "prediction", "weight", "outside", "printer_model_id", "nozzle_diameters",
                   "first_layer_time", "support_used", "timelapse_type"].contains(key)
            else { return }
            guard keys.insert(key).inserted, value.utf8.count <= 256 else { return reject(parser) }
            switch key {
            case "index":
                guard let index = Int(value), String(index) == value else { return reject(parser) }
                plate = index
            case "first_layer_time": entry.firstLayerSeconds = number(value)
            case "support_used": entry.supports = ["true": true, "false": false][value.lowercased()]
            case "timelapse_type": entry.timelapse = ArchivePlateInfo.Timelapse(rawValue: value)
            case "prediction": entry.seconds = number(value)
            case "weight": entry.grams = number(value)
            case "outside": entry.outside = ["true": true, "false": false][value.lowercased()]
            case "printer_model_id", "nozzle_diameters":
                let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return }
                if key == "printer_model_id" { entry.machine = text }
                else { entry.nozzle = text }
            default: break
            }
        case "warning":
            guard entry.warnings.count < 256 else { return reject(parser) }
            entry.warnings.append(.init(code: String((values["error_code"] ?? "").prefix(128)),
                                        message: String((values["msg"] ?? "Unspecified warning").prefix(2048)),
                                        level: String((values["level"] ?? "?").prefix(16))))
        case "filament":
            guard entry.filaments.count < 256 else { return reject(parser) }
            entry.filaments.append(.init(slot: String((values["id"] ?? "?").prefix(16)),
                                         type: String((values["type"] ?? "Unknown").prefix(64)),
                                         grams: String((values["used_g"] ?? "?").prefix(32))))
        default: break
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard stack.popLast() == name else { return reject(parser) }
        if name == "plate" {
            guard let plate, (1...256).contains(plate), plates[plate] == nil else { return reject(parser) }
            plates[plate] = entry
        }
    }
}

struct ToolpathOpen: Identifiable, Sendable {
    let id = UUID()
    let url: URL
    var source: PlateFileSource?
    var plate: Int?
    #if os(iOS)
    // Keep the verified private snapshot alive until the preview owns a copy.
    var retainedCopy: GcodeCopy? = nil
    #endif

    static func packaged(_ url: URL) -> Bool {
        url.lastPathComponent.lowercased().hasSuffix(".gcode.3mf")
    }

    static func accepts(_ url: URL) -> Bool {
        url.isFileURL && (packaged(url) || ["gcode", "g", "gco", "ngc"].contains(url.pathExtension.lowercased()))
    }
}

enum PlateReadError: Error, LocalizedError {
    case unsupported, tooLarge, corrupt, missing, storage

    var errorDescription: String? {
        switch self {
        case .unsupported: "Choose a local G-code or sliced .gcode.3mf file."
        case .tooLarge: "The archive or plate exceeds the preview limit. Try a smaller plate."
        case .corrupt: "The embedded toolpath is incomplete or its checksum does not match."
        case .missing: "No matching sliced plate found. Open model projects in Prepare."
        case .storage: "Could not read the file. Check local storage and Files access."
        }
    }
}

/// Keep each file alive across asynchronous and queued reads. No archive member
/// name ever becomes a filesystem path. A new open cannot remove a previous read.
final class PlateFileSource: Identifiable, Sendable {
    struct Entry: Identifiable, Sendable {
        let id: Int
        let bytes: Int64
        var size: String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
    }

    let id = UUID()
    let file: URL
    let name: String
    let reports: [Int: ArchivePlateInfo]
    let entries: [Entry]
    var packaged: Bool { !entries.isEmpty }

    init(_ url: URL, metadata: (URL) -> Data? = { _ in nil }, list: (URL) throws -> [Int64]) throws {
        guard ToolpathOpen.accepts(url) else { throw PlateReadError.unsupported }
        let archive = ToolpathOpen.packaged(url)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let files = FileManager.default
        let copy = root.appendingPathComponent(archive ? "source.gcode.3mf" : "source.gcode")
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        do {
            let info = try files.attributesOfItem(atPath: url.path)
            guard info[.type] as? FileAttributeType == .typeRegular,
                  let bytes = (info[.size] as? NSNumber)?.int64Value, bytes > 0 else { throw PlateReadError.storage }
            guard bytes <= (archive ? 2_147_483_648 : 536_870_912) else { throw PlateReadError.tooLarge }
            try Task.checkCancellation()
            try files.copyItem(at: url, to: copy)
            try Task.checkCancellation()
            let slots = archive ? try list(copy) : []
            entries = slots.enumerated().compactMap { index, size in
                size > 0 ? Entry(id: index + 1, bytes: size) : nil
            }
            if archive && entries.isEmpty { throw PlateReadError.missing }
            reports = archive ? ArchivePlateInfo.read(metadata(copy)) : [:]
            file = copy
            name = url.lastPathComponent
        } catch {
            try? files.removeItem(at: root)
            throw error
        }
    }

    deinit { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
}

final class OpenToolpath: Sendable {
    let source: PlateFileSource
    let plate: Int?
    let url: URL
    var title: String {
        if let plate { return "\(source.name) · Plate \(plate)" }
        return source.name
    }

    init(source: PlateFileSource, plate: Int?, extract: (URL, Int, URL) throws -> Void) throws {
        self.source = source
        self.plate = plate
        guard source.packaged else {
            guard plate == nil else { throw PlateReadError.missing }
            url = source.file
            return
        }
        guard let plate, let entry = source.entries.first(where: { $0.id == plate }) else {
            throw PlateReadError.missing
        }
        let path = source.file.deletingLastPathComponent()
            .appendingPathComponent("\(UUID().uuidString)-plate_\(plate).gcode")
        do {
            try extract(source.file, plate, path)
            try Task.checkCancellation()
            let info = try FileManager.default.attributesOfItem(atPath: path.path)
            guard (info[.size] as? NSNumber)?.int64Value == entry.bytes else { throw PlateReadError.corrupt }
            url = path
        } catch {
            try? FileManager.default.removeItem(at: path)
            throw error
        }
    }

    deinit {
        if plate != nil { try? FileManager.default.removeItem(at: url) }
    }
}

#if os(iOS)
import SwiftUI
import OrcaBridge

private extension ToolpathOpen {
    enum ResultFile: Sendable {
        case select(PlateFileSource)
        case ready(OpenToolpath)
    }

    func read() throws -> ResultFile {
        let input: PlateFileSource
        if let source {
            input = source
        } else {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            input = try PlateFileSource(url, metadata: { EngineGcode.sliceInfo(path: $0.path) }) { file in
                try EngineGcode.archivePlates(path: file.path, plate: 0, destination: "")
            }
        }
        if input.packaged && plate == nil && (input.entries.count > 1 || input.entries[0].bytes > 64 * 1024 * 1024) {
            return .select(input)
        }
        try Task.checkCancellation()
        return .ready(try OpenToolpath(source: input, plate: plate ?? input.entries.first?.id) { file, number, target in
            _ = try EngineGcode.archivePlates(path: file.path, plate: number, destination: target.path)
        })
    }
}

/// Shared picker for Preview and desktop comparison.
struct PlateFileLoader: ViewModifier {
    @Binding var request: ToolpathOpen?
    var generation: SlicePreviewKey? = nil
    let install: @MainActor (OpenToolpath) async -> Void
    @State private var choices: PlateFileSource?
    @State private var failure: String?

    func body(content: Content) -> some View {
        content
            .overlay {
                if request != nil {
                    VStack(spacing: 12) {
                        ProgressView("Opening toolpath…")
                        Button("Cancel") { request = nil }.frame(minHeight: 44)
                    }
                    .padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .onChange(of: generation) {
                request = nil
                choices = nil
            }
            .task(id: request?.id) {
                guard let pending = request else { return }
                choices = nil
                let worker = Task.detached(priority: .userInitiated) { try pending.read() }
                let result = await withTaskCancellationHandler {
                    await worker.result
                } onCancel: { worker.cancel() }
                guard !Task.isCancelled, request?.id == pending.id else { return }
                request = nil
                switch result {
                case .success(.select(let source)): choices = source
                case .success(.ready(let file)): await install(file)
                case .failure(let error):
                    failure = (error as? PlateReadError)?.localizedDescription ?? error.localizedDescription
                }
            }
            .sheet(item: $choices) { source in
                NavigationStack {
                    List {
                        Section {
                            ForEach(source.entries) { plate in
                                Button {
                                    choices = nil
                                    request = ToolpathOpen(url: source.file, source: source, plate: plate.id)
                                } label: {
                                    HStack {
                                        Label("Plate \(plate.id)", systemImage: "square.stack.3d.up")
                                        Spacer()
                                        if source.reports[plate.id]?.needsReview != false {
                                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                                .accessibilityLabel("Check plate report")
                                        }
                                        Text(plate.size).foregroundStyle(.secondary)
                                    }.frame(minHeight: 44)
                                }
                            }
                        } header: {
                            Text(source.name)
                        } footer: {
                            Text("Only the selected toolpath is loaded. Large plates may exceed available memory.")
                        }
                    }
                    .navigationTitle("Choose plate")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choices = nil } }
                    }
                }
                .presentationDetents([.medium, .large])
            }
            .alert("Cannot open toolpath", isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } }
            )) { Button("OK") { failure = nil } } message: { Text(failure ?? "") }
    }
}

/// Use the same warnings for an external preview and a comparison reference.
struct ArchiveReportButton: View {
    let file: OpenToolpath
    @State private var showing = false

    var body: some View {
        if let plate = file.plate {
            let report = file.source.reports[plate]
            Button {
                showing = true
            } label: {
                Label(report?.heading ?? "Report unavailable",
                      systemImage: report?.needsReview == false ? "info.circle" : "exclamationmark.triangle.fill")
                    .foregroundStyle(report?.needsReview == false ? Color.accentColor : Color.orange)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("preview.archiveReport")
            .sheet(isPresented: $showing) {
                NavigationStack {
                    Form {
                        Section {
                            Text(file.title)
                            Text("Archive metadata only. It cannot verify safe printer limits or authorize printing.")
                                .foregroundStyle(.secondary)
                        }
                        if let report {
                            if report.outside != false {
                                Label(report.outside == true ? "Toolpath outside the print area." : "Plate bounds unknown.",
                                      systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            }
                            if report.warnings.contains(where: \.explainsTimelapse) {
                                Section("Traditional timelapse") {
                                    Text("This plate may show surface marks if traditional timelapse is enabled. Review the original process and slice again after any changes.")
                                    Text("Smooth timelapse requires a prime tower on every layer. Changing the current process cannot change this archive.")
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                                .accessibilityIdentifier("preview.archiveTimelapse")
                            }
                            Section("Recorded warnings") {
                                if report.warnings.isEmpty { Text("No warnings listed in this report.") }
                                ForEach(report.warnings.indices, id: \.self) { i in
                                    let warning = report.warnings[i]
                                    VStack(alignment: .leading, spacing: 6) {
                                        if warning.code.isEmpty {
                                            Text("Level \(warning.level) · No code recorded").bold()
                                        } else {
                                            Text("Level \(warning.level) · \(warning.code)").bold()
                                        }
                                        Text(verbatim: warning.message).textSelection(.enabled)
                                        if warning.explainsBedTemperature {
                                            Text("Review bed temperature, filament limits and enclosure conditions.")
                                                .foregroundStyle(.orange)
                                        }
                                    }
                                }
                            }
                            Section("Slice estimates") {
                                LabeledContent("Printer model ID", value: report.machine ?? "Unknown")
                                LabeledContent("Nozzle (mm)", value: report.nozzle ?? "Unknown")
                                LabeledContent("Timelapse", value: report.timelapse?.title ?? "Unknown")
                                if let supports = report.supports {
                                    LabeledContent("Support used", value: supports ? "Yes" : "No")
                                }
                                if let first = report.firstLayerSeconds {
                                    LabeledContent("First layer time", value: String(format: "%.1f min", first / 60))
                                }
                                if let seconds = report.seconds {
                                    LabeledContent("Print time", value: String(format: "%.1f min", seconds / 60))
                                }
                                if let grams = report.grams {
                                    LabeledContent("Total weight", value: String(format: "%.2f g", grams))
                                }
                                ForEach(report.filaments.indices, id: \.self) { i in
                                    let filament = report.filaments[i]
                                    LabeledContent("T\(filament.slot) · \(filament.type)", value: "\(filament.grams) g")
                                }
                            }
                        } else {
                            Text("No readable report for this plate. Check warnings in the original slicer.")
                        }
                    }
                    .navigationTitle("Plate \(plate)")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showing = false } }
                    }
                }
            }
        }
    }
}

struct ExternalPlateBar: View {
    @Environment(AppEnvironment.self) private var environment
    let file: OpenToolpath

    var body: some View {
        HStack {
            Label(file.source.name, systemImage: "doc.text").lineLimit(1).truncationMode(.middle)
            Spacer()
            if let number = file.plate {
                ArchiveReportButton(file: file)
                Menu {
                    ForEach(file.source.entries) { plate in
                        Button {
                            environment.toolpathOpen = ToolpathOpen(url: file.source.file, source: file.source, plate: plate.id)
                        } label: {
                            Label("Plate \(plate.id) · \(plate.size)", systemImage: number == plate.id ? "checkmark" : "square")
                        }
                        .disabled(number == plate.id)
                    }
                } label: { Text("Plate \(number)").frame(minHeight: 44) }
                .disabled(file.source.entries.count < 2)
            }
            if let job = environment.slicing.lastOutcome?.jobID {
                Button("Last slice") {
                    environment.restoreSlicedPreview = SlicePreviewKey(job: job, explicitly: true)
                }.frame(minHeight: 44)
            }
        }
        .font(.subheadline)
        .padding(.horizontal)
        .background(.bar)
        .accessibilityIdentifier("preview.externalPlate")
    }
}
#endif
