// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca. Focused offline checks using a cached OrcaPad host archive.
#include "orca_bridge.h"
#include "libslic3r/Model.hpp"
#include "libslic3r/Print.hpp"
#include "libslic3r/PresetBundle.hpp"
#include "libslic3r/Format/bbs_3mf.hpp"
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

// Reopen with the original 3MF importer and run the toolpath reader on
// the extracted member. This test only accepts its own local fixture.
static void reopen(const std::string &archive, const std::string &folder, int64_t bytes)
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
    require(std::ifstream(path, std::ios::ate).tellg() == bytes, "extracted byte count");

    orca_gcode *gcode = nullptr;
    check(orca_gcode_load(path.c_str(), &gcode));
    std::unique_ptr<orca_gcode, decltype(&orca_gcode_free)> owner(gcode, orca_gcode_free);
    orca_toolpath paths{};
    check(orca_gcode_toolpath(gcode, &paths));
    const auto layers = paths.layer_count, segments = paths.segment_count;
    orca_toolpath_dispose(&paths);
    require(layers && segments, "empty extracted preview");
    std::cout << "Reopened " << layers << " layers and " << segments << " segments.\n";
}

int main(int argc, char **argv)
{
    if (argc != 4) return 2;
    try {
        check(orca_engine_set_resources_dir(argv[1]));
        orca_presets *bundle = nullptr;
        check(orca_presets_new(argv[2], &bundle));
        std::unique_ptr<orca_presets, decltype(&orca_presets_free)> presets(bundle, orca_presets_free);
        check(orca_presets_select(bundle, "Bambu Lab A1 0.4 nozzle", "Bambu PLA Basic @BBL A1",
                                  "0.20mm Standard @BBL A1"));
        orca_plater *plater = nullptr;
        check(orca_plater_new(&plater));
        std::unique_ptr<orca_plater, decltype(&orca_plater_free)> owner(plater, orca_plater_free);
        orca_object_id object = 0;
        orca_revision revision = 0;
        check(orca_plater_add_shape_object(plater, ORCA_SHAPE_CUBE, 8, 100, 100, &object, &revision));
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
        for (uint32_t i = 0; i < original.warning_count; ++i) {
            const auto &w = original.warnings[i];
            if (w.level == ORCA_SLICE_WARNING_CRITICAL)
                require(w.source == ORCA_SLICE_SOURCE_GCODE && w.code.data && w.message.data &&
                        std::string(w.code.data) == "bed_temperature_too_high_than_filament" &&
                        std::string(w.message.data) == "1000C001", "unexpected blocking warning");
        }
        orca_slice_report_dispose(&original);
        auto package = [&](int plate, int64_t length) {
            return ipad_orca_package_plate(plater, bundle, plate, source.c_str(), length,
                                           archive.c_str(), job, &saved);
        };
        for (auto r : {package(1, bytes), package(0, bytes - 1)}) {
            require(r.code != ORCA_STATUS_OK, "accepted wrong job data");
            orca_result_dispose(&r);
        }
        require(!std::ifstream(archive), "invalid request wrote an archive");
        check(package(0, bytes));
        require(saved.gcode_bytes > 0 && std::ifstream(archive, std::ios::ate).tellg() == saved.gcode_bytes,
                "archive byte count");
        require(std::ifstream(source, std::ios::ate).tellg() == bytes, "preview changed");
        orca_slice_report_dispose(&saved);
        reopen(archive, base + "-readback", bytes);
        std::cout << "Plate package and stale input checks passed.\n";
    } catch (const std::exception &error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
