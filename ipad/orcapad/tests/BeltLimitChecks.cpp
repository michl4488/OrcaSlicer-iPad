// SPDX-License-Identifier: AGPL-3.0-only
// Based on OrcaSlicer tests/fff_print/test_print.cpp, #17435 by HanifKoh.
#include "libslic3r/GCode/GCodeProcessor.hpp"
#include "libslic3r/Print.hpp"
#include "libslic3r/BeltTransform.hpp"
#include "libslic3r/TriangleMesh.hpp"
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <string>

using namespace Slic3r;
namespace fs = std::filesystem;
#define CHECK(expr) do { if (!(expr)) throw std::runtime_error(#expr); } while (false)

static DynamicPrintConfig belt_test_config()
{
    DynamicPrintConfig config = DynamicPrintConfig::full_print_config();
    config.set_deserialize_strict({
        { "belt_printer",               1 },
        { "belt_slice_rotation",        "x" },
        { "belt_slice_rotation_angle",  45 },
        { "gcode_remap_x",              "rev_x" },
        { "gcode_remap_y",              "pos_z" },
        { "gcode_remap_z",              "pos_y" },
        { "layer_height",               0.2 },
        { "initial_layer_print_height", 0.2 },
        { "skirt_loops",                0 },
        { "z_hop",                      0 },
        { "machine_start_gcode",        "T[initial_tool]\n" },
        { "layer_change_gcode",         "G92 E0\n" },
    });
    return config;
}

static void check_edges()
{
    struct EdgeCase {
        bool belt, infinite;
        const char *axis;
        double angle;
        bool open;
        int direction;
        bool maximum;
    };
    const EdgeCase cases[] = {
        { true, true, "x", 45., true, 1, true },
        { true, true, "x", -45., true, 1, false },
        { true, true, "y", 45., true, 0, false },
        { true, true, "y", -45., true, 0, true },
        { true, false, "x", 45., false, 0, false },
        { false, true, "x", 45., false, 0, false },
        { true, true, "z", 45., true, 1, true },
        { true, true, "x", 0., true, 1, true },
        { true, true, "y", 0., true, 0, true },
        { true, true, "none", 45., true, 1, true },
    };
    for (const auto &test : cases) {
        auto config = belt_test_config();
        config.set_deserialize_strict({
            {"belt_printer", test.belt}, {"belt_printer_infinite_y", test.infinite},
            {"belt_slice_rotation", test.axis}, {"belt_slice_rotation_angle", test.angle}
        });
        auto edge = BeltTransformPipeline::infinite_axis_edge(config);
        CHECK(edge.has_value() == test.open);
        if (edge) {
            CHECK(edge->axis == test.direction);
            CHECK(edge->at_max == test.maximum);
        }
    }
}

struct Case {
    const char *axis;
    double angle;
    const char *remap;
    bool infinite;
    double start;
    bool outside;
    float across = 40.f;
};

static void boundary(const Case &test, const fs::path &file)
{
    auto config = belt_test_config();
    config.set_deserialize_strict({
        {"printable_area", "0x0,100x0,100x100,0x100"},
        {"belt_printer_infinite_y", test.infinite},
        {"belt_slice_rotation", test.axis}, {"belt_slice_rotation_angle", test.angle},
        {"gcode_remap_x", test.remap}, {"gcode_remap_y", "pos_y"}, {"gcode_remap_z", "pos_z"}
    });
    const bool along_x = std::string(test.axis) == "y";
    auto part = along_x ? make_cube(150., 20., 2.) : make_cube(20., 150., 2.);
    part.translate(along_x ? float(test.start) : test.across, along_x ? test.across : float(test.start), 0.f);
    Model model;
    Print print;
    auto *object = model.add_object();
    object->name = "strip.stl";
    object->add_volume(part);
    object->add_instance();
    object->ensure_on_bed();
    print.auto_assign_extruders(object);
    print.apply(model, config);
    print.validate();
    print.set_status_silent();
    print.process();
    GCodeProcessorResult result;
    CHECK(!fs::exists(file));
    print.export_gcode(file.string(), &result);
    CHECK(result.moves.size() > 100);
    CHECK(((result.gcode_check_result.error_code & (1 << 2)) != 0) == test.outside);
}

int main(int argc, char **argv)
{
    if (argc != 2 || !fs::is_empty(argv[1])) return 2;
    check_edges();
    const Case cases[] = {
        { "x", 45., "pos_x", true, 10., false },
        { "x", 45., "pos_x", false, 10., true },
        { "x", 45., "pos_x", true, -20., true },
        // A reversed belt carries the part toward -Y.
        { "x", -45., "pos_x", true, -60., false },
        { "x", -45., "pos_x", true, 10., true },
        // A belt along X carries the part toward -X, which a reversed G-code X axis turns into +X.
        { "y", 45., "pos_x", true, -60., false },
        { "y", 45., "pos_x", true, 10., true },
        { "y", 45., "rev_x", true, -60., false },
        { "y", 45., "rev_x", true, 10., true },
        { "x", 45., "pos_x", true, 10., true, -10.f },
        { "x", 45., "pos_x", true, 10., true, 90.f },
        { "y", 45., "pos_x", true, -60., true, 90.f },
    };
    int total = 0, failed = 0;
    for (const auto &test : cases) {
        ++total;
        try {
            boundary(test, fs::path(argv[1]) / (std::to_string(total) + ".gcode"));
        } catch (const std::exception &error) {
            ++failed;
            std::cerr << "Case " << total << " failed: " << error.what() << '\n';
        }
    }
    std::cout << total - failed << "/" << total << " belt export boundaries passed\n";
    return failed != 0;
}
