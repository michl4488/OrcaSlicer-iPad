# SPDX-License-Identifier: AGPL-3.0-only
"""Static checks on the staged iPad Orca client. No engine or network access."""
import hashlib
import json
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
from inputs import a1_inputs
from a1_limits import AREA, CLI_REDUCTIONS, LIMITS, field


def require(ok, message):
    if not ok:
        raise SystemExit(f"iPad Orca check failed: {message}")


def check_text(path, required=(), forbidden=()):
    source = path.read_text(encoding="utf-8")
    for marker in required:
        require(marker in source, f"{path} missing {marker}")
    for marker in forbidden:
        require(marker not in source, f"{path} contains {marker}")


# OrcaSlicer #18752 on the pinned catalog. No unrelated library updates.
POM_PROFILES = {
    Path("OrcaFilamentLibrary/filament/base/fdm_filament_pom.json"):
        "a1f16b978f25d754542554366d192eb8191af6b6d7ba36b0d1cc5c44f36b9625",
    Path("OrcaFilamentLibrary/filament/Generic POM @System.json"):
        "3f08bc3ce8f3457a991093172f72847de63d5405517e9e2e94b9387f42b58f90",
}


def check_pom(system, original):
    catalog = Path("OrcaFilamentLibrary.json")
    require(hashlib.sha256((original / catalog).read_bytes()).hexdigest() ==
            "25a037cfaf27f5796a55cd2117c7e9cf87faef9727c67d11349708b41e46ecdf", "unexpected filament library pin")
    require(hashlib.sha256((system / catalog).read_bytes()).hexdigest() ==
            "438d3340464f26d11ce527a67eae1b6a7a097aa810d0a5b531b6075a8db738b2", "unexpected filament library changes")
    listing = json.loads((system / catalog).read_bytes())["filament_list"]
    for path, digest in POM_PROFILES.items():
        data = (system / path).read_bytes()
        require(not (original / path).exists() and hashlib.sha256(data).hexdigest() == digest, path)
        name = json.loads(data)["name"]
        require([entry["sub_path"] for entry in listing if entry["name"] == name] ==
                [str(path.relative_to("OrcaFilamentLibrary"))], f"unexpected library entry for {name}")
    options = json.loads((system.parent / "config-schema.json").read_bytes())
    require(any(x["key"] == "filament_type" and "POM" in x["enum_values"] for x in options),
            "POM missing from filament type picker")


def compare_profiles(system, original, *, with_pom=False):
    def catalog(root):
        return {p.relative_to(root) for p in root.rglob("*.json")}

    expected = catalog(original)
    require(expected, "empty OrcaSlicer profile catalog")
    added = set(POM_PROFILES) if with_pom else set()
    changed = (expected | added) ^ catalog(system)
    if changed:
        raise SystemExit(f"Profile missing or unexpected: {min(changed)}")
    if with_pom:
        check_pom(system, original)
    for path in sorted(expected):
        if with_pom and path == Path("OrcaFilamentLibrary.json"):
            continue
        source = (original / path).read_bytes()
        actual = (system / path).read_bytes()
        require(actual == source, f"modified profile: {path}")
    print(f"Verified {len(expected) + len(added)} staged JSON files against the pin and approved corrections.")


def check_profiles(system):
    machine = a1_inputs(system)["machine"]
    require(",".join(machine["printable_area"]) == AREA and machine["bed_exclude_area"] == []
            and float(machine["printable_height"]) == 256 and machine["gcode_flavor"] == "marlin",
            "A1 reference volume or flavor changed")
    cli = json.loads((system / "BBL/cli_config.json").read_bytes())["printer"]["Bambu Lab A1"]["machine_limits"]
    for axis, expected in CLI_REDUCTIONS.items():
        limit = float(cli["cli_safe_acceleration_" + axis].split(",")[0])
        require(limit == expected, f"A1 CLI printer-change limit changed: {axis}")
    for code, axes in LIMITS.items():
        for axis, expected in axes.items():
            key = field(code, axis)
            require(float(machine[key][0]) == expected, f"A1 normal mode changed: {key}")
    for vendor, name in (
        ("Prusa", "Prusa MK4 0.4 nozzle"),
        ("Creality", "Creality Ender-3 V3 0.4 nozzle"),
    ):
        index = json.loads((system / (vendor + ".json")).read_bytes())["machine_list"]
        by_name = {item["name"]: item["sub_path"] for item in index}
        path = system / vendor / by_name[name]
        profile = json.loads(path.read_bytes())
        require(profile["name"] == name and profile["type"] == "machine", path)
        require(profile["inherits"] in by_name, f"unlisted parent of {name}")


def check_swift(stage):
    bridge = stage / "Sources/OrcaBridge/BridgeResult.swift"
    require("private let expectedBridgeABIVersion: UInt32 = 45" in
            bridge.read_text(encoding="utf-8").splitlines(), "Swift client must use bridge ABI 45")
    # Catch syntax errors in the patched client before compiling the engine.
    # Parsing does not import Apple SDK modules or type-check SwiftUI.
    if sys.platform == "darwin":
        compiler = ["xcrun", "swiftc", "-frontend"]
    elif shutil.which("swift-frontend"):
        compiler = ["swift-frontend"]
    else:
        print("Swift syntax check skipped (swift-frontend unavailable).")
        return
    sources = sorted((stage / "Sources").rglob("*.swift"))
    result = subprocess.run([*compiler, "-parse", "-swift-version", "6",
                             "-target", "arm64-apple-ios17.0", *sources])
    require(result.returncode == 0, "Swift syntax error in staged client")
    print(f"Parsed {len(sources)} Swift files for arm64 iOS 17 (syntax only).")


def check_grid(client):
    bridge = client.parents[1] / "Bridge/engine-cxx"
    check_text(bridge / "orca_bridge.cpp", ['#include "GridCopies.hpp"'])
    check_text(bridge / "orca_bridge.h", ["ipad_orca_grid_copies("])
    check_text(bridge / "GridCopies.hpp", ["get_bed_excluded_regions(config)", "object->add_instance(*seed)",
                                           "OrcapadMutation mutation", "mutation.commit()"])
    check_text(client.parent / "OrcaBridge/EnginePlater.swift", ["ipad_orca_grid_copies(handle, presetHandle"])
    check_text(client / "Stores/DocumentStore.swift", ["scene?.sceneRevision == target.revision",
                                                      "try plater.apply(command, presets: presets)"])
    check_text(client / "Features/Plate/PlateTabView.swift",
               ["GridCopiesSheet(target: target)", "presentGrid(object, instanceID: instanceID)",
                "presentGrid(object, instanceID: selected?"])
    check_text(client / "Features/Plate/GridCopies.swift",
               ["await document.gridCopies", "environment.presets.configRevision == target.config"])


def check_comparison(client):
    check_text(client / "Features/Preview/PreviewTabView.swift",
               ["PreviewComparisonSheet(store: store", "showRange(index...index)", "comparison = ComparisonSession()"])
    check_text(client / "Services/GcodeExport.swift",
               ["PlateFileLoader(request: $opening)", "session.reference === file", "GcodeComparison.previewIndex",
                "GcodeComparison.compareLayers(source: local", "result.changedSettings"])


def check_plate_files(client):
    check_text(client.parent / "OrcaBridge/EngineGcode.swift", ["ipad_orca_slice_info("])
    check_text(client / "Services/PlateFiles.swift",
               ["ArchiveReportButton(file: file)", "file.source.reports[plate]", "EngineGcode.sliceInfo",
                "parser.shouldResolveExternalEntities = false", 'code == "1000C001"', "if warning.explainsBedTemperature",
                "report.warnings.contains(where: \\.explainsTimelapse)"])
    check_text(client / "Services/GcodeExport.swift", ["ArchiveReportButton(file: file)"])
    bridge = client.parents[1] / "Bridge/engine-cxx"
    check_text(bridge / "PlateArchive.hpp", ["mz_zip_reader_extract_to_callback", "matches(&zip", "max_plate"])
    check_text(bridge / "orca_bridge.cpp", ['#include "PlateArchive.hpp"'])
    check_text(client.parent / "OrcaBridge/EngineGcode.swift", ["ipad_orca_plate_file("])
    check_text(client / "App/RootView.swift", ["ToolpathOpen.accepts(url)", "environment.toolpathOpen?.id"])
    check_text(client / "Features/Plate/PlateTabView.swift", ["urls.first(where: ToolpathOpen.accepts)"])
    check_text(client / "Features/Preview/PreviewTabView.swift",
               ["ExternalPlateBar(file: file)", "external: file", "GcodeTypes.preview", "store.externalFile != nil"])
    check_text(client / "Services/GcodePreviewStore.swift", ["externalFile = external", "externalFile = nil"])
    check_text(client / "Services/PlateFiles.swift",
               ["request?.id == pending.id", "EngineGcode.archivePlates", "url.startAccessingSecurityScopedResource()"])


def check_plate_package(client):
    bridge = client.parents[1] / "Bridge/engine-cxx"
    check_text(bridge / "BambuFilamentIDs.hpp", ['{"OFoiVqVM", "GFA00"}', "if (!bambu) return;"])
    check_text(bridge / "orca_bridge.h", ["ipad_orca_package_plate("])
    check_text(bridge / "orca_bridge.cpp", [
        "summary->parse_filament_info(&processor_result)", "summary->gcode_file != gcode",
        "if (!reviewed) {", "data->gcode_file = reviewed->gcode_file",
        "ipad_orca_verify_plate(path", "mz_zip_reader_extract_to_callback",
        "const bool bambu = presets && presets->bundle->is_bbl_vendor();",
        "ipad_orca_plate_filament_id(slot.filament_id, bambu);",
        "SaveStrategy::WithGcode", "full_config_secure()", "SaveStrategy::SkipAuxiliary"])
    check_text(client.parent / "OrcaBridge/EnginePlater.swift",
               ["func packagePlate(", "ipad_orca_package_plate(plater, bundle"])
    check_text(client / "Services/SliceService.swift",
               ["let packageJob = plateSections.isEmpty ? activeJob : nil", "packageJob: packageJob"])
    check_text(client / "App/FileMenu.swift", ["GcodeExportButton(outcome: outcome, format: .sliced3mf)"])
    check_text(client / "Services/GcodeExport.swift", [
        "slice.exportFormat", "GcodeExport.filename(name, format: format)", "outcome.packageJob",
        "document.finishSlicing()", "presets.withExclusiveSession", "input.plater.packagePlate(",
        "input.snapshot.sceneRevision == outcome.sourceRevision", "environment.gcodeExport?.id == request.id",
        "outcome.result.warnings.filter { $0.source == .gcode }", "EngineGcode.sliceInfo(path: destination.path)",
        "guard ArchivePlateInfo.matchesLocalReport(metadata, expected: expected) else", "throw PackageError.plateReport"],
        ["exportGcode3mfPlate(", "exportGcode3mfCurrentPlate("])


def check_timelapse(client):
    check_text(client / "Features/Prepare/PrepareTabView.swift",
               ["TimelapseReviewButton(codes:", "traditionalTimelapseCode"])
    check_text(client / "Features/Prepare/SettingsPagesView.swift",
               ["includedKeys", "presets.queueValue", "presets.resetValue"])
    check_text(client / "Services/GcodeExport.swift",
               ["10018003", "1000C003", "TimelapseReview.keys", "slice.reviewTimelapse",
                "SettingsPagesSections(kind: .process", "slice.acknowledgeTimelapse",
                "let isReviewed = reviewed(outcome)", "!isReviewed || blocker != nil",
                ".disabled(saveDisabled)", "reviewed(outcome) else { return }"])
    resources = client / "Resources"
    schema = {entry["key"]: entry for entry in json.loads((resources / "config-schema.json").read_bytes())}
    layout = json.loads((resources / "settings-layout.json").read_bytes())
    require(layout["source"] == "OrcaSlicer v2.5.5 src/slic3r/GUI/Tab.cpp", "stale settings layout")
    for key, maximum in (("extruder_printable_height", 214700), ("retraction_distances_when_cut", 100)):
        require((schema[key]["min"], schema[key]["max"]) == (0, maximum), f"stale bounds for {key}")
    require("bed width are still checked" in schema["belt_printer_infinite_y"]["tooltip"],
            "missing belt edge explanation")
    pages = layout["layout"]["process"]
    keys = {key for page in pages for group in page["groups"] for key in group["options"]}
    require({"timelapse_type", "enable_prime_tower", "wipe_tower_no_sparse_layers"} <= keys,
            "missing process settings for timelapse review")
    require(schema["timelapse_type"]["enum_values"] == ["0", "1"] and
            schema["timelapse_type"]["enum_labels"] == ["Traditional", "Smooth"] and
            all(schema[key]["type"] == 8 for key in ("enable_prime_tower", "wipe_tower_no_sparse_layers")),
            "unexpected timelapse or prime tower schema")


def check_local_export(client):
    check_timelapse(client)
    check_text(client.parents[1] / "Bridge/engine-cxx/orca_bridge.cpp",
               ["processor_result.toolpath_outside", "processor_result.gcode_check_result.error_code != 0",
                "processor_result.filament_printable_reuslt.has_value()", "warning.msg, warning.error_code, detail",
                '"toolpath_outside",', '"gcode_check_failed",', '"filament_plate_conflict",'])
    check_text(client / "Services/GcodeExport.swift",
               ['gcode && code == "bed_temperature_too_high_than_filament" && message == "1000C001"',
                "critical: level == .critical, gcode: source == .gcode, code: code, message: message",
                r"warnings: outcome.result.warnings.map(\.localExportWarning)",
                "if warnings.contains(.blocking)", "BedReviewButton(outcome: outcome)",
                "guard current != nil, environment.exportBlocker(for: outcome) == nil"],
               ["Export remains blocked"])
    check_text(client / "Features/Preview/PreviewTabView.swift",
               [r"GcodeExport.blocksLocalFile(list.warnings.map(\.localExportWarning))"])
    check_text(client / "Features/Prepare/PrepareTabView.swift",
               ["warning.localExportWarning == .blocking", "warning.message"])
    check_text(client / "App/DeviceCheck.swift",
               ["guard slice.critical == slice.reviewableCritical, slice.blocker == nil else { return false }",
                "blocker: environment.exportBlocker(for: outcome)"])


def check_bed_review(client):
    check_text(client / "Services/GcodeExport.swift",
               ["bed_temperature_too_high_than_filament", '"1000C001"', "environment.canPrintPlate",
                "environment.slicing.lastOutcome?.jobID == outcome.jobID", "GcodeComparison.inspectBed(",
                "BedReview.slots(warnings.map", "report.assessment(for: slot)", "worker.cancel()", "slice.inspectBed"])
    storage = "@AppStorage(BedWarningDisplay.key) private var hideBedWarning = false"
    check_text(client / "App/PreferencesScreen.swift", [storage, "preferences.hideBedWarning"])
    check_text(client / "Services/GcodeExport.swift",
               [storage, "slice.hideBedWarning", "hasBedReview && !hideBedWarning",
                "BedWarningDisplay.statusNote(warnings.map("])
    check_text(client / "Features/Preview/PreviewTabView.swift", ["if !list.warnings.isEmpty || presented"])
    check_text(client / "Features/Prepare/PrepareTabView.swift",
               ["BedWarningDisplay.shows($0.localExportWarning, hidden: hideBedWarning)"])
    for path in ["Services/SliceService.swift", "Stores/DocumentStore.swift"]:
        check_text(client / path, ["let warningNote = sliceResult.warningNote"], ["sliceResult.warnings.count"])
    for path in ["App/PlateWorkflow.swift", "Features/Preview/PreviewTabView.swift",
                 "Features/Prepare/PrepareTabView.swift", "Services/GcodeExport.swift"]:
        check_text(client / path, [storage, "BedReviewButton(outcome: outcome)",
                                   "SliceWarningsList(warnings: outcome.result.warnings, hideBedWarning: hideBedWarning)"])


def check_measured_scale(client):
    plate = client / "Features/Plate"
    check_text(plate / "MeasurePanel.swift",
               ["instanceID: pick.instanceID", "MeasureScaleSheet(target: target", "measure.scale"])
    check_text(plate / "RelativeTransform.swift",
               ["instance.matrix * SIMD4<Double>", "feature.radius * 2 * scale",
                "transform.isUniformlyScaled", "scene.sceneRevision == revision",
                "document.measureSession == id", "reference.target(input", "document.scaleMeasurement("])
    check_text(client / "Stores/DocumentStore.swift",
               ["measureInstanceID != instanceID", "guard !measurePicking",
                "guard session == measureSession, scene?.sceneRevision == revisionAtRequest",
                ".setTransform(objectID: target.objectID, instanceID: target.instanceID",
                "selection.instanceID == measureInstanceID"])
    check_text(client / "Viewer/Renderer.swift", ["$0.instanceID == overlay.instanceID"])


def check_transform_entry(client):
    check_measured_scale(client)
    plate = client / "Features/Plate"
    check_text(plate / "PlateTabView.swift",
               ["TransformEntry.degrees(relativeDegrees)", "TransformEntry.value(draft, within: minimum...maximum)",
                ".focused($relativeFocused)", ".id(selection.instanceID)", ".disabled(enteredAngle == nil)"],
               ["Double(relativeDegrees", "Double(draft.trimmingCharacters"])
    check_text(plate / "RelativeTransform.swift",
               ["RelativeTransform.moved(", "RelativeTransform.scaled(", "RelativeTransform.offsetMM(",
                "RelativeTransform.snap(origin", "RelativeTransform.registration(from:", "RelativeTransform.resized(",
                "RelativeTransform.correction(", "axes(\"Target\", $sizes", "RelativeTransform.polar(", "RelativeTransform.fit(localSize", "Limiting axis", "apply(updated,", "TransformEntry.value("])
    check_text(plate / "PlateTabView.swift",
               ["plate.moveBy", "plate.scaleBy", "RelativeTransform.scaled(transform.scale, by: ratio)",
                "outsideScaleLimits = true", "allowZ: autoDrop == false",
                "document.selectedDisplayTransform == transform", "apply: actions.setTransform"])
    check_text(client / "Stores/DocumentStore.swift", ["let radians = TransformEntry.radians(degrees)"])
    if shutil.which("swift"):
        parts = [client / "Features/Calibration/CalibrationTest.swift", plate / "TransformEntry.swift",
                 Path(__file__).resolve().parent / "tests/TransformEntryChecks.swift"]
        subprocess.run(["swift", "-swift-version", "6", "-"], check=True, text=True, timeout=45,
                       input="\n".join(path.read_text() for path in parts))
    else:
        print("Transform entry runtime checks skipped (Swift interpreter unavailable).")


def check_height_edits(client):
    check_text(client / "Features/Plate/VLHPanel.swift",
               ["TransformEntry.height(input", "onAdjust: (Double) -> Void", "Reset to uniform layers"])
    check_text(client / "Features/Plate/PlateTabView.swift",
               [".task(id: heightContext)", "configRevision: environment.presets.configRevision",
                "key == heightContext, key == document.vlhKey", "heightContext: loadedHeight"])
    check_text(client / "Viewer/MetalCanvas.swift",
               ["oldValue?.heightContext != manipulation?.heightContext"])
    check_text(client / "Stores/DocumentStore.swift",
               ["scene?.documentID == key.documentID", "selection?.instanceID == key.instanceID",
                "vlhKey.revision == scene?.revision", "z <= vlhObjectMaxZ"])
    bridge = (client.parents[1] / "Bridge/engine-cxx/orca_bridge.cpp").read_text()
    start = bridge.index("static orca_result orcapad_commit_height_profile(")
    end = bridge.index("orca_result orca_plater_object_height_profile_adaptive(", start)
    mutations = bridge[start:end].split("OrcapadMutation mutation(")
    require(len(mutations) == 4, "expected computed, reset and manual height profile snapshots")
    for fragment, write in zip(mutations[1:], ["set(profile)", "clear()", "set(profile)"]):
        require(0 <= fragment.find("object->layer_height_profile." + write) < fragment.find("mutation.commit()"),
                "capture height profile before changing it")


def check_pencil(client):
    check_text(client / "Features/Plate/PlateTabView.swift", ["PaintChangeSheet(target: target)", "paint.edit"])
    check_text(client / "Viewer/PaintChange.swift",
               ["target.paint.matches(document.paintTarget)", "target.slots == environment.presets.filamentSlots",
                "target.config == environment.presets.configRevision", "await document.changePaint("])
    check_text(client / "Stores/DocumentStore.swift", ["volumeID: allParts ? nil : target.volume"])
    check_text(client.parent / "OrcaBridge/EnginePlater.swift", ["ipad_orca_relabel_paint(handle"])
    check_text(client.parents[1] / "Bridge/engine-cxx/orca_bridge.cpp",
               ["face.is_split()", "selector.relabel(mapping)", "if (!annotation->set(selector))"])
    check_text(client / "Features/Plate/PlateTabView.swift",
               ["openBrush(.support, state: 2)", "openBrush(.seam)", "openBrush(.mmu)",
                "slots.prefix(PencilBrush.maxSlots)", "onPencilDoubleTap: pencilDoubleTap",
                "document.vlhAction == 0 ? 1 : 0", "document.commitVLHAdjust", ".task(id: paintKey)",
                "document.switchPaintTool()", "doubleTapAction != .off", "document.validatePaintSlots(count)",
                "paintShortcuts", "document.selectPaintInk(index + 1", "document.cyclePaintTool(",
                "proxy.scrollTo(value, anchor: .center)", "doubleTapAction == .ink",
                "paint.part", "object.volumes.filter { $0.role == .part }", "document.clearPaint(target)",
                "Brush radius presets", "Smart fill angle presets", "Eraser radius presets",
                "document.matchEraserToBrush()", "if limited { pendingStroke = stroke }",
                "Apply recorded part", 'Button("Discard", role: .cancel)', "target.matches(document.paintTarget)",
                "environment.presets.configRevision == stroke.configRevision",
                "PressureResponsePicker(document: document)", "$document.paintResponse",
                "PencilGuidePicker()", "PencilBrush.Tool.allCases", "$document.smartFillAngle", "ViewThatFits(in: .horizontal)"])
    check_text(client / "Viewer/MetalCanvas.swift",
               ["view.addInteraction(pencil)", "pencilInteractionDidTap", "stroke.isEnabled = drawing",
                "onPaint?(brush, dabs, limited)", "onPaint?(target, [dab], false)",
                "UIPencilInteraction.preferredTapAction != .ignore", "lastPaintGeneration != generation"])
    check_text(client / "Viewer/PencilInput.swift",
               ["touch.type == .pencil", "touch.maximumPossibleForce", "active.matches(brush)",
                "renderer.paintVolume(for: face) == volume", "PencilBrush.next(", "state = .cancelled",
                "tool == other.tool", "angle == other.angle", "PencilBrush.isTap(",
                "response == other.response", "response: active.response", "PencilBrush.visitSamples(",
                "event.coalescedTouches(for: touch)", "renderer.paintTint(", "PencilBrush.readoutFrame(",
                "guard budget.beginSample(dabs: dabs.count)", "while !budget.exceeded",
                "PencilBrush.Guide.trace(", "guard complete else", "finish?(active, dabs, false)",
                "brush.tool == .brush", "canvas.bounds.contains(point)", "lineStart = nil",
                "finish?(active, dabs, budget.exceeded)", "readout.removeFromSuperview()", "label.isUserInteractionEnabled = false"],
               ["event.predictedTouches(", "UIColor.systemBlue"])
    check_text(client / "Viewer/Renderer.swift",
               ["device.makeBuffer(length: stride * count", "encoder.setVertexBuffer(paintOverlay",
                "paintTint(triangle.state, layer: target.layer)", "layer == .mmu",
                "PencilBrush.filamentTint(state, colors: filamentColors)", "target.selected * target.first.inverse"],
               ["&paintOverlay,"])
    check_text(client / "Stores/DocumentStore.swift",
               ["target.matches(paintTarget)", "generation == paintGeneration",
                "guard !isBusy, target.matches(paintTarget)", "brushes[paintLayer]", "state ?? brush.ink",
                "brush.response = newValue", "response: paintResponse", "brush.matchBrushRadius()",
                "target.tool.command(", ".paintStroke(objectID: target.selection.objectID",
                ".paintFill(objectID: target.selection.objectID", "angleDeg: degrees, propagate: propagate"])
    check_text(client.parent / "OrcaBridge/EnginePlater.swift",
               ["case .paintStroke(", "samples.withUnsafeBufferPointer", "ipad_orca_paint_stroke(",
                "Int(IPAD_ORCA_MAX_PAINT_DABS)"], ["for dab in dabs", "the stroke painted nothing"])
    check_text(client / "Viewer/PencilBrush.swift", ["static let maxDabs = 128 "])


def check_objects(client):
    plate = client / "Features/Plate"
    check_text(plate / "ObjectBrowser.swift",
               ["scene.currentPlate", "instances.filter", "volume", "document.vlhObjectIDs.contains",
                "selected.contains($0.id)", "localizedStandardCompare", "select(matches.flatMap"])
    check_text(plate / "PlateTabView.swift",
               ["objectQuery.matches(document)", "document.setMultiSelection(members)", "objectRow(match)",
                "matches[$0].complete", "offsets.map { matches[$0].id }", "match.instances.first?.id",
                "document.isBusy || objectQuery.filtering", "ForEach(match.instances)"])


def check_touch(client):
    check_objects(client)
    check_pencil(client)
    check_height_edits(client)
    check_transform_entry(client)
    for canvas in ("MetalCanvas", "GcodeCanvas"):
        check_text(client / f"Viewer/{canvas}.swift", ["cameraGestures.connect(pan, pinch)"])
    check_text(client / "Viewer/CameraGesturePair.swift",
               ["gestureRecognizer === pan && other === pinch", "gestureRecognizer === pinch && other === pan"])
    check_text(client / "Viewer/MetalCanvas.swift",
               ["configureInput(pencilOnly: pencilEditsOnly, painting: painting)", "fingerOrbit?.isEnabled = pencilOnly",
                "[.indirectPointer, .indirect]", "if !drawing { types.append(.pencil) }",
                "beginDrag(at: start", "manipulation?.onEnd()", "manipulation?.onCancel()"])
    check_text(client / "Features/Plate/PlateTabView.swift",
               ["toolButtons([.move, .rotate, .scale])", "plate.pencilEditsOnly", "msaa: viewerMSAA",
                "nudge: { dx, dy in keyboardMove", "actions.rotate(axis, angleStep)",
                "apply(axis: .x, newScale: scale(.x) * factor)", "document.cancelCanvasDrag()"])
    check_text(client / "Features/Prepare/PrepareTabView.swift",
               ["let matches = visible", "let pinned = matches.filter", "ipadOrca.presetFavorites.v1",
                "entry.origin == .system || entry.origin == .user", "selectAfterChooserCloses(kind, name)"])
    check_text(client / "Features/Preview/LayerRangeSlider.swift",
               ["@GestureState private var draggingUpper", "drag.startLocation.y", "onChange(target, target)"])
    check_text(client / "Features/Preview/PreviewTabView.swift",
               ["preview.playLayer", "preview.layerRange", "store.topLayerProgress == current",
                "store.loadedIdentity == identity", "store.upperLayer == layer", "playback?.cancel()",
                "scrubMoves(-1)", "scrubMoves(1)", "singleLayer: store.oneLayerMode"])
    check_text(client / "Services/GcodePreviewStore.swift",
               ["lowerLayer = oneLayerMode ? upperLayer : 0", "timeAfterLayer[upperLayer]",
                "private let loads = PreviewLoadQueue()"], ["guard !isLoading"])
    store = (client / "Services/GcodePreviewStore.swift").read_text()
    require(store.count("await loads.submit {") == 2, "both preview readers must use the same queue")
    check_text(client / "Features/Preview/PreviewTabView.swift",
               ["guard !Task.isCancelled, previewKey == key", "key.shouldLoad(after: consumedSlice)",
                "consumedSlice = previewKey", "restore: environment.restoreSlicedPreview"])


def check_session_revision(client):
    app = client / "App"
    check_text(app / "AppEnvironment.swift",
               ["SessionRevision(scene: scene.sceneRevision, config: presets.configRevision)",
                "guard written else { return }", "guard stamp != lastAutosaveRevision",
                "SessionArchive.retainFailedRestore(url)"])
    check_text(client / "Stores/DocumentStore.swift",
               ["SessionArchive.write(to: url)", "plater.saveProject(path: staging.path",
                "try file.save(replacing: approved)", "lastSavedProject = nil"],
               ["plater.saveProject(path: url.path"])
    check_text(app / "ProjectSaveSheet.swift",
               ["Save a Copy", "project.save.replace", "presenting: replacement"])
    check_text(client / "Features/Plate/PlateTabView.swift", ["ProjectSaveSheet(name: projectName)"])
    check_text(client / "Services/EnginePaths.swift", ["ProjectFile.baseName(name)", ".skipsHiddenFiles"])
    check_text(app / "SessionRevision.swift",
               ["document: documentID.rawValue, revision: revision.rawValue",
                "rename(temporary.path, destination.path)", "FilesCopyPicker(copy: copy)"])
    check_text(client / "Services/SliceService.swift",
               ["outcome.sourceRevision == scene.sceneRevision", "outcome.presetSelection == presets.selection",
                "sourceRevision: input.snapshot.sceneRevision", "revision.document == lastOutcome?.sourceRevision.document"])
    check_text(client / "Features/Preview/PreviewTabView.swift", ["preview.staleSlice"])


def check_plate_workflow(client):
    app = client / "App"
    check_text(app / "FileMenu.swift", ["file.plateWorkflow", "Button(action: onWorkflow)"])
    check_text(app / "RootView.swift",
               ["onWorkflow: openPlateWorkflow", "onDismiss: runWorkflowAction",
                "await environment.commitPendingEdits()", "request(.importModel)", "request(.objects)",
                "environment.workflowBlocker(environment.plateInventory)", "environment.slice(allPlates: false)",
                "environment.restoreSlicedPreview = SlicePreviewKey(job: job", "outcome.jobID == job",
                "await environment.exportGcode(outcome)"])
    check_text(app / "PlateWorkflow.swift",
               ["record(plate: instance.plate, included: instance.printable)", "presets.hasListedMachine",
                "PlateTypeRow(state: bed)", "await document.selectPlate(plate.id)",
                "SliceWarningsList(warnings: outcome.result.warnings, hideBedWarning: hideBedWarning)", "environment.exportBlocker(for: outcome)",
                ".disabled(blocker != nil)", "environment.plateChecks.forJob(outcome.jobID)",
                "if checks.plain", "if checks.archive"],
               ["ShareLink(", "printHost", "GcodeCopy.prepare("])
    check_text(client / "Features/Prepare/PrepareTabView.swift", ["struct PlateTypeRow: View"],
               ["private struct PlateTypeRow: View"])


def check_source_navigation(stage):
    core = stage / "Bridge/engine-cxx"
    source = stage / "Sources"
    preview = source / "OrcaPad/Features/Preview"
    check_text(core / "orca_bridge.h", ["ipad_orca_gcode_source_lines("])
    check_text(core / "orca_bridge.cpp", ["ipad_orca_gcode_source_lines(", "const auto id = moves[i].gcode_id;",
                                          "out != count", "orcapad_keep_move(moves[i].type)"])
    check_text(source / "OrcaBridge/EngineGcode.swift", ["ipad_orca_gcode_source_lines(handle",
               "sourceLines: sourceLines", "raw.lineOffset + Int(id)", "sourceRange: (raw.lineOffset + 1)"])
    check_text(preview / "GcodeNavigation.swift", ["struct GcodeNavigation", "func destination(line:", "func bytes(page:"])
    check_text(preview / "PreviewTabView.swift", ["GcodeLineWindowSheet(store: store", "focusedLayers = section?.layerRange"])
    check_text(preview / "GcodeLineWindow.swift", ["pages.record(line: lineNumber", "preview.currentCommand",
               "nav.destination(line: line", "store.hiddenRoles.remove(move.role)", "store.setTopLayerProgress(hit.progress)",
               "section?.layerRange.contains(hit.layer)", "store.loadedIdentity == identity", "GcodeLineReader.readLines("])


def check_layer_jump(preview):
    check_text(preview.parents[1] / "Viewer/ToolpathRenderer.swift",
               ["PreviewLayerJump.segments(first: layerFirstSegment", "progress: drawRange.topLayerProgress"])
    check_text(preview / "PreviewTabView.swift",
               ["playLayerSequence()", "PreviewLayerJump.frame(at: current.upperBound", "navigationLayers == layers",
                "store.oneLayerMode == single", "store.setLayerRange(lower: next.lowerBound, upper: next.upperBound)"])
    check_text(preview / "PreviewTabView.swift",
               ["PreviewLayerJumpView(store: store, showRange: showRange)", "layerJumpPresented = false",
                "maximum: max(range.count - 1, 0)", "lower: base + lower, upper: base + upper",
                "PreviewLayerJump.step(delta", "focusPlate(nil)", "store.focus(section: section)",
                "store.setLayerRange(lower: range.lowerBound, upper: range.upperBound)",
                "stopPlayback()\n                layerJumpPresented = true", "preview.jumpLayer"],
               ["jumpLayerText"])
    check_text(preview / "PreviewLayerJump.swift",
               ["layerRange.contains(store.upperLayer)", "CalibrationNumber.parse(input)",
                "PreviewLayerJump.interval(from: first, through: last, in: range)", "preview.showRange",
                "store.layer(at: $0)?.z", "max(layers.lowerBound, min(store.lowerLayer, index))",
                "PreviewLayerJump.elapsed(", "PreviewLayerJump.relative(", "PreviewLayerJump.stats(",
                "PreviewLayerJump.window(", "lastMatch: lastMatch", "layer.timeSeconds, layer.segmentCount"])


def check_move_jump(preview):
    check_text(preview / "PreviewTabView.swift",
               ["PreviewMovesView(store: store)", "preview.jumpMove", "preview.playbackOptions",
                "store.topLayerProgress == current", "plan.next(after: current)", "range: playbackRange",
                "markBoundary(end: true)", "markBoundary(end: false)", "seekBoundary(end: false)",
                "store.loadedIdentity == identity", "store.upperLayer == layer", "playbackRange = nil",
                "stopPlayback()\n                moveJumpPresented = true"])
    check_text(preview / "PreviewMoves.swift",
               ["first: layer.firstSegment", "count: layer.segmentCount", "moves.percentage(percent)",
                "searchTool == segment.extruder", "!visibleOnly || !hiddenByFilter(segment)", "total: path.segments.count",
                "moves.seek(from: cursor", "segment.moveType == kind", "segment.role == role",
                "store.setTopLayerProgress(position)", "hiddenByFilter(segment)",
                "moves.extreme(highest: highest)", "guard matches(segment)", "limits.includes(value)",
                "CalibrationNumber.parse(input)", "PreviewMoves.length(from: segment.start",
                "MoveIntervalView(store: store", "identity == store.loadedIdentity", "await Task.yield()",
                "summary.append(", "store.setTopLayerProgress(target)", "preview.measureRange",
                "@ViewBuilder\n    private func details(_ segment: ToolpathSegment) -> some View",
                'Section("Selected move")', 'Text("Engine estimates")',
                "measurement(.actualSpeed, segment)", "measurement(.actualVolumetricRate, segment)",
                "measurement(.fanSpeed, segment)", "measurement(.acceleration, segment)"],
               ["store.setLayerRange(", "store.toggleRole(", "store.showSeams ="])


def check_preview_inspection(preview):
    check_text(preview / "PreviewTabView.swift",
               ["preview.lineTypeFilter", "store.isolateRole(summary.role)", "store.hiddenRoles.removeAll()",
                "preview.bookmarks", "bookmarks.removeAll()", "store.restorePosition(position)",
                "focusedLayers = position.plate", "position.previousLower.map"])
    path = preview / "PreviewInspection.swift"
    check_text(path, ["position.canRestore(identity: loadedIdentity", "layerRange == plate",
                      "hiddenRoles = position.hidden", "showSeams = position.seams",
                      "bookmarks.remove(atOffsets:", "bookmarks.move(fromOffsets:", "PreviewBookmark.edit(",
                      "position.identity == marks[i].position.identity", "guard !alreadySaved else"],
               ["UserDefaults", "GcodeToolpath", "ToolpathSegment"])
    source = path.read_text()
    require(source.index("setLayerRange(lower:") < source.index("setTopLayerProgress(position.move)"),
            "restore layer before move")


def check_device_panel(app):
    check_text(app / "AppEnvironment.swift", ["var plateChecks = DeviceCheck.Evidence()"])
    check_text(app.parent / "Features/Preview/PreviewTabView.swift",
               ["store.externalFile == nil", "environment.plateChecks.loaded(", "environment.plateChecks.navigate(",
                "store.loadedURL == outcome.outputURL", "totals: store.previewTotals",
                "recordPreview(.travel)", ".onAppear { recordPreview(.material) }",
                "preview.travelDistance", "preview.filamentTotal"])
    check_text(app.parent / "Services/GcodePreviewStore.swift",
               ["if segment.moveType == .travel", "totals.addTravel(from: segment.start, to: segment.end)",
                "totals.addTool(volume: stats.volumeMM3", "previewTotals = totals"])
    check_text(app / "AboutView.swift", ["DeviceCheckView(version: versionLine, source: sourceRef)"])
    check_text(app / "DeviceCheck.swift",
               ["targetEnvironment(simulator)", "userInterfaceIdiom == .pad", "isiOSAppOnMac",
                "MTLCreateSystemDefaultDevice()", "mesh.indices.count / 3", ".id(document.presentationRevision)",
                "check.report(answers)", ".id(currentSlice)", ".id(environment.presets.configRevision)",
                "environment.exportBlocker(for: outcome)", "check.progress(answers)", "process.thermalState",
                "process.activeProcessorCount", "environment.plateChecks.forJob(outcome.jobID)",
                "slice.checks.plain : slice.checks.archive", "slice.checks.navigated", ".localOnly: true", ".expirationDate:"],
               ["UIDevice.current.name", "identifierForVendor", "UserDefaults", "ShareLink(", "URLSession"])


def check_engine(stage):
    engine = stage / "upstream/orcaslicer/src/libslic3r"
    check_text(engine.parents[1] / "version.inc", ['set(SoftFever_VERSION "2.5.5")'])
    check_text(engine / "LayerRegion.cpp", ["closing_radius, other_regions_anchors);"])
    check_text(engine / "Preset.cpp", ["out.complete = true;\n        out.install = true;"],
               ["remove_preset_files(", "discard_file"])
    check_text(engine / "Preset.hpp", forbidden=["discard_file"])
    check_text(engine / "PrintObject.cpp", ["if (layer_idx > 0)\n                        combine[layer_idx - 1] = num_layers;"])
    obj = (engine / "PrintObject.cpp").read_text()
    support = obj.split("void PrintObject::generate_support_material(", 1)[1].split("this->set_done(posSupportMaterial)", 1)[0]
    require("this->clear_overhangs_for_lift();" in support and "if (this->supports_depend_on_walls())" in obj
            and "posSimplifySupportPath, posDetectOverhangsForLift });" in obj, "support invalidation")
    check_text(engine / "Arachne/SkeletalTrapezoidation.cpp", ["&& is_odd"],
               ["Reversing even wall line causes"])
    check_text(engine / "PrintObject.cpp", ["std::move(region_tops[idx_layer][region_id])"])
    check_text(engine / "LayerRegion.cpp", ["regions().size() > 1 ? &this->fill_expolygons : nullptr",
                                            "union_ex(src, intersection_ex(closed, *fill_boundaries))"])
    check_text(engine / "PerimeterGenerator.cpp", ["apply_extra_perimeters(infill_exp, surface.expolygon)",
               "apply_extra_perimeters(result.infill, all_surfaces[surface_idx].expolygon)",
               "detect_bridging_direction(hanging, lower_slices_below_walls)"])
    check_text(engine / "GCode/GCodeProcessor.cpp",
               ["format_line_M73_stop_float = [this, format_time_float]", "if (this->m_disable_m73)"])
    check_text(engine / "GCodeWriter.hpp", ["m_max_travel_acceleration = m_max_acceleration;"])
    check_text(engine / "GCode.cpp", ["a1_shared_acceleration(print)", "m_writer.limit_shared_acceleration(cap)",
                                     "overhang_fan_active(pre_processed_point.overlap",
               "std::adjacent_find(new_points.begin(), last_point", "wall_order->placed, wall_order->next"],
               ["pre_fan_enabled && cur_fan_enabled"])
    check_text(engine / "GCode/SeamPlacer.cpp", ["!follows_direction && !turns_before_outer_wall"])
    check_text(engine / "BeltTransform.cpp", ["BeltTransformPipeline::infinite_axis_edge", "belt_printer_infinite_y"])
    check_text(engine / "GCode/GCodeProcessor.cpp",
               ["BeltTransformPipeline::infinite_axis_edge(config)", "BuildVolume::open_edge(plate_printable_bbox"])
    check_text(engine / "BeltGCode.cpp", ["this->origin() - plate_origin", "this->set_origin(plate_origin +"])
    check_text(engine / "PrintObjectSlice.cpp", ["shift_without_plate_offset() - this->center_offset()"])


def check(stage, pad):
    check_engine(stage)
    bridge = stage / "Bridge"
    check_text(bridge / "engine-cxx/orca_bridge.cpp", ["if (!oversized) return static_cast<int>(index);", "return first_overlap;"])
    check_text(bridge / "engine-cxx/orca_bridge.h",
               ["#define ORCA_BRIDGE_ABI_VERSION ((uint32_t)45)", "#define IPAD_ORCA_MAX_PAINT_DABS 128",
                "orca_result ipad_orca_paint_stroke("])
    check_text(bridge / "build-xcframework.sh", ["arm64-apple-ios17.0"])
    check_text(bridge / "engine-sources.sh", ["f1862f38f83568d96e814e469ab61f88336cc595",
                                              "task_dispatcher task_group_context thread_dispatcher"])
    check_text(bridge / "build-core.sh", ["-std=c++17 -O2 -DNDEBUG", "-D__TBB_RESUMABLE_TASKS=0"],
               ["-ffast-math", "-march=native", "-mcpu=native"])
    check_text(stage / "Package.swift", [".iOS(.v17)", "Prebuilt/OrcaBridgeCore.xcframework"])
    check_text(stage / "Distribution/project.yml", ['TARGETED_DEVICE_FAMILY: "2"', "PRODUCT_NAME: iPad Orca",
                                                     'deploymentTarget: "17.0"', "CODE_SIGN_STYLE: Automatic"],
               ["Python.framework", "install-python.sh"])
    check_text(stage / "Distribution/project.yml",
               ['MARKETING_VERSION: "${MARKETING_VERSION}"', 'CURRENT_PROJECT_VERSION: "${BUILD_NUMBER}"',
                'PRODUCT_BUNDLE_IDENTIFIER: "${BUNDLE_ID}"'])
    check_text(stage / "Distribution/build-sideload.sh",
               ["--project-only", 'wrong build number', 'wrong version'],
               ['OVERRIDES', 'CURRENT_PROJECT_VERSION='])
    info = plistlib.loads((stage / "App-Info.plist").read_bytes())
    require(not {"NSBonjourServices", "NSLocalNetworkUsageDescription",
                 "NSAppTransportSecurity", "CFBundleURLTypes"}.intersection(info), "network settings")
    types = {uti.split(".")[-1] for item in info["CFBundleDocumentTypes"] for uti in item["LSItemContentTypes"]}
    require({"stl", "3mf", "gcode"} <= types, "missing Files document type")
    client = stage / "Sources/OrcaPad"
    check_touch(client)
    check_bed_review(client)
    check_local_export(client)
    check_plate_package(client)
    check_plate_files(client)
    check_comparison(client)
    check_grid(client)
    check_plate_workflow(client)
    check_session_revision(client)
    check_source_navigation(stage)
    check_layer_jump(client / "Features/Preview")
    check_move_jump(client / "Features/Preview")
    check_preview_inspection(client / "Features/Preview")
    app = client / "App"
    check_device_panel(app)
    check_text(app / "RootView.swift", ["[.home, .prepare, .preview]", "guard url.isFileURL",
                                       "onHome: { selectedTab = .home }", "onImport: { request(.importModel) }",
                                       "onProject: openPlateWorkflow", "onHelp: { tipsPresented = true }",
                                       "lastOutcome?.jobID", "selectedTab = .preview", "PreviewTabView()"],
               ["AppTab.device", "onPrint:", "environment.plugins.", "environment.printers."])
    check_text(app / "AppEnvironment.swift", ['await presets.load(account: "")'],
               ["plugins.startEnabled()", "await cloud.restore()", "await checkProfileUpdatesAtLaunch()"])
    bar = app / "DesktopTopBar.swift"
    actions = app / "TopBarSliceButton.swift"
    offline = ["onPrint", "environment.printers.", "environment.plugins."]
    check_text(bar, ["ViewThatFits", "CalibrationMenuItems(onSelect: onCalibrate)", "Button(action: onProject)"],
               offline + ["selection = .device"])
    check_text(actions, ["Button(action: onImport)", "Button(action: onHelp)", "sliceMenu", ".disabled(cannotSlice)",
                         "slice(allPlates: true)", "environment.slice(", "environment.slicing.cancel()"], offline)
    # Both placeholders must remain inert, even if a future style change hides the disabled state.
    for path, identifier in [(bar, "tab.device"), (actions, "action.print")]:
        before, marker, _ = path.read_text().partition(f'.accessibilityIdentifier("{identifier}")')
        button = before.rsplit("Button ", 1)[-1].strip()
        require(marker and button.startswith("{} label:") and ".disabled(true)" in button,
                f"{identifier} must be a disabled button with an empty action")
    check_text(app / "FileMenu.swift",
               ['"file.home"', 'Button(action: onHome)', "Migrate Filament Presets", "GcodeExportButton(outcome: outcome)"],
               ["onPlugins", "exportGcode3mf"])
    check_text(app / "RootView.swift", ["GcodeExportReview(request: request)"])
    output = (client / "Services/EnginePaths.swift").read_text().split("func gcodeOutputURL(", 1)[1]
    output = output.split("func uniqueFileURL(", 1)[0]
    require("fileManager.temporaryDirectory" in output and ".documentDirectory" not in output,
            "unreviewed slice output must stay private")
    check_text(client / "Services/GcodeExport.swift",
               ["await commitPendingEdits()", "canPrintPlate", "slicing.lastOutcome?.jobID == outcome.jobID",
                "GcodeExport.matchesReport(",
                "SliceWarningsList(warnings: outcome.result.warnings, hideBedWarning: hideBedWarning)", "GcodeCopy.prepare(",
                "GcodeExport.filename(name)", "environment.gcodeExport?.id == request.id",
                "SavedGcodeReview(snapshot: submitted", "copy.checkSaved(url)", "matches: result == .match",
                "ToolpathOpen(url: snapshot.url, retainedCopy: snapshot)",
                "DesktopGcodeReview(source: request.url", "GcodeComparison.compare(source: local",
                "worker.cancel()", "url.stopAccessingSecurityScopedResource()",
                "picker.delegate = context.coordinator", "owner.finish(!urls.isEmpty)",
                "UIDocumentPickerViewController(forExporting: [url], asCopy: true)"])
    check_preset_catalog(client)
    check_preset_files(client)
    check_text(client / "Services/SliceService.swift", ["input.plater.slice("])
    check_text(client / "Features/Preview/PreviewTabView.swift",
               ["LayerRangeSlider(", "store.upperLayer", r'store.loadedIdentity == "slice:\(outcome.jobID)"',
                "SliceWarningsList(warnings: outcome.result.warnings, hideBedWarning: hideBedWarning)", "preview.sliceWarnings",
                r'identity: "external:\(UUID().uuidString)"', 'store.loadedIdentity?.hasPrefix("external:")',
                "GcodeExportButton(outcome: outcome)", "store.loadedURL == outcome.outputURL"])
    check_text(client / "Features/Prepare/PrepareTabView.swift",
               ["bed_temperature_too_high_than_filament", "not_support_traditional_timelapse",
                "GcodeExportButton(outcome: outcome)",
                '($0.level == .critical || $0.code != "not_generate_timelapse") &&'], ["ShareLink(item: outcome.outputURL)"])
    check_text(client / "App/AboutView.swift", ["OrcaSlicer 2.5.5 · OrcaPad 7e5e564a"])
    check_text(client / "Services/ProfileUpdates.swift", ['engineVersion = "2.5.5"'])
    resources = client / "Resources"
    require(not (resources / "Plugins").exists(), "unexpected plugin resources")
    for name, origin in [("AGPL-3.0.txt", "LICENSE"), ("THIRD_PARTY.md", "THIRD_PARTY.md")]:
        require((resources / "Licenses" / name).read_bytes() == (pad / origin).read_bytes(), name)
    require(any((resources / "Licenses/licenses").glob("*.txt")), "empty license bundle")
    compare_profiles(resources / "system", pad.parent / "desktop/resources/profiles", with_pom=True)
    check_profiles(resources / "system")
    check_swift(stage)
    print("Offline source checks passed for the client, bridge configuration and five preset samples.")


def check_preset_catalog(client):
    store = client / "Stores/PresetStore.swift"
    source = store.read_text()
    load = source.split("func load(account", 1)[1].split("return PresetLoadPayload", 1)[0]
    select = source.split("func select(kind:", 1)[1].split("return true", 1)[0]
    for fragment, switch in [(load, "try engine.restoreSelection("), (select, "try engine.selectMachine(")]:
        for kind in ("filament", "process"):
            listing = f"engine.entries(kind: .{kind})"
            require(0 <= fragment.find(switch) < fragment.find(listing), f"refresh {kind} after selection")
    check_text(client.parents[1] / "Bridge/engine-cxx/orca_bridge.cpp",
               ["ipad_orca_select_recipe(", "candidate = std::move(pending.bundle)",
                "orca_presets_set_bed_type(&pending", "orca_presets_set_value(&pending"])
    check_text(client.parent / "OrcaBridge/EnginePresets.swift", ["ipad_orca_select_recipe(handle", "ipad_orca_restore_presets(handle"])
    require(source.count("try engine.restoreSelection(machine: stored.machine") == 2,
            "check stored combinations on launch and folder changes")
    check_text(store, ["try engine.selectRecipe(", "requestedPlate ?? memory[selected.machine]"])
    check_text(store, ["filaments = refreshedFilaments", "guard !installed.isEmpty else { return source }",
                       "remember: Bool = false", "try engine.restoreSelection(machine: restoring.machine", "if remember { rememberProfile(kind, name: selectedName(for: kind)) }",
                       "rememberProfile(.filament, name: actual)", "name: name, remember: true) else { return }"])
    check_text(client / "Features/Prepare/ResolvedConfigView.swift",
               ["ProfileComparisonView(reference: reference, current: current)", "presets.profileReference = current",
                "capturedRevision == presets.configRevision", "await next.load(presets: presets)"])
    check_text(client / "Features/Prepare/PresetCatalog.swift",
               ["entry.origin == .system || entry.origin == .user", "PresetHistory.recording(",
                "presets.missingInSet(item)", "presets.matchesSet(item)", "recipe: item.settings",
                "modified.isSubset(of: SavedProcessSettings.keys)",
                "presets.modifiedKeys(in:", "presets.filamentCount != 1", "restoring: requested"])
    check_text(client / "Features/Prepare/PrepareTabView.swift",
               ["presets.matchCount", "PresetHistory.removing(PresetKey(kind, entry)", "allowsFullSwipe: false",
                "let query = PresetQuery(search.wrappedValue)", "presets.installedPrinters.intersection",
                "selectedFilaments.formUnion", "$0.origin == .system && $0.isCompatible",
                "guard name != current else { return }", "guard !filtering || entry.isCompatible",
                "PresetHistory.matching(recentData, kind: kind.rawValue, in: matches)",
                "vendor == nil || entry.vendor == vendor", "name: pending.name, remember: true",
                "presets.select(kind: kind, name: name, remember: true)"],
               ["preselectCompatibleFilaments", "entry.vendor == printer.vendor"])


def check_preset_files(client):
    core = client.parents[1] / "Bridge/engine-cxx"
    check_text(core / "DesktopProfiles.hpp", ['result.back()["importIssue"]', "require(!unsupported_overhang_speed(doc)"])
    check_text(core / "orca_bridge.cpp", ["ipad_profiles::unsupported_overhang_speed(root)"])
    check_text(client / "Viewer/MetalCanvas.swift", ["scene.bed != coordinator.lastBed"])
    for renderer in ("Renderer", "ToolpathRenderer"):
        check_text(client / f"Viewer/{renderer}.swift", ["artwork.load(", "artwork.draw("])
    for entry in ("App/AppEnvironment.swift", "Features/Preview/PreviewTabView.swift"):
        check_text(client / entry, [".art = BedArtPaths("])
    check_text(client / "Viewer/BedArtwork.swift", ["DesktopBedFiles.triangles(", "DesktopBedFiles.texture(",
                                                    "CGImageSourceCreateThumbnailAtIndex", "try await device.makeLibrary(",
                                                    "guard !Task.isCancelled, paths == next else"])

    for path in ("App/FileMenu.swift", "Features/Prepare/PrepareTabView.swift"):
        check_text(client / path, ["PresetImportCommands()", "PresetExportCommands()"])
    check_text(client / "App/RootView.swift", [".modifier(PresetFilePicker())"])
    check_text(client / "Features/Prepare/PresetFiles.swift", ["PrinterPackageReview(presets: app.presets)", "ShareLink(item: package)"])
    check_text(client / "Stores/PresetStore.swift", ["engine.printerPackage(selection:", "Printer.orca_printer"])
    check_text(client / "Features/Prepare/DesktopProfiles.swift",
               ["store.exportPrinterPackage(choice)", "$choice.processes", "$choice.filaments", "$0.origin == .user && $0.isCompatible",
                "NSFileCoordinator()", "startAccessingSecurityScopedResource()", "stopAccessingSecurityScopedResource()",
                "initial[index].importIssue == nil", "if let issue = row.importIssue",
                "DesktopProfile.plan(reviewed", "engine.importDesktopProfiles(", "store.withExclusiveSession",
                "await store.reloadFromEngine()", "entry.origin == .user"])
    check_text(client / "Features/Prepare/PresetFiles.swift",
               ["allowsMultipleSelection: app.presetFileKind == .desktop", "DesktopBatch.read(urls)", "DesktopImportView("])
    check_text(client / "Features/Prepare/PresetFiles.swift",
               ["case .bundle: [.folder]", "bundle.id.startAccessingSecurityScopedResource()",
                "bundle.id.stopAccessingSecurityScopedResource()", "presets.importBundle(at: index)",
                "environment.commitPendingEdits()", "presets.exportCurrentConfigs()",
                "SavedPresetSetsView()", "$app.showSavedPresetSets", "VendorChooser(bundle: bundle)", "guard reviewed.accepts(latest)",
                ".disabled(value.missing > 0)", "kind != .typeRegular", "kind == .typeDirectory"])
    check_text(client / "Stores/PresetStore.swift",
               ["engine.migrateLegacyFilaments()", "migration.backup",
                'EnginePaths.copyImportIntoSandbox(url, kind: "preset")',
                "engine.importPreset(from: sandboxURL.path)", "engine.importIni(path: sandboxURL.path)",
                "bedType?.current != oldValue?.current { configRevision += 1 }",
                "filamentSlots != oldValue { configRevision += 1 }"])
    slicing = (client / "Services/SliceService.swift").read_text()
    require(slicing.count("guard !presets.isSelecting else") == 2, "slice during preset change")
    require("outcome.configRevision == presets.configRevision" in slicing, "stale slice after preset edit")


if __name__ == "__main__":
    check(Path(sys.argv[1]), Path(sys.argv[2]))
