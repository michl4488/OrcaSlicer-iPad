// SPDX-License-Identifier: AGPL-3.0-only
import SwiftUI

struct ProjectSaveSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var replacement: ProjectFile.Existing?

    init(name: String) {
        _name = State(initialValue: name)
    }

    var body: some View {
        let project = EnginePaths.projectFile(name: name)
        let existing = project?.existing
        NavigationStack {
            Form {
                Section("Project name") {
                    TextField("Project name", text: $name)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("project.save.name")
                    if let project {
                        Label(project.url.lastPathComponent, systemImage: "doc")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Enter a valid filename for an editable 3MF project. The .gcode.3mf extension is reserved for sliced plates.")
                            .foregroundStyle(.orange)
                    }
                }
                if let existing {
                    Section {
                        Button("Replace…", role: .destructive) {
                            replacement = existing
                        }
                        .accessibilityIdentifier("project.save.replace")
                        .confirmationDialog("Replace \(existing.url.lastPathComponent)?", isPresented: Binding(
                            get: { replacement != nil },
                            set: { if !$0 { replacement = nil } }
                        ), titleVisibility: .visible, presenting: replacement) { approved in
                            Button("Replace", role: .destructive) {
                                save(ProjectFile(url: approved.url), replacing: approved)
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: { _ in
                            Text("The previous saved project will be replaced. This cannot be undone.")
                        }
                    } footer: {
                        Text("A project with this name already exists. Save a Copy adds a number and keeps both files.")
                    }
                }
                Section("Location") {
                    Label("On My iPad › iPad Orca › Projects", systemImage: "folder")
                }
            }
            .navigationTitle("Save project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existing == nil ? "Save" : "Save a Copy") {
                        if let project { save(project, replacing: nil) }
                    }
                    .disabled(project == nil)
                    .accessibilityIdentifier("project.save.confirm")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save(_ file: ProjectFile, replacing approved: ProjectFile.Existing?) {
        guard let revision = environment.document.scene?.sceneRevision else { return }
        dismiss()
        Task { await environment.saveProject(file, replacing: approved, revision: revision) }
    }
}
