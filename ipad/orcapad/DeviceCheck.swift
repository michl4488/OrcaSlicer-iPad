// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. See ../AUTHORS.md.
import Foundation

/// Session notes only. Neither a loaded mesh nor a GPU proves that the user saw the model.
struct DeviceCheck {
    enum Runtime: String {
        case iPad = "iPad"
        case simulator = "Simulator"
        case other = "Other runtime"
    }

    enum Step: String, CaseIterable {
        case install = "Installed with a development signature"
        case launch = "Launched from the Home Screen"
        case model = "Imported an STL from Files and saw it in Metal"
        case gestures = "Rotated and zoomed the model"
        case pencil = "Painted with Apple Pencil and checked the result"
        case pointer = "Manipulated the model with a mouse or trackpad"
        case keyboard = "Used a keyboard shortcut"
        case slice = "Sliced the current model offline"
        case layers = "Stepped through distinct layers in Preview"
        case export = "Saved and verified plain G-code in Files"
        case archive = "Saved and verified a sliced 3MF in Files"
    }

    enum Result: String, CaseIterable {
        case pending = "Untested"
        case passed = "Pass"
        case failed = "Fail"
    }

    struct Hardware {
        let memory: UInt64
        let processors: Int
        let active: Int
        let thermal: String
        let lowPower: Bool

        var summary: String {
            let gib = String(format: "%.2f", Double(memory) / 1_073_741_824)
            return """
            Physical memory · \(gib) GiB
            Logical CPUs · \(active) active of \(processors)
            Thermal state · \(thermal)
            Low Power Mode · \(lowPower ? "On" : "Off")
            """
        }
    }

    struct Scene {
        let objects: Int
        let instances: Int
        let plates: Int
    }

    /// Local observations belong to one monotonically numbered slice. They
    /// enable manual verification only, never automatic device test passes.
    struct Evidence: Hashable {
        private(set) var job: UInt64?
        private(set) var plain = false
        private(set) var archive = false
        private(set) var layers = 0
        private(set) var navigated = false
        private var position: Int?

        func forJob(_ id: UInt64) -> Self { job == id ? self : Self() }

        private mutating func begin(_ id: UInt64) -> Bool {
            if let job, job > id { return false }
            if job != id {
                self = Self()
                job = id
            }
            return true
        }

        mutating func loaded(job: UInt64, layer: Int, count: Int) {
            guard count > 0, (0..<count).contains(layer), begin(job) else { return }
            if count != layers { navigated = false }
            layers = count
            position = layer
        }

        mutating func navigate(job: UInt64, identity: String?, from: Int, to: Int, count: Int) {
            guard self.job == job, identity == "slice:\(job)", count == layers,
                  position == from, (0..<count).contains(to), from != to else { return }
            position = to
            navigated = true
        }

        mutating func readback(job: UInt64, packaged: Bool, matches: Bool) {
            guard begin(job) else { return }
            if packaged { archive = matches } else { plain = matches }
        }
    }

    struct Slice: Hashable {
        let jobID: UInt64
        let current: Bool
        let bytes: Int64
        let printSeconds: Double
        let warnings: Int
        let critical: Int
        let blocker: String?
        var bedCritical = 0
        var pairedTimelapse = false
        var reviewableCritical: Int { bedCritical + (pairedTimelapse ? 2 : 0) }
        var exportStatus: String {
            if let blocker { return blocker }
            if pairedTimelapse {
                return bedCritical > 0 ? "Local copy only · review 1000C001 and timelapse" : "Local copy only · review timelapse"
            }
            return bedCritical > 0 ? "Local copy only · review 1000C001" : "Eligible for file checks"
        }
        var evidence = Evidence()
        var checks: Evidence { evidence.forJob(jobID) }

        var summary: String {
            guard current else { return "Slice · No longer current" }
            let estimate = String(format: "%.1f", printSeconds)
            return """
            Current G-code · \(bytes) bytes
            Estimated print time · \(estimate) s
            Warnings · \(warnings) total, \(critical) critical
            Export · \(exportStatus)
            Preview · \(checks.layers) layers · \(checks.navigated ? "Layer changed" : "Navigation unconfirmed")
            .gcode · \(checks.plain ? "Byte match" : "No verified copy")
            .gcode.3mf · \(checks.archive ? "Byte match" : "No verified copy")
            """
        }
    }

    let runtime: Runtime
    let version: String
    let source: String
    let system: String
    let metal: String?
    let triangles: Int
    var hardware: Hardware?
    var scene: Scene?
    var slice: Slice?

    func canPass(_ step: Step) -> Bool {
        guard runtime == .iPad else { return false }
        switch step {
        case .install, .launch: return true
        case .model, .gestures, .pencil, .pointer: return triangles > 0 && metal != nil
        case .keyboard: return true
        case .slice, .layers, .export, .archive:
            guard let slice, slice.current, slice.bytes > 0 else { return false }
            if step == .export || step == .archive {
                guard slice.critical == slice.reviewableCritical, slice.blocker == nil else { return false }
                return step == .export ? slice.checks.plain : slice.checks.archive
            }
            return step == .slice || (metal != nil && slice.checks.navigated)
        }
    }

    var summary: String {
        var lines = ["""
        iPad Orca \(version)
        Source · \(source)
        Runtime · \(runtime.rawValue) · \(system)
        Metal device · \(metal ?? "Unavailable")
        Scene triangles · \(triangles)
        """]
        if let hardware { lines.append(hardware.summary) }
        if let scene {
            lines.append("Objects · \(scene.objects) / Instances · \(scene.instances) / Plates · \(scene.plates)")
        }
        lines.append(slice?.summary ?? "Slice · None")
        return lines.joined(separator: "\n")
    }

    func observation(_ step: Step, in answers: [Step: Result]) -> Result {
        let answer = answers[step] ?? .pending
        return answer == .passed && !canPass(step) ? .pending : answer
    }

    func progress(_ answers: [Step: Result]) -> String {
        let results = Step.allCases.map { observation($0, in: answers) }
        let passed = results.filter { $0 == .passed }.count
        let failed = results.filter { $0 == .failed }.count
        return "\(passed) passed · \(failed) failed · \(results.count - passed - failed) untested"
    }

    func report(_ answers: [Step: Result]) -> String {
        guard runtime == .iPad else { return summary + "\nPhysical iPad checks unavailable." }
        let rows = Step.allCases.map { step in
            let result = observation(step, in: answers)
            return "\(step.rawValue) · \(result.rawValue)"
        }
        return ([summary, "Tester observations", progress(answers)] + rows).joined(separator: "\n")
    }
}

#if os(iOS)
import Metal
import OrcaBridge
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct DeviceCheckView: View {
    @Environment(AppEnvironment.self) private var environment
    let version: String
    let source: String

    private var runtime: DeviceCheck.Runtime {
        #if targetEnvironment(simulator)
        return .simulator
        #elseif targetEnvironment(macCatalyst)
        return .other
        #else
        return UIDevice.current.userInterfaceIdiom == .pad && !ProcessInfo.processInfo.isiOSAppOnMac
            ? .iPad : .other
        #endif
    }

    private var hardware: DeviceCheck.Hardware {
        let process = ProcessInfo.processInfo
        let thermal: String = switch process.thermalState {
        case .nominal: "Nominal"
        case .fair: "Fair"
        case .serious: "Serious"
        case .critical: "Critical"
        @unknown default: "Unknown"
        }
        return DeviceCheck.Hardware(memory: process.physicalMemory, processors: process.processorCount,
                                    active: process.activeProcessorCount, thermal: thermal,
                                    lowPower: process.isLowPowerModeEnabled)
    }

    private var slice: DeviceCheck.Slice? {
        guard let outcome = environment.slicing.lastOutcome else { return nil }
        let result = outcome.result
        return DeviceCheck.Slice(
            jobID: outcome.jobID, current: environment.canPrintPlate && environment.slicing.lastFailure == nil,
            bytes: result.gcodeBytes, printSeconds: result.timeEstimateSeconds,
            warnings: result.warnings.count, critical: result.warnings.filter { $0.level == .critical }.count,
            blocker: environment.exportBlocker(for: outcome),
            bedCritical: result.warnings.filter { $0.level == .critical && $0.localExportWarning == .bedTemperature }.count,
            pairedTimelapse: TimelapseReview.complete(result.warnings.compactMap(\.traditionalTimelapseCode)),
            evidence: environment.plateChecks.forJob(outcome.jobID))
    }

    var body: some View {
        let document = environment.document
        let triangles = document.scene?.objects.reduce(0) { $0 + $1.mesh.indices.count / 3 } ?? 0
        let scene = document.scene.map { value in
            DeviceCheck.Scene(objects: value.objects.count,
                              instances: value.objects.reduce(0) { $0 + $1.instances.count },
                              plates: value.plates.count)
        }
        let currentSlice = slice
        DeviceCheckForm(check: DeviceCheck(
            runtime: runtime, version: version, source: source,
            system: ProcessInfo.processInfo.operatingSystemVersionString,
            metal: MTLCreateSystemDefaultDevice()?.name, triangles: triangles,
            hardware: hardware, scene: scene, slice: currentSlice
        ))
        .id(currentSlice)
        .id(environment.presets.configRevision)
        .id(document.presentationRevision)
        .navigationTitle("Device check")
    }
}

private struct DeviceCheckForm: View {
    let check: DeviceCheck
    @State private var answers: [DeviceCheck.Step: DeviceCheck.Result] = [:]
    @State private var copied = false
    @State private var filter: DeviceCheck.Result?
    @State private var confirmingReset = false

    private var visible: [DeviceCheck.Step] {
        DeviceCheck.Step.allCases.filter { filter == nil || check.observation($0, in: answers) == filter }
    }

    var body: some View {
        Form {
            Section("Current session") {
                Text(check.summary).font(.callout).monospacedDigit()
            }
            if check.runtime == .iPad {
                Section {
                    Text(check.progress(answers)).monospacedDigit()
                    Picker("Show", selection: $filter) {
                        Text("All checks").tag(nil as DeviceCheck.Result?)
                        ForEach(DeviceCheck.Result.allCases, id: \.self) { result in
                            Text(result.rawValue).tag(Optional(result))
                        }
                    }
                    if visible.isEmpty { Text("No matching observations.") }
                    ForEach(visible, id: \.self) { step in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(step.rawValue)
                            Picker(step.rawValue, selection: Binding(
                                get: { check.observation(step, in: answers) },
                                set: { answers[step] = $0 }
                            )) {
                                ForEach(DeviceCheck.Result.allCases, id: \.self) { result in
                                    if result != .passed || check.canPass(step) {
                                        Text(result.rawValue).tag(result)
                                    }
                                }
                            }
                            .pickerStyle(.segmented)
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("Your observations")
                } footer: {
                    VStack(alignment: .leading) {
                        Text("Record only what you verified. Leave optional accessories untested if unavailable.")
                        if !check.canPass(.model) {
                            Text("Load an STL on a Metal-capable iPad to record viewer checks.")
                        }
                        if !check.canPass(.slice) {
                            Text("Slice the current scene to record slicing, preview or export passes.")
                        } else {
                            if !check.canPass(.layers) {
                                Text("Change layers in the current single-plate preview first.")
                            }
                            if !check.canPass(.export) || !check.canPass(.archive) {
                                Text("Use Verify saved file after each export. A byte match enables only that format.")
                            }
                        }
                    }
                }
            } else {
                Text("Use a physical iPad to record installation and viewer checks.")
            }
            Section {
                Button {
                    let text = Date().ISO8601Format() + "\n" + check.report(answers)
                    UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: text]],
                        options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
                    copied = true
                } label: {
                    Label(copied ? "Report copied" : "Copy report", systemImage: "doc.on.doc")
                        .frame(minHeight: 44)
                }
                if check.runtime == .iPad {
                    Button("Reset observations", role: .destructive) { confirmingReset = true }
                        .disabled(!answers.values.contains { $0 != .pending })
                        .confirmationDialog("Clear all tester observations?", isPresented: $confirmingReset) {
                            Button("Reset observations", role: .destructive) {
                                answers.removeAll()
                                filter = nil
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("This clears the form only. Existing clipboard copies are unchanged.")
                        }
                }
            } footer: {
                Text("Copy before leaving this screen or changing the scene, settings or slice. The clipboard copy stays on this device for up to 10 minutes. No file names are included.")
            }
        }
        .onChange(of: answers) { copied = false }
    }
}
#endif
