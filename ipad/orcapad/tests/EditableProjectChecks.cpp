// SPDX-License-Identifier: AGPL-3.0-only
// Round-trip a multi-plate project through fresh OrcaPad bridge sessions.
#include "orca_bridge.h"
#include "nlohmann/json.hpp"
#include <iostream>
#include <algorithm>
#include <array>
#include <cmath>
#include <vector>
#include <filesystem>
#include <memory>
#include <stdexcept>
#include <string>

static void check(orca_result result)
{
    const auto code = result.code;
    const std::string message(result.diagnostic.data ? result.diagnostic.data : "");
    orca_result_dispose(&result);
    if (code != ORCA_STATUS_OK) throw std::runtime_error("Bridge error " + message);
}

using Json = nlohmann::json;

static void require(bool valid, const char *reason)
{
    if (!valid) throw std::runtime_error(reason);
}

struct Scene : orca_scene_snapshot {
    explicit Scene(orca_plater *p) : orca_scene_snapshot{} { check(orca_plater_snapshot(p, this)); }
    ~Scene() { orca_scene_snapshot_dispose(this); }
    Scene(const Scene &) = delete;
};

static Json read(orca_owned_string &dump)
{
    auto result = Json::parse(dump.data);
    orca_owned_string_dispose(&dump);
    return result;
}

static constexpr double heights[] = {0, 0.2, 8, 0.12, 20, 0.24};

static void seed(orca_plater *p, orca_presets *bundle)
{
    check(orca_presets_select(bundle, "Bambu Lab A1 0.4 nozzle", "Bambu PLA Basic @BBL A1",
                              "0.20mm Standard @BBL A1"));
    check(orca_presets_set_value(bundle, 2, "sparse_infill_density", "19%"));
    check(orca_presets_set_filament_count(bundle, 2, "#123456"));
    orca_revision rev{};
    orca_plate_id second{};
    check(orca_plater_plate_add(p, &second, &rev));
    check(orca_plater_plate_rename(p, second, "Paint & overrides", &rev));
    orca_plate_settings settings{};
    check(orca_plater_plate_settings(p, second, &settings));
    settings.print_sequence = 1;
    settings.bed_type = 4;
    check(orca_plater_plate_set_settings(p, second, &settings, &rev));
    orca_object_id control{}, cube{};
    check(orca_plater_add_shape_object(p, ORCA_SHAPE_CUBE, 10, 70, 80, &control, &rev));
    const double x = Scene(p).plates[1].origin[0] + 120;
    check(orca_plater_add_shape_object(p, ORCA_SHAPE_CUBE, 20, x, 100, &cube, &rev));
    check(orca_plater_object_rename(p, cube, "Painted cube", &rev));
    Scene initial(p);
    auto instance = initial.objects[1].instances[0].id;
    auto part = initial.objects[1].volumes[0].id;
    orca_volume_id slab{};
    check(orca_plater_volume_add_shape(p, cube, instance, ORCA_VOLUME_MODIFIER,
                                       ORCA_SHAPE_SLAB, 10, &slab, &rev));
    check(orca_plater_settings_set(p, cube, 0, "wall_loops", "7", &rev));
    check(orca_plater_settings_set(p, cube, slab, "sparse_infill_density", "63%", &rev));
    check(orca_plater_object_set_height_profile(p, cube, heights, std::size(heights), &rev));
    for (uint8_t layer = 0; layer <= ORCA_PAINT_FUZZY; ++layer)
        check(orca_plater_volume_paint_sphere(p, cube, part, layer, x + layer, 100, 20,
                                              0, 0, -1, 3, layer == ORCA_PAINT_MMU ? 2 : 1, &rev));
    check(orca_plater_plate_lock(p, second, 1, &rev));
}

static Json inspect(orca_plater *p, orca_presets *bundle, const char *density)
{
    Scene scene(p);
    require(scene.plate_count == 2 && scene.object_count == 2, "Missing plate or object");
    require(scene.plates[1].locked && std::string(scene.plates[1].name.data) == "Paint & overrides",
            "Plate name or lock changed");
    orca_plate_settings settings{};
    check(orca_plater_plate_settings(p, scene.plates[1].id, &settings));
    require(settings.print_sequence == 1 && settings.bed_type == 4, "Plate settings lost");
    orca_owned_string dump{};
    check(orca_presets_config_dump(bundle, 2, 1, &dump));
    require(read(dump).at("sparse_infill_density") == "19%", "Process override lost");
    orca_filament_slots slots{};
    check(orca_presets_filament_slots(bundle, &slots));
    require(slots.count == 2 && std::string(slots.colours[1].data) == "#123456" &&
            std::string(slots.preset_names[0].data) == "Bambu PLA Basic @BBL A1" &&
            std::string(slots.preset_names[1].data) == "Bambu PLA Basic @BBL A1", "Filament slots changed");
    orca_filament_slots_dispose(&slots);
    const auto &control = scene.objects[0];
    const auto &cube = scene.objects[1];
    require(control.volume_count == 1 && control.instance_count == 1 && control.instances[0].plate == 0 &&
            cube.instance_count == 1 && cube.instances[0].plate == 1, "Plate assignment changed");
    require(std::string(cube.name.data) == "Painted cube" && cube.volume_count == 2 &&
            cube.volumes[0].type == ORCA_VOLUME_PART && cube.volumes[1].type == ORCA_VOLUME_MODIFIER,
            "Modifier lost or reassigned");
    check(orca_plater_settings_dump(p, cube.id, 0, &dump));
    require(read(dump).at("wall_loops") == "7", "Object override lost");
    check(orca_plater_settings_dump(p, cube.id, cube.volumes[1].id, &dump));
    require(read(dump).at("sparse_infill_density") == density, "Modifier override lost");
    double *pairs{};
    uint32_t count{};
    check(orca_plater_object_height_profile(p, cube.id, &pairs, &count));
    require(count == std::size(heights) && std::equal(pairs, pairs + count, heights,
            [](double a, double b) { return std::abs(a - b) < 1e-6; }), "Height profile changed");
    orca_height_profile_dispose(pairs);
    Json result;
    for (int kind : {0, 2}) {
        check(orca_presets_current(bundle, kind, &dump));
        result["presets"].push_back(std::string(dump.data));
        orca_owned_string_dispose(&dump);
    }
    // Object IDs and model-part paths can change in a desktop split-model archive.
    // Compare placement, dimensions and painted world triangles to 0.001 mm.
    for (const auto *object : {&control, &cube}) {
        const auto &instance = object->instances[0];
        require(instance.printable && !instance.mirrored, "Printable state or orientation changed");
        for (double value : instance.matrix)
            result["transforms"].push_back(std::lround(1000 * value));
        for (int i = 0; i < object->volume_count; ++i) {
            const auto &volume = object->volumes[i];
            for (int axis = 0; axis < 3; ++axis) {
                result["bounds"].push_back(std::lround(1000 * volume.bbox_min[axis]));
                result["bounds"].push_back(std::lround(1000 * volume.bbox_max[axis]));
            }
        }
    }
    for (uint8_t layer = 0; layer <= ORCA_PAINT_FUZZY; ++layer) {
        orca_paint_mesh mesh{};
        check(orca_plater_volume_paint(p, cube.id, cube.volumes[0].id, layer, &mesh));
        require(mesh.count > 0, "Paint lost");
        std::vector<std::array<long, 10>> triangles;
        for (uint32_t i = 0; i < mesh.count; ++i) {
            const auto &triangle = mesh.triangles[i];
            std::array<long, 10> row{triangle.state};
            for (int j = 0; j < 9; ++j) row[j + 1] = std::lround(1000 * triangle.positions[j]);
            triangles.push_back(row);
        }
        orca_paint_mesh_dispose(&mesh);
        std::sort(triangles.begin(), triangles.end());
        result["paint"].push_back(triangles);
    }
    return result;
}

int main(int argc, char **argv)
try {
    require(argc >= 3 && argc <= 5, "Expected Resources, disposable preset directory and optional desktop files");
    check(orca_engine_set_resources_dir(argv[1]));
    std::filesystem::path path;
    Json expected;
    for (int pass = 0; pass <= 2; ++pass) {
        orca_plater *p{};
        check(orca_plater_new(&p));
        std::unique_ptr<orca_plater, decltype(&orca_plater_free)> holder(p, orca_plater_free);
        orca_presets *bundle{};
        check(orca_presets_new(argv[2], &bundle));
        std::unique_ptr<orca_presets, decltype(&orca_presets_free)> presets(bundle, orca_presets_free);
        orca_scene_snapshot bed{};
        check(orca_plater_set_bed(p, 0, 0, 256, 256, 256, &bed));
        orca_scene_snapshot_dispose(&bed);
        if (!pass) {
            seed(p, bundle);
            expected = inspect(p, bundle, "63%");
        } else {
            // Optional desktop re-exports of the original project and its edited recovery.
            if (argc > 2 + pass) path = argv[2 + pass];
            orca_project_info info{};
            check(orca_project_open(p, bundle, path.c_str(), &info));
            require(info.config_applied && info.plate_count == 2 && info.object_count == 2,
                    "Project opened without settings or geometry");
            const auto actual = inspect(p, bundle, pass == 1 ? "63%" : "42%");
            require(actual.at("presets") == expected.at("presets"), "Printer or process changed");
            require(actual.at("transforms") == expected.at("transforms"), "Placement changed");
            require(actual.at("bounds") == expected.at("bounds"), "Volume bounds changed");
            require(actual.at("paint") == expected.at("paint"), "Painted facets changed");
            if (pass == 1) {
                Scene opened(p);
                const auto &cube = opened.objects[1];
                orca_revision revision{};
                check(orca_plater_settings_set(p, cube.id, cube.volumes[1].id,
                                                "sparse_infill_density", "42%", &revision));
                check(orca_plater_undo(p, &revision));
                require(inspect(p, bundle, "63%") == expected, "Undo changed the project");
                check(orca_plater_redo(p, &revision));
                const auto missing = path.parent_path() / "missing.3mf";
                auto failure = orca_project_open(p, bundle, missing.c_str(), &info);
                const auto code = failure.code;
                orca_result_dispose(&failure);
                require(code == ORCA_STATUS_IO_FAILURE && inspect(p, bundle, "42%") == expected,
                        "Failed open damaged the edited project");
            }
        }
        if (pass == 2) break;
        path = std::filesystem::path(argv[2]) / (pass ? "recovery.3mf" : "project.3mf");
        require(!std::filesystem::exists(path), "Refusing to overwrite an existing project");
        std::vector<uint8_t> image(64 * 64 * 4, 192);
        check(orca_project_save(p, bundle, path.c_str(), pass ? 0 : 64, pass ? nullptr : image.data()));
    }
    std::cout << "Editable project and recovery round trips passed\n";
} catch (const std::exception &error) {
    std::cerr << "Project check failed " << error.what() << '\n';
    return 1;
}
