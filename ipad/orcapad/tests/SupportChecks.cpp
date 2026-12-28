// SPDX-License-Identifier: AGPL-3.0-only
// Adapted from OrcaSlicer tests/fff_print/test_print.cpp, #18618 by valerii-bokhan.
#include "orca_bridge.h"
#include "libslic3r/Layer.hpp"
#include "libslic3r/Print.hpp"
#include "libslic3r/TriangleMesh.hpp"
#include <algorithm>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <memory>
#include <sstream>
#include <stdexcept>
#include <string>
#include <utility>
#include <vector>

using namespace Slic3r;
namespace fs = std::filesystem;
#define CHECK(expr) do { if (!(expr)) throw std::runtime_error(#expr); } while (false)

static void init_print(const TriangleMesh &mesh, Print &print, Model &model, const DynamicPrintConfig &config)
{
    auto *object = model.add_object();
    object->name = "supports.stl";
    object->add_volume(mesh);
    object->add_instance();
    object->ensure_on_bed();
    print.auto_assign_extruders(object);
    print.apply(model, config);
    print.validate();
    print.set_status_silent();
}

// A deck and a narrow beam across the 8 mm between two pillars. The deck also overhangs by 8 mm behind the second one.
TriangleMesh bridge_on_pillars()
{
    TriangleMesh mesh = make_cube(10., 24., 5.);
    const auto   add  = [&mesh](TriangleMesh part, const Vec3f &at) {
        part.translate(at);
        mesh.merge(part);
    };
    add(make_cube(10., 24., 5.), Vec3f(18.f, 0.f, 0.f));
    add(make_cube(36., 18., 2.), Vec3f(0.f, 0.f, 5.f));
    add(make_cube(28., 2., 2.), Vec3f(0.f, 22.f, 5.f));
    // On the bed, which clips the tree supports.
    mesh.translate(Vec3f(80.f, 80.f, 0.f));
    return mesh;
}

// The support toolpaths of every layer of a PrintObject, in its own coordinates.
std::string support_extrusions(const PrintObject &object)
{
    std::ostringstream out;
    for (const SupportLayer *layer : object.support_layers()) {
        out << "layer " << layer->print_z << '\n';
        for (const Slic3r::Polyline &line : layer->support_fills.as_polylines()) {
            for (const Point &point : line.points)
                out << point.x() << ',' << point.y() << ' ';
            out << '\n';
        }
    }
    return out.str();
}

struct WallChange
{
    // The settings that make the supports read the walls, then one that changes the walls.
    std::vector<std::pair<std::string, std::string>> supports;
    std::string key, before, after;
};

static void wall_change(const WallChange &change)
{
    DynamicPrintConfig config = DynamicPrintConfig::full_print_config();
    config.set_deserialize_strict({ { "enable_support", 1 },
                                    { "layer_height", 0.2 },
                                    { "initial_layer_print_height", 0.2 },
                                    { "gcode_comments", 1 },
                                    { change.key, change.before } });
    for (const auto &[key, value] : change.supports) {
        config.set_deserialize_strict(key, value);
    }
    Print print;
    Model model;
    init_print(bridge_on_pillars(), print, model, config);
    print.process();
    const std::string first = support_extrusions(*print.objects().front());

    config.set_deserialize_strict(change.key, change.after);
    print.apply(model, config);
    print.process();
    const std::string again = support_extrusions(*print.objects().front());

    Print fresh;
    Model fresh_model;
    init_print(bridge_on_pillars(), fresh, fresh_model, config);
    fresh.process();
    const std::string expected = support_extrusions(*fresh.objects().front());

    // Otherwise the setting does not reach the supports, and the second check proves nothing.
    CHECK((expected != first));
    CHECK((again == expected));
}

static void dependency(bool enable_support, const std::string &support_type, const std::string &support_style,
                       int max_bridge_length, bool bridge_no_support, bool thick_bridges, bool regenerated)
{
    DynamicPrintConfig config = DynamicPrintConfig::full_print_config();
    config.set_deserialize_strict({ { "enable_support", enable_support },
                                    { "support_type", support_type },
                                    { "support_style", support_style },
                                    { "max_bridge_length", max_bridge_length },
                                    { "bridge_no_support", bridge_no_support },
                                    { "thick_bridges", thick_bridges },
                                    { "wall_loops", 2 },
                                    { "gcode_comments", 1 } });
    Print print;
    Model model;
    init_print(make_cube(2., 2., 2.), print, model, config);
    print.process();
    CHECK(print.objects().front()->is_step_done(posPerimeters));
    CHECK(print.objects().front()->is_step_done(posSupportMaterial));

    config.set_deserialize_strict("wall_loops", "3");
    print.apply(model, config);
    CHECK(!print.objects().front()->is_step_done(posPerimeters));
    CHECK(print.objects().front()->is_step_done(posSupportMaterial) == ! regenerated);
}

static void lift(bool enable_support)
{
    DynamicPrintConfig config = DynamicPrintConfig::full_print_config();
    config.set_deserialize_strict({ { "enable_support", enable_support },
                                    { "support_type", "tree(auto)" },
                                    { "layer_height", 0.2 },
                                    { "initial_layer_print_height", 0.2 },
                                    { "outer_wall_speed", 60 },
                                    { "gcode_comments", 1 } });
    Print print;
    Model model;
    init_print(bridge_on_pillars(), print, model, config);
    const auto overhangs = [&print]() {
        std::vector<ExPolygons> out;
        for (const Layer *layer : print.objects().front()->layers())
            out.push_back(layer->loverhangs);
        return out;
    };
    print.process();
    const std::vector<ExPolygons> first = overhangs();
    CHECK(std::any_of(first.begin(), first.end(), [](const ExPolygons &layer) { return ! layer.empty(); }));

    // The brim depends on this speed, and the supports are generated again with the brim.
    config.set_deserialize_strict("outer_wall_speed", "40");
    print.apply(model, config);
    CHECK(!print.objects().front()->is_step_done(posSupportMaterial));
    print.process();
    CHECK((overhangs() == first));
}

static void enforced(const std::string &support_style)
{
    DynamicPrintConfig config = DynamicPrintConfig::full_print_config();
    config.set_deserialize_strict({ { "enable_support", 0 },
                                    { "enforce_support_layers", 2 },
                                    { "support_type", "tree(auto)" },
                                    { "support_style", support_style },
                                    { "layer_height", 0.2 },
                                    { "initial_layer_print_height", 0.2 },
                                    { "outer_wall_speed", 60 },
                                    { "gcode_comments", 1 } });
    Print print;
    Model model;
    init_print(bridge_on_pillars(), print, model, config);
    print.process();
    const std::string first  = support_extrusions(*print.objects().front());
    const auto       &layers = print.objects().front()->layers();
    CHECK(std::any_of(layers.begin(), layers.end(), [](const Layer *layer) { return ! layer->loverhangs.empty(); }));

    config.set_deserialize_strict("outer_wall_speed", "40");
    print.apply(model, config);
    CHECK(!print.objects().front()->is_step_done(posSupportMaterial));
    print.process();
    CHECK((support_extrusions(*print.objects().front()) == first));
}

static void check(orca_result result)
{
    const auto status = result.code;
    const std::string message(result.diagnostic.data ? result.diagnostic.data : "");
    orca_result_dispose(&result);
    if (status != ORCA_STATUS_OK) throw std::runtime_error(message);
}

// Exercise the app path with an ordinary file occupying the desktop log directory.
static void bridge_control(const char *resources, const fs::path &root)
{
    CHECK(fs::is_empty(root / "user/default") && !fs::exists(root / "log"));
    std::ofstream(root / "log") << "sentinel";
    check(orca_engine_set_resources_dir(resources));
    orca_presets *bundle = nullptr;
    check(orca_presets_new(root.c_str(), &bundle));
    std::unique_ptr<orca_presets, decltype(&orca_presets_free)> presets(bundle, orca_presets_free);
    check(orca_presets_select(bundle, "Bambu Lab A1 0.4 nozzle", "Bambu PLA Basic @BBL A1", "0.20mm Standard @BBL A1"));
    const auto file = root / "pillars.stl";
    CHECK(its_write_stl_binary(file.c_str(), "pillars", bridge_on_pillars().its));
    auto load = [&] {
        orca_plater *raw = nullptr;
        check(orca_plater_new(&raw));
        std::unique_ptr<orca_plater, decltype(&orca_plater_free)> holder(raw, orca_plater_free);
        orca_object_id object = 0;
        orca_revision revision = 0;
        uint32_t count = 0;
        check(orca_plater_import_model(raw, file.c_str(), 128, 128, &object, &count, &revision));
        CHECK(count == 1);
        return holder;
    };
    auto slice = [&](orca_plater *plater, const char *name) {
        const auto path = root / name;
        orca_slice_report report{};
        check(orca_plater_slice_to_gcode_with_presets(plater, bundle, path.c_str(), nullptr, nullptr, nullptr, &report));
        std::unique_ptr<orca_slice_report, decltype(&orca_slice_report_dispose)> cleanup(&report, orca_slice_report_dispose);
        for (uint32_t i = 0; i < report.warning_count; ++i) {
            const auto &warning = report.warnings[i];
            if (warning.level != ORCA_SLICE_WARNING_CRITICAL) continue;
            CHECK(warning.message.data && warning.code.data);
            std::cerr << name << " critical warning: " << warning.message.data << '\n';
            CHECK(warning.source == ORCA_SLICE_SOURCE_GCODE && std::string(warning.message.data) == "1000C001" &&
                  std::string(warning.code.data) == "bed_temperature_too_high_than_filament");
        }
        std::ifstream input(path);
        bool in_support = false;
        std::ostringstream paths;
        for (std::string line; std::getline(input, line); ) {
            if (line.rfind("; CHANGE_LAYER", 0) == 0) in_support = false;
            if (line.rfind("; FEATURE: ", 0) == 0) in_support = line.rfind("; FEATURE: Support", 0) == 0;
            if (in_support && line.rfind("G1 ", 0) == 0 && line.find(" E") != std::string::npos)
                paths << line << '\n';
        }
        CHECK(input.eof() && !paths.str().empty());
        return paths.str();
    };
    auto plater = load();
    check(orca_presets_set_value(bundle, 2, "enable_support", "1"));
    check(orca_presets_set_value(bundle, 2, "support_type", "tree(auto)"));
    check(orca_presets_set_value(bundle, 2, "max_bridge_length", "10"));
    check(orca_presets_set_value(bundle, 2, "wall_loops", "2"));
    const auto first = slice(plater.get(), "before.gcode");
    check(orca_presets_set_value(bundle, 2, "wall_loops", "4"));
    const auto edited = slice(plater.get(), "edited.gcode");
    CHECK(edited == slice(load().get(), "fresh.gcode"));
    CHECK(first != edited);
    std::string value;
    std::ifstream(root / "log") >> value;
    CHECK(value == "sentinel");
}

int main(int argc, char **argv)
{
    if (argc != 3) return 2;
    int total = 0, failed = 0;
    auto run = [&](const std::string &name, auto test) {
        ++total;
        try {
            test();
        } catch (const std::exception &error) {
            ++failed;
            std::cerr << name << " failed: " << error.what() << '\n';
        }
    };
    run("Bridge and log path", [&] { bridge_control(argv[1], argv[2]); });
    const WallChange changes[] = {
        { { { "support_type", "tree(auto)" }, { "max_bridge_length", "10" } }, "wall_loops", "2", "4" },
        { { { "support_type", "tree(auto)" }, { "max_bridge_length", "10" } }, "bridge_line_width", "100%", "70%" },
        { { { "support_type", "tree(auto)" }, { "support_style", "tree_hybrid" }, { "max_bridge_length", "10" } },
          "bridge_line_width", "100%", "70%" },
        { { { "support_type", "normal(auto)" }, { "bridge_no_support", "1" } }, "wall_loops", "2", "4" },
        { { { "support_type", "normal(auto)" }, { "thick_bridges", "1" } }, "detect_overhang_wall", "1", "0" },
    };
    for (const auto &change : changes)
        run(change.supports.front().second + " " + change.key, [&] { wall_change(change); });
    struct Case {
        bool enabled;
        const char *type, *style;
        int maximum;
        bool skip, thick, regenerate;
    };
    const Case cases[] = {
        { true, "normal(auto)", "default", 10, false, false, false },
        { true, "normal(auto)", "default", 10, true, false, true },
        { true, "normal(auto)", "default", 10, false, true, true },
        { true, "tree(auto)", "default", 10, false, false, true },
        { true, "tree(auto)", "default", 0, false, false, false },
        { true, "tree(auto)", "tree_hybrid", 0, false, true, true },
        { false, "tree(auto)", "default", 10, true, true, false },
    };
    for (const auto &c : cases)
        run(std::string("Dependency ") + c.type, [&] {
            dependency(c.enabled, c.type, c.style, c.maximum, c.skip, c.thick, c.regenerate);
        });
    run("Lift with supports", [] { lift(true); });
    run("Lift without supports", [] { lift(false); });
    run("Enforced tree", [] { enforced("default"); });
    run("Enforced hybrid", [] { enforced("tree_hybrid"); });
    std::cout << total - failed << "/" << total << " support and startup cases passed.\n";
    return failed != 0;
}
