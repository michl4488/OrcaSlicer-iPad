// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca. Focused offline checks using a cached OrcaPad host archive.
#include "orca_bridge.h"
#include <cmath>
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

int main(int argc, char **argv)
{
    if (argc != 3) return 2;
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
        check(orca_plater_add_shape_object(plater, ORCA_SHAPE_CUBE, 20, 100, 100, &object, &revision));
        orca_scene_snapshot scene{};
        check(orca_plater_set_bed(plater, 0, 0, 256, 256, 256, &scene));
        auto seed = scene.objects[0].instances[0];
        const auto plate = scene.plates[0].id;
        orca_scene_snapshot_dispose(&scene);
        auto transform = seed.transform;
        transform.scale_x = 1.5;
        transform.rotation_z = std::acos(-1.0) / 2;
        check(orca_plater_instance_set(plater, object, seed.id, &transform, "Rotate and scale", &revision));
        auto read = [&]() {
            check(orca_plater_snapshot(plater, &scene));
            const auto &part = scene.objects[0];
            std::vector<orca_scene_instance> result(part.instances, part.instances + part.instance_count);
            orca_scene_snapshot_dispose(&scene);
            return result;
        };
        auto reject = [&](int x, int y, double gap) {
            check(orca_plater_snapshot(plater, &scene));
            const auto before = scene.revision;
            const auto undo = scene.undo_count;
            const auto redo = scene.redo_count;
            const auto instances = scene.objects[0].instance_count;
            orca_scene_snapshot_dispose(&scene);
            auto result = ipad_orca_grid_copies(plater, bundle, object, seed.id, x, y, gap, 4, 0, &revision);
            require(result.code != ORCA_STATUS_OK && revision == 0, "Invalid grid accepted");
            orca_result_dispose(&result);
            check(orca_plater_snapshot(plater, &scene));
            require(scene.revision == before && scene.undo_count == undo && scene.redo_count == redo &&
                    scene.objects[0].instance_count == instances, "Rejected grid changed the document");
            orca_scene_snapshot_dispose(&scene);
        };
        reject(0, 2, 1);
        reject(1, 1, 1);
        reject(2, 2, NAN);
        reject(2, 2, 0);
        reject(100, 2, 1);
        reject(-10, 1, 1);
        check(orca_plater_plate_lock(plater, plate, 1, &revision));
        reject(2, 1, 1);
        check(orca_plater_plate_lock(plater, plate, 0, &revision));
        check(ipad_orca_grid_copies(plater, bundle, object, seed.id, -3, 2, 2, 4, 0, &revision));
        const auto items = read();
        require(items.size() == 6 && items[0].id == seed.id, "Grid count or template changed");
        for (size_t i = 0; i < items.size(); ++i) {
            const auto &item = items[i];
            require(item.plate == 0 && item.printable, "Plate membership");
            require(std::abs(item.transform.offset_x - (transform.offset_x - (i % 3) * 22.0)) < 1e-5 &&
                    std::abs(item.transform.offset_y - (transform.offset_y + (i / 3) * 34.0)) < 1e-5,
                    "Spacing does not use transformed bounds");
            for (int j = 0; j < 12; ++j)
                require(std::abs(item.matrix[j] - items[0].matrix[j]) < 1e-6, "Lost transform");
            for (size_t j = 0; j < i; ++j)
                require(item.id != items[j].id, "Reused instance ID");
        }
        reject(-2, 1, 2);
        check(orca_plater_undo(plater, &revision));
        require(read().size() == 1, "Grid not undone as a unit");
        reject(2, 2, -1);
        check(orca_plater_redo(plater, &revision));
        require(read()[5].id == items[5].id, "Redo lost instance");
        check(orca_plater_undo(plater, &revision));
        check(ipad_orca_grid_copies(plater, bundle, object, seed.id, 2, 2, 2, 4, 1, &revision));
        const auto centered = read();
        require(centered.size() == 4 &&
                std::abs(centered[0].transform.offset_x + centered[3].transform.offset_x - 256) < 1e-5 &&
                std::abs(centered[0].transform.offset_y + centered[3].transform.offset_y - 256) < 1e-5,
                "Grid center");
        check(orca_plater_undo(plater, &revision));
        require(read().front().transform.offset_x == transform.offset_x, "Template not restored");
        orca_object_id obstacle = 0;
        check(orca_plater_add_shape_object(plater, ORCA_SHAPE_CUBE, 10, 122, 100, &obstacle, &revision));
        reject(2, 1, 2);
        check(ipad_orca_grid_copies(plater, bundle, object, seed.id, -2, 1, 2, 4, 0, &revision));
        const auto pair = read();
        seed = pair.back();
        check(ipad_orca_grid_copies(plater, bundle, object, seed.id, 1, 2, 2, 4, 0, &revision));
        const auto extended = read();
        require(extended.size() == 3 && extended.back().transform.offset_x == seed.transform.offset_x,
                "Wrong source instance");
        std::cout << "Grid spacing, directions, centering, template, collision, bounds, lock and history passed.\n";
    } catch (const std::exception &error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
