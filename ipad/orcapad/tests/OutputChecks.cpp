// SPDX-License-Identifier: AGPL-3.0-only
// Adapted from OrcaSlicer fff_print regressions and test_helpers.cpp.
// #18658 raistlin7447, #18599 valerii-bokhan, #18593 ianalexis. See ../README.md.
#include "orca_bridge.h"
#include "libslic3r/CustomGCode.hpp"
#include "libslic3r/GCode/GCodeProcessor.hpp"
#include "libslic3r/GCode/SeamPlacer.hpp"
#include "libslic3r/Layer.hpp"
#include "libslic3r/Print.hpp"
#include "libslic3r/TriangleMesh.hpp"
#include <algorithm>
#include <cstdint>
#include <set>
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <iterator>
#include <limits>
#include <memory>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

using namespace Slic3r;
namespace fs = std::filesystem;
#define CHECK(expr) do { if (!(expr)) throw std::runtime_error(#expr); } while (false)

static fs::path work;

static void init_print(const TriangleMesh &mesh, Print &print, Model &model, DynamicPrintConfig config)
{
    config.set_deserialize_strict({{"gcode_comments", true}});
    ModelObject *object = model.add_object();
    object->name = "control.stl";
    object->add_volume(mesh);
    object->add_instance()->set_offset(Vec3d(100., 100., 0.));
    object->ensure_on_bed();
    print.auto_assign_extruders(object);
    print.apply(model, config);
    print.validate();
    print.set_status_silent();
}

static std::string gcode(Print &print, GCodeProcessorResult *result = nullptr)
{
    static int index = 0;
    const auto path = work / ("case-" + std::to_string(++index) + ".gcode");
    print.process();
    print.export_gcode(path.string(), result);
    std::ifstream input(path, std::ios::binary);
    CHECK(input && fs::file_size(path) > 0);
    return std::string(std::istreambuf_iterator<char>(input), {});
}

// Feed the processor in memory. The iPad review must mirror these pinned warning rules.
static void thermal_thresholds()
{
    auto warns = [](const std::string &bed, int threshold) {
        FullPrintConfig config;
        config.temperature_vitrification.values = {threshold};
        GCodeProcessor processor;
        processor.reset();
        processor.initialize("temperature.gcode");
        processor.initialize_result_moves();
        processor.apply_config(config);
        processor.process_buffer("G90\nM83\nT0\n" + bed + "\nG1 X10 Y10 Z0.2 F1200\nG1 X20 Y10 E1\nG1 X20 Y20 E1\nM140 S0\n");
        processor.finalize(false);
        for (const auto &warning : processor.get_result().warnings) {
            if (warning.error_code != "1000C001") continue;
            CHECK(warning.level == 3 && warning.msg == "bed_temperature_too_high_than_filament");
            CHECK(warning.params.size() == 1 && warning.params.front() == "0");
            return true;
        }
        return false;
    };
    CHECK(!warns("M140 S44.9", 45));
    CHECK(warns("M140 S45", 45));
    CHECK(warns("M190 S45", 45));
    CHECK(warns("M140 S65\nM190 S65", 45));
    CHECK(!warns("M140 S40\nM190 R65", 45));
    CHECK(!warns("M140 S65", 0));
}

static void pauses(bool disable_m73)
{
    auto config = DynamicPrintConfig::full_print_config();
    config.set_deserialize_strict({
        {"nozzle_diameter", "0.4"}, {"filament_diameter", "1.75"},
        {"filament_colour", "#FF0000"}, {"flush_volumes_matrix", "0"},
        {"layer_height", 0.2}, {"initial_layer_print_height", 0.2},
        {"machine_pause_gcode", "M601"}, {"disable_m73", disable_m73}
    });
    Print print;
    Model model;
    init_print(make_cube(20, 20, 20), print, model, config);
    auto &custom = model.plates_custom_gcodes[model.curr_plate_index];
    custom.mode = CustomGCode::SingleExtruder;
    for (double z : {5., 10., 15.})
        custom.gcodes.push_back({z, CustomGCode::PausePrint, 1, "", ""});
    print.apply(model, print.full_print_config());
    std::istringstream input(gcode(print));
    int stops = 0, remaining = 0, fractions = 0;
    for (std::string line; std::getline(input, line); ) {
        std::istringstream fields(line.substr(0, line.find(';')));
        std::string command, arg;
        fields >> command >> arg;
        if (command == "M601") ++stops;
        if (command == "M73") {
            ++remaining;
            if (arg.rfind("C0.", 0) == 0) ++fractions;
        }
    }
    CHECK(stops == 3);
    CHECK((remaining == 0) == disable_m73);
    CHECK(disable_m73 || fractions >= 2);
}

// The fan stays on along the whole wall here, so it is no reason to print the wall in separate moves instead of arcs.
static void arcs()
{
    DynamicPrintConfig config = DynamicPrintConfig::full_print_config();
    config.set_deserialize_strict({
        { "enable_arc_fitting",          "enabled" },
        { "enable_overhang_bridge_fan",  true },
        { "enable_overhang_speed",       false },
        { "initial_layer_print_height",  0.2 },
        { "layer_height",                0.2 },
        { "outer_wall_line_width",       0.42 },
        { "overhang_fan_threshold",      "25%" },
        { "seam_gap",                    "0.3" },
        { "seam_position",               "back" },
        { "slow_down_for_layer_cooling", false },
        { "sparse_infill_density",       "0%" },
        { "wall_direction",              "ccw" },
        { "wall_generator",              "classic" },
        { "wall_loops",                  1 },
    });

    // A disc that overhangs the disc below it by most of a line width all around. Only a nub at the back, where the
    // seam is, supports it. The tab on the right has nothing below it, so the wall after it is a path of its own, from
    // the tab to the nub.
    TriangleMesh discs = make_cylinder(10., 1., 2. * PI / 72.);
    TriangleMesh nub   = make_cube(1.5, 5.35, 1.);
    nub.translate(-0.75f, 5.f, 0.f);
    discs.merge(nub);
    TriangleMesh upper = make_cylinder(10.35, 1., 2. * PI / 72.);
    TriangleMesh tab = make_cube(5., 3., 1.);
    tab.translate(8.f, -3.f, 0.f);
    upper.merge(tab);
    upper.translate(0.f, 0.f, 1.f);
    discs.merge(upper);

    Model model;
    Print print;
    init_print(discs, print, model, config);
    std::istringstream input(gcode(print));
    std::string        line;
    while (std::getline(input, line) && line.rfind(";TYPE:Overhang wall", 0) != 0) {}
    while (std::getline(input, line) && line.rfind(";TYPE:Outer wall", 0) != 0) {}
    CHECK(input);
    size_t arcs = 0;
    while (std::getline(input, line) && line.rfind(";TYPE:", 0) != 0 && line.rfind(";LAYER_CHANGE", 0) != 0) {
        const bool extrudes = line.find(" X") != std::string::npos && line.find(" E") != std::string::npos;
        if (extrudes && (line.rfind("G2 ", 0) == 0 || line.rfind("G3 ", 0) == 0))
            ++arcs;
    }
    CHECK(arcs > 0);
}

// The part cooling fan speed, in percent, at each of `positions` along the front outer wall of `mesh` on the layer at
// `print_z`. Positions are in mm from the left side of the mesh. Not found is -1.
static std::vector<float> front_wall_fan(const TriangleMesh &mesh, const DynamicPrintConfig &config, double print_z,
                                         const std::vector<double> &positions)
{
    Print print;
    Model model;
    init_print(mesh, print, model, config);
    GCodeProcessorResult result;
    gcode(print, &result);

    struct Span
    {
        Vec2d from;
        Vec2d to;
        float fan;
    };
    std::vector<Span> spans;
    Vec2d             min_corner = Vec2d::Constant(std::numeric_limits<double>::max());
    for (size_t i = 1; i < result.moves.size(); ++i) {
        const GCodeProcessorResult::MoveVertex &move = result.moves[i];
        if (move.type != EMoveType::Extrude || move.extrusion_role != erExternalPerimeter ||
            std::abs(move.position.z() - print_z) > 0.01)
            continue;
        spans.push_back({ result.moves[i - 1].position.head<2>().cast<double>(), move.position.head<2>().cast<double>(),
                          move.fan_speed });
        min_corner = min_corner.cwiseMin(spans.back().to);
    }

    const double       left = min_corner.x() - 0.5 * config.get_abs_value("outer_wall_line_width");
    std::vector<float> fan(positions.size(), -1.f);
    for (const Span &span : spans) {
        if (std::max(span.from.y(), span.to.y()) > min_corner.y() + 0.01)
            continue;
        const auto [from, to] = std::minmax({ span.from.x() - left, span.to.x() - left });
        for (size_t i = 0; i < positions.size(); ++i)
            if (positions[i] > from && positions[i] < to)
                fan[i] = span.fan;
    }
    return fan;
}

// The fan of a stretch of wall depends on that stretch alone, not on the one printed after it.
static void fan_coverage()
{
    constexpr float normal_fan   = 20.f;
    constexpr float overhang_fan = 100.f;
    DynamicPrintConfig config = DynamicPrintConfig::full_print_config();
    config.set_deserialize_strict({
        { "bottom_shell_layers",            0 },
        { "close_fan_the_first_x_layers",   0 },
        { "enable_arc_fitting",             "disabled" },
        { "enable_overhang_bridge_fan",     true },
        { "enable_overhang_speed",          true },
        { "fan_max_speed",                  normal_fan },
        { "fan_min_speed",                  normal_fan },
        { "full_fan_speed_layer",           0 },
        { "initial_layer_print_height",     0.2 },
        { "layer_height",                   0.2 },
        { "outer_wall_line_width",          0.4 },
        { "overhang_fan_speed",             int(overhang_fan) },
        { "overhang_fan_threshold",         "25%" },
        { "reduce_fan_stop_start_freq",     true },
        { "seam_position",                  "back" },
        { "slow_down_for_layer_cooling",    false },
        { "slowdown_for_curled_perimeters", false },
        { "sparse_infill_density",          "0%" },
        { "top_shell_layers",               0 },
        { "wall_generator",                 "classic" },
        { "wall_loops",                     1 },
    });

    // A block 16mm wide whose front face is set back by half the wall's width from x = 5.5 to 9mm, up to z = 1mm. The
    // front wall of the layer above overhangs there.
    TriangleMesh block = make_cube(16., 7.8, 1.);
    block.translate(0.f, 0.2f, 0.f);
    block.merge(make_cube(5.5, 1., 1.));
    TriangleMesh right = make_cube(7., 1., 1.);
    right.translate(9.f, 0.f, 0.f);
    block.merge(right);
    TriangleMesh top = make_cube(16., 8., 1.);
    top.translate(0.f, 0.f, 1.f);
    block.merge(top);

    // Clear of the cuts in the wall, which lie 1.95mm apart from its end at 0.2mm.
    std::vector<double> positions;
    for (int i = 1; i < 32; ++i)
        positions.push_back(0.5 * i + 0.25);
    config.set_deserialize_strict({ { "wall_direction", "ccw" } });
    const std::vector<float> ccw = front_wall_fan(block, config, 1.2, positions);
    config.set_deserialize_strict({ { "wall_direction", "cw" } });
    const std::vector<float> cw = front_wall_fan(block, config, 1.2, positions);

    CHECK(ccw == cw);
    for (size_t i = 0; i < positions.size(); ++i) {
        // Between the overhang and the ends of the wall, the fan may switch anywhere.
        const bool overhang  = positions[i] > 5.5 && positions[i] < 9.;
        const bool supported = positions[i] < 2. || positions[i] > 14.;
        if (!overhang && !supported)
            continue;
        CHECK(std::abs(ccw[i] - (overhang ? overhang_fan : normal_fan)) < 0.5);
        CHECK(std::abs(cw[i] - (overhang ? overhang_fan : normal_fan)) < 0.5);
    }
}

static void seams(const std::string &wall_generator, const std::string &wall_sequence,
                  const std::string &wall_direction, const std::string &reverse_internal)
{
    Model model;
    Print print;
    DynamicPrintConfig config = DynamicPrintConfig::full_print_config();
    config.set_deserialize_strict({{"seam_position", "back"}, {"staggered_inner_seams", "1"}, {"wall_loops", "3"},
                                   {"wall_generator", wall_generator}, {"wall_sequence", wall_sequence},
                                   {"wall_direction", wall_direction}, {"overhang_reverse", reverse_internal},
                                   {"overhang_reverse_internal_only", reverse_internal}, {"overhang_reverse_threshold", "0"}});
    init_print(make_cylinder(10, 1), print, model, config);
    GCodeProcessorResult output;
    gcode(print, &output);
    const PrintObject &object = *print.get_object(0);
    SeamPlacer placer;
    placer.init(print, [] {});

    // The first layer ignores the inner-outer-inner order. Of the next two, one is reversed.
    size_t opposite_walls = 0;
    for (size_t layer_idx : {1, 2}) {
        const Layer *layer = object.layers()[layer_idx];
        const Point center = get_extents(layer->lslices).center();
        const ExtrusionEntityCollection walls = layer->get_region(0)->perimeters.flatten();
        CHECK(walls.entities.size() == 3);

        // Also check that GCode::extrude_perimeters hands off the same wall order
        // to the seam placer. Match travel endpoints to the first extrusion of each loop.
        std::vector<Vec2d> starts;
        for (size_t j = 1; j < output.moves.size(); ++j) {
            const auto &move = output.moves[j];
            const auto &previous = output.moves[j - 1];
            if (move.type == EMoveType::Extrude && previous.type != EMoveType::Extrude &&
                (move.extrusion_role == erExternalPerimeter || move.extrusion_role == erPerimeter) &&
                std::abs(move.position.z() - layer->print_z) < 0.01)
                starts.emplace_back(previous.position.head<2>().cast<double>());
        }
        CHECK(starts.size() == walls.entities.size());
        SeamPlacer::PlacedOuterWalls placed_outer_walls;
        Vec2d previous_start = Vec2d::Zero();
        double previous_direction = 0.;
        bool previous_is_outer = false;
        for (size_t i = 0; i < walls.entities.size(); ++i) {
            const auto *loop = dynamic_cast<const ExtrusionLoop *>(walls.entities[i]);
            CHECK(loop != nullptr);
            ExtrusionLoop placed = *loop;
            float overhang = 0.0f;
            const auto *next = i + 1 < walls.entities.size() ? dynamic_cast<const ExtrusionLoop *>(walls.entities[i + 1]) : nullptr;
            placer.place_seam(layer, placed, Point(0, 0), overhang, placed_outer_walls, next);
            const Vec2d start = unscale(Point(placed.first_point() - center));
            const Vec2d expected = unscale(Point(placed.first_point() + object.instances().front().shift));
            CHECK((starts[i] - expected).norm() < 0.01);
            const double direction = placed.is_counter_clockwise() ? 1. : -1.;
            const bool is_outer = loop->inset_idx == 0;
            if (i > 0) {
                // Moves into and out of the outer wall go its way, so the nozzle turns around on the inner walls.
                const double advance = (is_outer ? direction : previous_direction) * std::atan2(cross2(previous_start, start), previous_start.dot(start)) * 10.;
                CHECK(advance > 0.1);
                CHECK(advance < 3.);
                CHECK((direction == previous_direction || is_outer || previous_is_outer));
                opposite_walls += direction != previous_direction;
            }
            previous_start = start;
            previous_direction = direction;
            previous_is_outer = is_outer;
        }
    }
    CHECK((opposite_walls > 0) == (reverse_internal == "1"));
}

static void check(orca_result result)
{
    const auto code = result.code;
    const std::string message(result.diagnostic.data ? result.diagnostic.data : "");
    orca_result_dispose(&result);
    if (code != ORCA_STATUS_OK) throw std::runtime_error(message);
}

static void a1_control()
{
    orca_presets *p = nullptr;
    check(orca_presets_new(work.c_str(), &p));
    std::unique_ptr<orca_presets, decltype(&orca_presets_free)> bundle(p, orca_presets_free);
    check(ipad_orca_select_recipe(p, "Bambu Lab A1 0.4 nozzle", "Bambu PLA Basic @BBL A1",
                                  "0.20mm Standard @BBL A1", 4, "gyroid", "15%", "0", "0"));
    orca_plater *plater = nullptr;
    check(orca_plater_new(&plater));
    std::unique_ptr<orca_plater, decltype(&orca_plater_free)> owner(plater, orca_plater_free);
    orca_object_id object = 0;
    orca_revision revision = 0;
    check(orca_plater_add_shape_object(plater, ORCA_SHAPE_CUBE, 20, 100, 100, &object, &revision));
    orca_slice_report report{};
    const auto path = work / "a1.gcode";
    check(orca_plater_slice_to_gcode_with_presets(plater, p, path.c_str(), nullptr, nullptr, nullptr, &report));
    std::unique_ptr<orca_slice_report, decltype(&orca_slice_report_dispose)> cleanup(&report, orca_slice_report_dispose);
    CHECK(report.gcode_bytes > 0 && fs::file_size(path) == uint64_t(report.gcode_bytes));
    for (uint32_t i = 0; i < report.warning_count; ++i) {
        const auto &warning = report.warnings[i];
        if (warning.level != ORCA_SLICE_WARNING_CRITICAL) continue;
        CHECK(warning.source == ORCA_SLICE_SOURCE_GCODE && warning.code.data && warning.message.data);
        std::cerr << "A1 critical warning: " << warning.message.data << '\n';
        CHECK(std::string(warning.code.data) == "bed_temperature_too_high_than_filament" &&
              std::string(warning.message.data) == "1000C001");
    }
    std::ifstream input(path);
    std::set<std::string> expected{
        "M204 P12000 R5000 T9000", "M204 S9000",
        "; machine_max_acceleration_travel = 9000,9000",
        "; curr_bed_type = Textured PEI Plate", "; enable_support = 0",
        "; filament_settings_id = \"Bambu PLA Basic @BBL A1\"", "; nozzle_diameter = 0.4",
        "; print_settings_id = 0.20mm Standard @BBL A1", "; printer_settings_id = Bambu Lab A1 0.4 nozzle",
        "; sparse_infill_density = 15%", "; sparse_infill_pattern = gyroid"
    };
    size_t layers = 0;
    for (std::string line; std::getline(input, line); ) {
        if (line.rfind("; CHANGE_LAYER", 0) == 0) ++layers;
        if (line.rfind("M204 S", 0) == 0) CHECK(std::stod(line.substr(6)) <= 9000);
        expected.erase(line);
    }
    CHECK(expected.empty());
    CHECK(layers == 100);
}

int main(int argc, char **argv)
{
    if (argc != 3) return 2;
    work = argv[2];
    CHECK(fs::is_empty(work / "user/default") && !fs::exists(work / "a1.gcode"));
    check(orca_engine_set_resources_dir(argv[1]));
    int failed = 0, total = 0;
    auto run = [&](const std::string &name, auto test) {
        ++total;
        try {
            test();
        } catch (const std::exception &e) {
            ++failed;
            std::cerr << name << " failed: " << e.what() << '\n';
        }
    };
    run("Bed threshold and wait commands", thermal_thresholds);
    run("M73 enabled", [] { pauses(false); });
    run("M73 disabled", [] { pauses(true); });
    run("Fan coverage", fan_coverage);
    run("Overhang arcs", arcs);
    for (const std::string generator : {"classic", "arachne"})
        for (const std::string order : {"inner wall/outer wall", "outer wall/inner wall", "inner-outer-inner wall"})
            for (const std::string direction : {"ccw", "cw"})
                for (const std::string reverse : {"0", "1"})
                    run(generator + " " + order + " " + direction + " reverse " + reverse,
                        [&] { seams(generator, order, direction, reverse); });
    run("A1 control", a1_control);
    std::cout << total - failed << "/" << total << " output cases passed.\n";
    return failed != 0;
}
