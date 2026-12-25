// iPad Orca port © 2027 michael neumeier and contributors. Licensed under AGPL v3.
import SwiftUI
import UniformTypeIdentifiers
import SliceKit

@main
struct iPadOrcaApp: App {
    var body: some Scene {
        WindowGroup {
            Workspace().tint(Color(red: 0.02, green: 0.55, blue: 0.35))
        }
    }
}

private struct Workspace: View {
    @State private var mesh: SliceKit.Mesh?
    @State private var modelID = UUID()
    @State private var name = ""
    @State private var printerIndex = 1
    @State private var preset = a1Printers[1].defaultPreset
    @State private var result: SlicedModel?
    @State private var showingAbout = false
    @State private var importing = false
    @State private var operation: Task<Void, Never>?
    @State private var status = ""
    @State private var errorText = ""
    @State private var tab = "Prepare"
    @State private var category = 0
    @State private var preciseZHeight = false
    @State private var preciseWall = true
    @State private var gyroidPercent = 15
    @State private var wallSequence = WallSequence.innerOuter

    private var printer: Printer { a1Printers[printerIndex] }
    private var busy: Bool { operation != nil }

    var body: some View {
        VStack(spacing: 0) {
            header.padding(12)
            Divider()
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .disabled(busy)
        .overlay {
            if busy {
                VStack(spacing: 16) {
                    ProgressView(status)
                    Button("Cancel") { operation?.cancel() }
                }.padding(32).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "stl") ?? .data]) { selection in
            do { load(try selection.get()) }
            catch { errorText = error.localizedDescription }
        }
        .alert("About iPad Orca", isPresented: $showingAbout) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Project Founder & Maintainer\nmichael neumeier\n\niPad Orca port\n© 2027 michael neumeier and contributors\nGNU AGPL v3\n\nBased on OrcaSlicer, Bambu Studio, PrusaSlicer and Slic3r.")
        }
        .alert("iPad Orca", isPresented: Binding(get: { !errorText.isEmpty }, set: { if !$0 { errorText = "" } })) {
            Button("OK") { errorText = "" }
        } message: { Text(errorText) }
        .onDisappear { operation?.cancel() }
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) { navigation.fixedSize(); Spacer(); actions.fixedSize() }
            VStack { navigation; actions }
        }
    }
    private var navigation: some View {
        Picker("Workspace", selection: $tab) {
            ForEach(tabs, id: \.self) { Text($0).tag($0) }
        }.pickerStyle(.segmented)
    }
    private var actions: some View {
        HStack {
            Menu {
                Button("Import STL") { importing = true }
                Button("Load test pyramid") { load(nil) }
            } label: { Label("Import", systemImage: "plus") }
            Button("Slice plate", action: slice).buttonStyle(.borderedProminent).disabled(mesh == nil)
            Button("Print plate") {}.buttonStyle(.bordered).disabled(true)
            Menu {
                Button("About iPad Orca") { showingAbout = true }
            } label: {
                Label("Help", systemImage: "questionmark.circle").labelStyle(.iconOnly)
            }
        }.controlSize(.large)
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case "Prepare":
            GeometryReader { proxy in
                let compact = proxy.size.width < 700
                let layout = compact ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
                layout {
                    settings.frame(width: compact ? nil : min(390, proxy.size.width * 0.43),
                                   height: compact ? proxy.size.height * 0.5 : nil)
                    modelView
                }
            }
        case "Preview":
            if let result {
                LayerPreview(result: result, name: name)
                    .id(ObjectIdentifier(result))
            } else {
                ContentUnavailableView("Preview", systemImage: "square.3.layers.3d",
                    description: Text("Load an STL in Prepare, choose a process, then tap Slice plate."))
            }
        case "Device":
            Form {
                Section("Bambu Lab A1") {
                    LabeledContent("AMS lite", value: "Not synced")
                    LabeledContent("Bambu Cloud", value: "Not connected")
                    Text("Sign-in and print transfer are not available in this build.")
                }
            }
        default:
            ContentUnavailableView(tab, systemImage: "hammer", description: Text("Unavailable in this build."))
        }
    }

    private var settings: some View {
        Form {
            Section("Printer") {
                Picker("Printer", selection: Binding(get: { printerIndex }, set: { index in
                    printerIndex = index
                    preset = a1Printers[index].defaultPreset
                    result = nil
                })) {
                    ForEach(a1Printers.indices, id: \.self) { i in Text(a1Printers[i].name).tag(i) }
                }.labelsHidden()
            }
            Section("Filament") { LabeledContent("AMS lite", value: "4 slots · Not synced") }
            Section {
                Picker("Process", selection: Binding(get: { preset }, set: { newValue in
                    preset = newValue
                    result = nil
                })) {
                    ForEach(printer.presets, id: \.self) { p in Text(p.name).tag(p) }
                }.labelsHidden()
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(categories.indices, id: \.self) { i in
                            Button(categories[i]) { category = i }
                                .buttonStyle(.bordered)
                                .tint(category == i ? Color.green : Color.secondary)
                                .frame(minHeight: 44)
                        }
                    }
                }
                ForEach(groupsByPage[category], id: \.self) { group in
                    switch group {
                    case "Layer height":
                        LabeledContent("Layer height", value: mm(preset.height))
                        LabeledContent("First layer height", value: mm(preset.firstHeight))
                    case "Line width":
                        DisclosureGroup(group) {
                            LabeledContent("First layer", value: mm(preset.firstWidth))
                            LabeledContent("Outer wall", value: mm(preset.outer))
                            LabeledContent("Inner wall", value: mm(preset.inner))
                        }
                    case "Precision":
                        DisclosureGroup(group) {
                            Toggle("Precise wall", isOn: Binding(
                                get: { preciseWall },
                                set: { preciseWall = $0; result = nil }
                            )).disabled(wallSequence != .innerOuter)
                            Toggle("Precise Z height", isOn: Binding(
                                get: { preciseZHeight },
                                set: { preciseZHeight = $0; result = nil }
                            ))
                        }
                    case "Walls and surfaces":
                        DisclosureGroup(group) {
                            Picker("Walls printing order", selection: Binding(
                                get: { wallSequence },
                                set: { wallSequence = $0; result = nil }
                            )) {
                                ForEach(WallSequence.allCases, id: \.self) { order in
                                    Text(order.rawValue).tag(order)
                                }
                            }
                            Text("Travel preview supports two walls. Precise wall applies to Inner/Outer.")
                                .font(.caption)
                        }
                    case "Top/bottom shells" where preset.supportsFillPreview:
                        DisclosureGroup(group) {
                            LabeledContent("Top surface pattern", value: "Monotonic line")
                            LabeledContent("Top shell layers", value: "5")
                            LabeledContent("Top shell thickness", value: "1 mm")
                            LabeledContent("Bottom surface pattern", value: "Monotonic")
                            LabeledContent("Bottom shell layers", value: "3")
                            Text("Preview shows open lines. Connections and travel are not calculated.")
                                .font(.caption)
                        }
                    case "Infill" where categories[category] == "Strength":
                        DisclosureGroup(group) {
                            if preset.supportsGyroidPreview {
                                LabeledContent("Sparse infill pattern", value: "Gyroid")
                                Stepper("Sparse infill density: \(gyroidPercent)%", value: Binding(
                                    get: { gyroidPercent },
                                    set: { gyroidPercent = $0; result = nil }
                                ), in: 0...40, step: 5)
                                Text("Preview only. Set density to 0% to hide sparse infill.")
                                    .font(.caption)
                            } else {
                                Text("Gyroid preview is available with 0.20mm Standard @BBL A1.")
                                    .font(.caption)
                            }
                        }
                    case "Walls": LabeledContent("Wall loops", value: String(preset.walls))
                    default: Text(group).foregroundStyle(.secondary)
                    }
                }
            } header: { Text("Process") } footer: {
                Text("Preview uses the preset’s layer heights, widths and wall count. Other groups are shown for reference.")
            }
        }
    }
    private func mm(_ value: Double) -> String { String(format: "%.2f mm", value) }

    @ViewBuilder private var modelView: some View {
        if let mesh {
            VStack {
                ModelView(mesh: mesh).id(modelID)
                Text(name).font(.headline).lineLimit(1)
                Text(String(format: "%.2f × %.2f × %.2f mm · %d triangles",
                            mesh.size.x, mesh.size.y, mesh.size.z, mesh.triangleCount))
                    .monospacedDigit().font(.subheadline)
                Text("Geometry preview only · No G-code").font(.footnote).foregroundStyle(.secondary)
            }.padding(.bottom)
        } else {
            ContentUnavailableView {
                Label("Prepare", systemImage: "cube")
            } description: {
                Text("Import a closed STL in millimeters or try the built-in 20 mm pyramid.\n\nProject initiated by michael neumeier")
            } actions: {
                Button("Import STL") { importing = true }.buttonStyle(.borderedProminent)
                Button("Load test pyramid") { load(nil) }.buttonStyle(.bordered)
            }
        }
    }

    // Only one job at a time. Discard cancelled results, keeping any previous model.
    private func run<T: Sendable>(_ title: String, work: @escaping @Sendable () throws -> T,
                                  apply: @escaping @MainActor (T) -> Void) {
        guard !busy else { return }
        status = title
        operation = Task { @MainActor in
            defer { operation = nil }
            let worker = Task.detached(priority: .userInitiated, operation: work)
            do {
                let value = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: { worker.cancel() }
                try Task.checkCancellation()
                apply(value)
            } catch {
                if !Task.isCancelled { errorText = error.localizedDescription }
            }
        }
    }

    private func load(_ url: URL?) {
        run("Reading STL…") {
            if let url { return try SliceKit.Mesh.read(url) }
            return try SliceKit.Mesh.pyramid()
        } apply: { [self] model in
            mesh = model
            modelID = UUID()
            name = url?.lastPathComponent ?? "Pyramid.stl"
            tab = "Prepare"
            result = nil
        }
    }

    private func slice() {
        guard let mesh else { return }
        if result != nil { tab = "Preview"; return }
        let machine = printer, process = preset, precise = preciseZHeight
        let wall = preciseWall, sequence = wallSequence
        let density = process.supportsGyroidPreview ? gyroidPercent : 0
        run("Slicing geometry…") {
            try SlicedModel(mesh: mesh, printer: machine, preset: process, preciseZHeight: precise,
                            preciseWall: wall, wallSequence: sequence, gyroidPercent: density,
                            solidShells: process.supportsFillPreview)
        } apply: { [self] model in
            result = model
            tab = "Preview"
        }
    }
}
