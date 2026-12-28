// SPDX-License-Identifier: AGPL-3.0-only
// Based on OrcaSlicer #18602 by raistlin7447. Compare local G1 moves via the offline bridge.
#include "orca_bridge.h"
#include "libslic3r/GCodeReader.hpp"
#include <algorithm>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <iterator>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

using namespace Slic3r;
namespace fs = std::filesystem;
#define CHECK(expr) do { if (!(expr)) throw std::runtime_error(#expr); } while (false)

static void check(orca_result result)
{
    const auto status = result.code;
    const std::string message(result.diagnostic.data ? result.diagnostic.data : "");
    orca_result_dispose(&result);
    if (status != ORCA_STATUS_OK) throw std::runtime_error(message);
}

static std::vector<Vec3d> moves(orca_presets *bundle, const fs::path &path, const std::string &axis, bool second_row)
{
    orca_plater *raw = nullptr;
    check(orca_plater_new(&raw));
    std::unique_ptr<orca_plater, decltype(&orca_plater_free)> holder(raw, orca_plater_free);
    double x0, y0, x1, y1;
    check(orca_presets_print_volume(bundle, &x0, &y0, &x1, &y1));
    orca_scene_snapshot scene{};
    check(orca_plater_set_bed(raw, x0, y0, x1 - x0, y1 - y0, 250, &scene));
    orca_revision revision = 0;
    if (second_row) {
        orca_scene_snapshot_dispose(&scene);
        orca_plate_id last = 0;
        for (int i = 0; i < 3; ++i)
            check(orca_plater_plate_add(raw, &last, &revision));
        check(orca_plater_plate_select(raw, last, &scene));
    }
    CHECK(scene.current_plate == (second_row ? 3 : 0));
    const auto plate = scene.plates[scene.current_plate];
    const double x = plate.origin[0] + 80., y = plate.origin[1] + 60.;
    orca_scene_snapshot_dispose(&scene);
    CHECK(!second_row || (x > x1 && y < y0));
    orca_object_id object = 0;
    check(orca_plater_add_shape_object(raw, ORCA_SHAPE_CUBE, 8, x, y, &object, &revision));
    orca_slice_report report{};
    CHECK(!fs::exists(path));
    check(orca_plater_slice_to_gcode_with_presets(raw, bundle, path.c_str(), nullptr, nullptr, nullptr, &report));
    std::unique_ptr<orca_slice_report, decltype(&orca_slice_report_dispose)> cleanup(&report, orca_slice_report_dispose);
    for (uint32_t i = 0; i < report.warning_count; ++i) {
        const auto &warning = report.warnings[i];
        if (warning.level != ORCA_SLICE_WARNING_CRITICAL) continue;
        CHECK(warning.message.data && warning.code.data);
        std::cerr << path.filename() << " critical warning: " << warning.code.data << " " << warning.message.data << '\n';
        CHECK(warning.source == ORCA_SLICE_SOURCE_GCODE && std::string(warning.message.data) == "1000C001" &&
              std::string(warning.code.data) == "bed_temperature_too_high_than_filament");
    }
    std::ifstream input(path);
    CHECK(input);
    const std::string text(std::istreambuf_iterator<char>(input), {});
    CHECK(text.find("; belt_printer = 1") != std::string::npos);
    CHECK(text.find("; belt_slice_rotation = " + axis + "\n") != std::string::npos);
    std::vector<Vec3d> result;
    GCodeReader reader;
    reader.parse_buffer(text, [&](GCodeReader &self, const GCodeReader::GCodeLine &line) {
        if (line.cmd_is("G1") && (line.has_x() || line.has_y() || line.has_z()))
            result.emplace_back(line.new_X(self), line.new_Y(self), line.new_Z(self));
    });
    CHECK(result.size() > 100);
    return result;
}

int main(int argc, char **argv)
{
    if (argc != 3) return 2;
    try {
        fs::path root(argv[2]);
        CHECK(fs::is_empty(root / "user/default"));
        check(orca_engine_set_resources_dir(argv[1]));
        orca_presets *bundle = nullptr;
        check(orca_presets_new(argv[2], &bundle));
        std::unique_ptr<orca_presets, decltype(&orca_presets_free)> presets(bundle, orca_presets_free);
        check(orca_presets_select(bundle, "IdeaFormer IR3 V2 0.4 nozzle", "Generic PLA @IdeaFormer IR3 V2",
                                  "0.20mm Standard @IdeaFormer IR3 V2"));
        int failed = 0;
        for (const std::string axis : {"x", "y"}) {
            // Use the stock IR3 profile first, then the upstream alternate-axis fixture.
            if (axis == "y") {
                check(orca_presets_set_value(bundle, 0, "belt_slice_rotation", "y"));
                check(orca_presets_set_value(bundle, 0, "belt_slice_rotation_angle", "30"));
                check(orca_presets_set_value(bundle, 0, "gcode_remap_x", "pos_z"));
                check(orca_presets_set_value(bundle, 0, "gcode_remap_y", "pos_y"));
                check(orca_presets_set_value(bundle, 0, "gcode_remap_z", "pos_x"));
            }
            const auto first = moves(bundle, root / (axis + "-first.gcode"), axis, false);
            const auto fourth = moves(bundle, root / (axis + "-fourth.gcode"), axis, true);
            CHECK(first.size() == fourth.size());
            double maximum = 0.;
            for (size_t i = 0; i < first.size(); ++i) {
                CHECK(first[i].allFinite() && fourth[i].allFinite());
                maximum = std::max(maximum, (first[i] - fourth[i]).norm());
            }
            std::cout << axis << ": " << first.size() << " G1 moves, max deviation " << maximum << " mm\n";
            if (!(maximum < 0.01)) ++failed;
        }
        return failed ? 1 : 0;
    } catch (const std::exception &error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
