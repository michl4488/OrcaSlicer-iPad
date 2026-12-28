// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca. Adapted from OrcaSlicer regressions #17936 and #18279.
// Use only disposable host data and the offline Bridge. Never send output to a printer.
#include "orca_bridge.h"
#include "libslic3r/Print.hpp"
#include "libslic3r/Layer.hpp"
#include <nlohmann/json.hpp>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <map>
#include <memory>
#include <sstream>
#include <stdexcept>
#include <string>
namespace fs = std::filesystem;
using Json = nlohmann::json;
static void require(bool ok, const std::string &error)
{
    if (!ok) throw std::runtime_error(error);
}
static void check(orca_result result)
{
    const auto code = result.code;
    const std::string message(result.diagnostic.data ? result.diagnostic.data : "");
    orca_result_dispose(&result);
    require(code == ORCA_STATUS_OK, message);
}
static std::string bytes(const fs::path &file)
{
    std::ifstream in(file, std::ios::binary);
    return std::string(std::istreambuf_iterator<char>(in), {});
}

// #18279, thereprocase and raistlin7447. One object as in tests/fff_print/test_helpers.cpp.
static void raft_case(int raft, const std::string &limit)
{
    using namespace Slic3r;
    Model model;
    Print print;
    auto config = DynamicPrintConfig::full_print_config();
    config.set_deserialize_strict({{"layer_height", 0.25}, {"initial_layer_print_height", 0.25},
        {"raft_layers", raft}, {"nozzle_diameter", "0.4"}, {"sparse_infill_density", "15%"},
        {"infill_combination", true}, {"infill_combination_max_layer_height", limit}});
    auto *object = model.add_object();
    object->name = "raft.stl";
    object->add_volume(make_cube(20, 20, 5));
    object->add_instance();
    object->ensure_on_bed();
    print.auto_assign_extruders(object);
    print.apply(model, config);
    print.set_status_silent();
    print.process();
    require(print.objects().size() == 1, "Missing object");
    const auto &sliced = *print.objects().front();
    require(sliced.layer_count() && sliced.get_layer(0)->id() == size_t(raft), "Wrong first layer");
    size_t internal = 0;
    for (const Layer *layer : sliced.layers())
        for (const LayerRegion *region : layer->regions()) {
            require(region->fill_surfaces.filter_by_type(stInternalVoid).empty(), "Unexpected void");
            for (const Surface *surface : region->fill_surfaces.filter_by_type(stInternal)) {
                ++internal;
                require(surface->thickness_layers == 1, "Combined above the limit");
            }
        }
    require(internal > 0, "No internal surfaces checked");
    std::cout << "Raft " << raft << ", limit " << limit << ", " << sliced.layer_count() << " object layers passed\n";
}

using Bundle = std::unique_ptr<orca_presets, decltype(&orca_presets_free)>;
static Bundle open_bundle(const fs::path &root)
{
    orca_presets *p = nullptr;
    check(orca_presets_new(root.c_str(), &p));
    return Bundle(p, orca_presets_free);
}

static void preservation(const fs::path &root)
{
    const auto dir = root / "user/default/process";
    const auto good = dir / "Good.json", info = dir / "Good.info";
    const auto bad = dir / "Broken.json", sidecar = dir / "Broken.info";
    auto p = open_bundle(root);
    check(orca_presets_select(p.get(), "Bambu Lab A1 0.4 nozzle", "Bambu PLA Basic @BBL A1", "0.20mm Standard @BBL A1"));
    check(orca_presets_set_value(p.get(), 2, "sparse_infill_density", "19%"));
    check(orca_presets_save_user(p.get(), 2, "Good", 0));
    p.reset();
    std::ofstream(bad, std::ios::binary) << "{not-json";
    std::ofstream(sidecar, std::ios::binary) << "sync_info = update\n";
    std::map<fs::path, std::string> originals;
    for (const auto &file : {good, info, bad, sidecar}) {
        originals[file] = bytes(file);
        require(!originals[file].empty(), "Missing test input " + file.string());
    }
    for (int round = 0; round < 2; ++round) {
        p = open_bundle(root);
        int32_t count = 0;
        check(orca_presets_list_count(p.get(), 2, &count));
        bool found = false;
        for (int32_t i = 0; i < count; ++i) {
            orca_owned_string out{};
            check(orca_presets_list_name(p.get(), 2, i, &out));
            std::string name(out.data);
            orca_owned_string_dispose(&out);
            require(name != "Broken", "Invalid profile installed");
            found |= name == "Good";
        }
        require(found, "Valid neighbor disappeared");
        orca_owned_string name{};
        auto invalid = orca_presets_import_preset(p.get(), bad.c_str(), &name);
        orca_owned_string_dispose(&name);
        const auto code = invalid.code;
        orca_result_dispose(&invalid);
        require(code != ORCA_STATUS_OK, "Invalid profile imported");
        p.reset();
        for (const auto &pair : originals)
            require(bytes(pair.first) == pair.second, "Changed or lost " + pair.first.filename().string());
    }
    std::cout << "Valid and malformed preset pairs preserved across two restarts\n";
}

static void mini(const fs::path &root)
{
    auto p = open_bundle(root);
    check(orca_presets_select(p.get(), "Lulzbot Mini 1 0.5 nozzle", "Generic PLA @Lulzbot Mini 1",
                              "0.25mm Standard @Lulzbot Mini 1"));
    orca_owned_string out{};
    check(orca_presets_resolved_config(p.get(), &out));
    auto config = Json::parse(out.data);
    orca_owned_string_dispose(&out);
    require(config.at("use_relative_e_distances") == "1", "Unexpected resolved Mini extrusion mode");
    orca_plater *plater = nullptr;
    check(orca_plater_new(&plater));
    std::unique_ptr<orca_plater, decltype(&orca_plater_free)> owner(plater, orca_plater_free);
    orca_object_id object = 0;
    orca_revision revision = 0;
    check(orca_plater_add_shape_object(plater, ORCA_SHAPE_CUBE, 5, 70, 70, &object, &revision));
    const auto file = root / "mini.gcode";
    orca_slice_report report{};
    check(orca_plater_slice_to_gcode_with_presets(plater, p.get(), file.c_str(), nullptr, nullptr, nullptr, &report));
    orca_slice_report_dispose(&report);
    std::ifstream input(file);
    std::string line, mode;
    bool end = false, park = false, extrusion = false;
    while (std::getline(input, line)) {
        if (line.find(";End G-Code Begin") == 0) {
            end = true;
            require(mode == "M83", "Unexpected Mini end extrusion mode");
        }
        std::istringstream tokens(line.substr(0, line.find(';')));
        std::string command, arg;
        if (!(tokens >> command)) continue;
        if (command == "M82" || command == "M83") mode = command;
        if (!end) continue;
        if (line.find("G1 X5 Y5 Z158 F10000") == 0) park = true;
        if (command == "G1" || command == "G0" || command == "G92")
            while (tokens >> arg) if (arg.front() == 'E') extrusion = true;
    }
    require(end && !mode.empty(), "Missing Mini end sequence or extrusion mode");
    require(!extrusion && park, "Unsafe end move or missing park");
    std::cout << "Mini 1 end sequence passed\n";
}

int main(int argc, char **argv)
{
    try {
        if (argc != 4) return 2;
        const std::string mode = argv[1];
        check(orca_engine_set_resources_dir(argv[2]));
        const fs::path root(argv[3]);
        require(fs::is_empty(root / "user/default"), "Use an empty test folder");
        if (mode == "profiles") preservation(root);
        else if (mode == "raft") {
            raft_case(2, "50%");
            raft_case(2, "62.5%");
            raft_case(0, "50%");
        } else if (mode == "mini") mini(root);
        else return 2;
    } catch (const std::exception &e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
