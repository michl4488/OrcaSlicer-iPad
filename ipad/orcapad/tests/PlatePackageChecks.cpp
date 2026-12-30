// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca. Focused offline checks using a cached OrcaPad host archive.
#include "orca_bridge.h"
#include "libslic3r/Model.hpp"
#include "libslic3r/Print.hpp"
#include "libslic3r/PresetBundle.hpp"
#include "libslic3r/Format/bbs_3mf.hpp"
#include <algorithm>
#include <array>
#include <charconv>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

static void check(orca_result result)
{
    const auto code = result.code;
    const std::string message(result.diagnostic.data ? result.diagnostic.data : "");
    orca_result_dispose(&result);
    if (code != ORCA_STATUS_OK)
        throw std::runtime_error("Bridge error " + std::to_string(code) + " " + message);
}

static void require(bool ok, const char *what)
{
    if (!ok) throw std::runtime_error(what);
}

static void match(const std::string &source, const std::string &copy)
{
    std::ifstream a(source, std::ios::binary), b(copy, std::ios::binary);
    require(a && b, "missing file");
    std::array<char, 65536> left{}, right{};
    do {
        a.read(left.data(), left.size());
        b.read(right.data(), right.size());
        require(a.gcount() == b.gcount() && std::equal(left.begin(), left.begin() + a.gcount(), right.begin()),
                "reopened toolpath differs from original");
    } while (a && b);
    require(a.eof() && b.eof(), "incomplete comparison");
}

static void import_second(orca_plater *plater, const char *path)
{
    orca_object_id object = 0;
    orca_revision revision = 0;
    orca_scene_snapshot scene{};
    check(orca_plater_set_bed(plater, 0, 0, 256, 256, 256, &scene));
    orca_scene_snapshot_dispose(&scene);
    // A taller object on plate 1 must not appear in the plate 2 toolpath.
    check(orca_plater_add_shape_object(plater, ORCA_SHAPE_CUBE, 28, 80, 80, &object, &revision));
    orca_plate_id second = 0;
    check(orca_plater_plate_add(plater, &second, &revision));
    check(orca_plater_plate_select(plater, second, &scene));
    require(scene.current_plate == 1, "wrong active plate");
    const auto plate = scene.plates[1];
    const double x = plate.origin[0] + plate.size[0] / 2, y = plate.origin[1] + plate.size[1] / 2;
    orca_scene_snapshot_dispose(&scene);
    uint32_t count = 0;
    check(orca_plater_import_model(plater, path, x, y, &object, &count, &revision));
    check(orca_plater_snapshot(plater, &scene));
    require(count == 1 && scene.object_count == 2 && scene.objects[1].id == object &&
            scene.objects[1].instance_count == 1 && scene.objects[1].index_count == 36,
            "expected the repository 20 mm STL cube");
    auto instance = scene.objects[1].instances[0];
    require(instance.plate == 1, "import not on second plate");
    orca_scene_snapshot_dispose(&scene);
    instance.transform.rotation_z = std::acos(-1.0) / 6;
    instance.transform.offset_x += 7;
    check(orca_plater_instance_set(plater, object, instance.id, &instance.transform, "Rotate and move", &revision));
}

static uint32_t inspect_preview(const std::string &path, bool second, const std::string &index_path)
{
    orca_gcode *gcode = nullptr;
    check(orca_gcode_load(path.c_str(), &gcode));
    std::unique_ptr<orca_gcode, decltype(&orca_gcode_free)> owner(gcode, orca_gcode_free);
    orca_toolpath paths{};
    check(orca_gcode_toolpath(gcode, &paths));
    require(paths.layer_count && paths.segment_count, "empty extracted preview");
    std::ofstream index(index_path);
    index << "z_mm,first_segment,segment_count\n";
    uint64_t cursor = 0;
    for (uint32_t i = 0; i < paths.layer_count; ++i) {
        const auto &layer = paths.layers[i];
        require(layer.segment_count && uint64_t(layer.first_segment) + layer.segment_count <= paths.segment_count,
                "unbrowsable layer range");
        require(layer.first_segment == cursor && std::isfinite(layer.z), "discontinuous layer index");
        cursor += layer.segment_count;
        index << layer.z << ',' << layer.first_segment << ',' << layer.segment_count << '\n';
    }
    index.close();
    require(index && cursor == paths.segment_count, "incomplete preview index");
    if (second) {
        require(paths.layer_count == 100 && std::abs(paths.layers[99].z - 20) < 0.001, "wrong plate height");
        float lo = 256, hi = 0;
        for (uint32_t i = 0; i < paths.segment_count; ++i) {
            const auto &move = paths.segments[i];
            // As in the bridge layer builder, use actual extrusion positions.
            // Reprocessed moves need not carry a positive print_z field.
            if (move.move_type != 10 || move.end[2] < 10 || move.end[2] > 19) continue;
            lo = std::min(lo, move.end[0]);
            hi = std::max(hi, move.end[0]);
        }
        require(std::abs((lo + hi) / 2 - 135) < 1 && hi - lo > 25 && hi - lo < 28,
                "plate-relative rotation or translation lost");
    }
    std::cout << "Reopened " << paths.layer_count << " layers and " << paths.segment_count << " segments.\n";
    const auto count = paths.layer_count;
    orca_toolpath_dispose(&paths);
    return count;
}

// Reopen with the original 3MF importer and run the toolpath reader on
// the extracted member. Use only trusted, locally generated fixtures.
static uint32_t reopen(const std::string &archive, const std::string &folder, const std::string &source, bool second)
{
    using namespace Slic3r;
    std::filesystem::create_directories(folder + "/Metadata");
    Model model;
    model.set_backup_path(folder);
    PlateDataPtrs plates;
    std::vector<Preset *> presets;
    DynamicPrintConfig config;
    ConfigSubstitutionContext substitutions(ForwardCompatibilitySubstitutionRule::Enable);
    Semver version;
    bool bbl = false, orca = false;
    const bool loaded = load_bbs_3mf(archive.c_str(), &config, &substitutions, &model, &plates,
        &presets, &bbl, &orca, &version, nullptr, LoadStrategy::LoadModel | LoadStrategy::LoadConfig |
        LoadStrategy::LoadAuxiliary | LoadStrategy::Silence);
    const auto path = plates.size() == 1 ? plates.front()->gcode_file : std::string();
    release_PlateData_list(plates);
    for (auto *preset : presets) delete preset;
    require(loaded && orca && !path.empty(), "failed to reopen the sliced plate");
    match(source, path);
    const auto count = inspect_preview(path, second, folder + "/layers.csv");
    std::array<int64_t, 256> sizes{};
    const auto target = folder + "/preview.gcode";
    require(ipad_orca_plate_file(archive.c_str(), 0, nullptr, sizes.data(), sizes.size()) == 0 &&
            sizes[0] == std::ifstream(source, std::ios::ate).tellg() &&
            std::count(sizes.begin(), sizes.end(), 0) == 255, "wrong plate listing");
    require(ipad_orca_plate_file(archive.c_str(), 1, target.c_str(), sizes.data(), sizes.size()) == 0,
            "iPad reader failed");
    match(source, target);
    return count;
}

int main(int argc, char **argv)
{
    try {
        if (argc >= 2 && std::string(argv[1]) == "--read-plate") {
            if (argc != 7) return 2;
            uint32_t expected = 0;
            const std::string layers = argv[6];
            const auto end = layers.data() + layers.size();
            const auto parsed = std::from_chars(layers.data(), end, expected);
            require(parsed.ec == std::errc{} && parsed.ptr == end && expected > 0, "Invalid layer count");
            check(orca_engine_set_resources_dir(argv[2]));
            require(std::filesystem::create_directory(argv[5]), "Use a new readback folder");
            require(reopen(argv[3], argv[5], argv[4], false) == expected, "Unexpected layer count");
            return 0;
        }
        const bool reference = argc == 6 && std::string(argv[5]) == "--reference";
        if (argc != 4 && argc != 5 && !reference) return 2;
        const bool second = argc == 5;
        check(orca_engine_set_resources_dir(argv[1]));
        orca_presets *bundle = nullptr;
        check(orca_presets_new(argv[2], &bundle));
        std::unique_ptr<orca_presets, decltype(&orca_presets_free)> presets(bundle, orca_presets_free);
        if (second || reference)
            check(ipad_orca_select_recipe(bundle, "Bambu Lab A1 0.4 nozzle", "Bambu PLA Basic @BBL A1",
                                           "0.20mm Standard @BBL A1", 4, "gyroid", "15%", "0", "0"));
        else check(orca_presets_select(bundle, "Bambu Lab A1 0.4 nozzle", "Bambu PLA Basic @BBL A1",
                                  "0.20mm Standard @BBL A1"));
        orca_plater *plater = nullptr;
        check(orca_plater_new(&plater));
        std::unique_ptr<orca_plater, decltype(&orca_plater_free)> owner(plater, orca_plater_free);
        orca_object_id object = 0;
        orca_revision revision = 0;
        if (reference) {
            uint32_t count = 0;
            check(orca_plater_import_model(plater, argv[4], 128., 128., &object, &count, &revision));
            require(count == 1, "expected one reference model");
        } else if (second) import_second(plater, argv[4]);
        else check(orca_plater_add_shape_object(plater, ORCA_SHAPE_CUBE, 8, 100, 100, &object, &revision));
        const std::string base = std::string(argv[3]) + "/reviewed";
        const std::string source = base + ".gcode", archive = base + ".gcode.3mf";
        require(!std::ifstream(source) && !std::ifstream(archive), "Use a fresh scratch directory");
        orca_slice_job *job = nullptr;
        check(orca_slice_job_new(&job));
        std::unique_ptr<orca_slice_job, decltype(&orca_slice_job_free)> token(job, orca_slice_job_free);
        std::vector<uint8_t> pixels(32 * 32 * 4, 192);
        check(orca_slice_job_set_thumbnail(job, 32, pixels.data()));
        orca_slice_report original{}, saved{};
        check(orca_plater_slice_to_gcode_with_presets(plater, bundle, source.c_str(), nullptr, nullptr, job, &original));
        const int64_t bytes = original.gcode_bytes;
        bool thermal = false, blocked = false;
        unsigned timelapse = 0, legacy = 0;
        for (uint32_t i = 0; i < original.warning_count; ++i) {
            const auto &w = original.warnings[i];
            const bool bed = w.source == ORCA_SLICE_SOURCE_GCODE && w.code.data && w.message.data &&
                std::string(w.code.data) == "bed_temperature_too_high_than_filament" &&
                std::string(w.message.data) == "1000C001";
            thermal |= bed;
            // GCodeProcessor.cpp:8505 emits one advisory and an older A-series
            // compatibility record. The original levels stay in the 3MF report.
            if (w.level == ORCA_SLICE_WARNING_CRITICAL && !bed) {
                if (reference && w.source == ORCA_SLICE_SOURCE_GCODE && !w.detail.length &&
                    w.code.data && w.message.data &&
                    std::string(w.code.data, w.code.length) == "not_support_traditional_timelapse") {
                    const std::string id(w.message.data, w.message.length);
                    if (id == "10018003") ++timelapse;
                    else if (id == "1000C003") ++legacy;
                    else blocked = true;
                } else blocked = true;
            }
            if (reference && w.message.data)
                std::cerr << "Reference warning " << w.level << " " << w.message.data << '\n';
        }
        orca_slice_report_dispose(&original);
        if (blocked || timelapse != legacy || timelapse > 1) {
            std::filesystem::rename(source, source + ".blocked");
            require(reference && thermal, "unexpected blocking warning");
            std::cerr << "Quarantined reference, package withheld.\n";
            return 3;
        }
        require(!reference || thermal, "missing reference temperature warning");
        auto package = [&](int plate, int64_t length) {
            return ipad_orca_package_plate(plater, bundle, plate, source.c_str(), length,
                                           archive.c_str(), job, &saved);
        };
        for (auto r : {package(!second, bytes), package(second, bytes - 1)}) {
            require(r.code != ORCA_STATUS_OK, "accepted wrong job data");
            orca_result_dispose(&r);
        }
        require(!std::ifstream(archive), "invalid request wrote an archive");
        check(package(second, bytes));
        require(saved.gcode_bytes > 0 && std::ifstream(archive, std::ios::ate).tellg() == saved.gcode_bytes,
                "archive byte count");
        require(std::ifstream(source, std::ios::ate).tellg() == bytes, "preview changed");
        orca_slice_report_dispose(&saved);
        reopen(archive, base + "-readback", source, second);
        std::cout << "Plate package and stale input checks passed.\n";
    } catch (const std::exception &error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
