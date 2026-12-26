// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca integration, 2026-12-26. See ../AUTHORS.md.

import Foundation

/// Only a single, current plate may leave the private preview directory.
/// Check the original warning list before any filtering for display.
struct GcodeExport: Identifiable {
    let id: UInt64
    let url: URL

    static func blocker(current: Bool, singlePlate: Bool, critical: Bool, bytes: Int64) -> String? {
        if critical { return "Export blocked by critical slicing warnings." }
        if !singlePlate { return "Slice one plate to export G-code." }
        if !current || bytes <= 0 { return "Slice the current plate again to export G-code." }
        return nil
    }

    static func matchesReport(_ url: URL, bytes: Int64) -> Bool {
        guard bytes > 0, url.isFileURL,
              let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
              values.isRegularFile == true, let size = values.fileSize else { return false }
        return Int64(size) == bytes
    }
}

#if os(iOS)
import OrcaBridge
import SwiftUI
import UIKit

extension AppEnvironment {
    func exportBlocker(for outcome: CompletedSlice) -> String? {
        GcodeExport.blocker(
            current: slicing.lastOutcome?.jobID == outcome.jobID && canPrintPlate &&
                slicing.lastFailure == nil && !document.isBusy && presets.isReady && !presets.isSelecting &&
                outcome.presetSelection != nil,
            singlePlate: outcome.plateIndex != nil,
            critical: outcome.result.warnings.contains { $0.level == .critical },
            bytes: outcome.result.gcodeBytes
        )
    }

    func exportGcode(_ outcome: CompletedSlice) async {
        await commitPendingEdits()
        if let reason = exportBlocker(for: outcome) {
            status.report(.slice, reason)
            return
        }
        guard GcodeExport.matchesReport(outcome.outputURL, bytes: outcome.result.gcodeBytes) else {
            status.report(.slice, "G-code is missing or incomplete. Slice again.")
            return
        }
        gcodeExport = GcodeExport(id: outcome.jobID, url: outcome.outputURL)
    }
}

struct GcodeExportButton<Label: View>: View {
    @Environment(AppEnvironment.self) private var environment
    let outcome: CompletedSlice
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button {
            Task { await environment.exportGcode(outcome) }
        } label: {
            label()
        }
        .disabled(environment.exportBlocker(for: outcome) != nil)
        .accessibilityIdentifier("slice.exportGcode")
    }
}

/// Copy the existing file directly into Files without loading it into memory.
struct GcodeExportPicker: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting: [url], asCopy: true)
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}
#endif
