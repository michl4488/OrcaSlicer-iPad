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
    }

    enum Result: String, CaseIterable {
        case pending = "Untested"
        case passed = "Pass"
        case failed = "Fail"
    }

    let runtime: Runtime
    let version: String
    let source: String
    let system: String
    let metal: String?
    let triangles: Int

    func canPass(_ step: Step) -> Bool {
        guard runtime == .iPad else { return false }
        switch step {
        case .install, .launch: return true
        case .model, .gestures: return triangles > 0 && metal != nil
        }
    }

    var summary: String {
        """
        iPad Orca \(version)
        Source · \(source)
        Runtime · \(runtime.rawValue) · \(system)
        Metal device · \(metal ?? "Unavailable")
        Scene triangles · \(triangles)
        """
    }

    func report(_ answers: [Step: Result]) -> String {
        guard runtime == .iPad else { return summary + "\nPhysical iPad checks unavailable." }
        let rows = Step.allCases.map { step in
            let answer = answers[step] ?? .pending
            let result = answer == .passed && !canPass(step) ? .pending : answer
            return "\(step.rawValue) · \(result.rawValue)"
        }
        return ([summary, "Tester observations"] + rows).joined(separator: "\n")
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

    var body: some View {
        let document = environment.document
        let triangles = document.scene?.objects.reduce(0) { $0 + $1.mesh.indices.count / 3 } ?? 0
        DeviceCheckForm(check: DeviceCheck(
            runtime: runtime, version: version, source: source,
            system: ProcessInfo.processInfo.operatingSystemVersionString,
            metal: MTLCreateSystemDefaultDevice()?.name, triangles: triangles
        ))
        .id(document.presentationRevision)
        .navigationTitle("Device check")
    }
}

private struct DeviceCheckForm: View {
    let check: DeviceCheck
    @State private var answers: [DeviceCheck.Step: DeviceCheck.Result] = [:]
    @State private var copied = false

    var body: some View {
        Form {
            Section("Current session") {
                Text(check.summary).font(.callout).monospacedDigit()
            }
            if check.runtime == .iPad {
                Section {
                    ForEach(DeviceCheck.Step.allCases, id: \.self) { step in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(step.rawValue)
                            Picker(step.rawValue, selection: Binding(
                                get: { answers[step] ?? .pending },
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
                    if !check.canPass(.model) {
                        Text("To record a model or gesture pass, load an STL on a Metal-capable iPad first.")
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
            } footer: {
                Text("Copy before leaving this screen or changing the scene. The clipboard copy stays on this device for up to 10 minutes. No file names are included.")
            }
        }
        .onChange(of: answers) { copied = false }
    }
}
#endif
