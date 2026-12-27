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
        const auto read_profile = [&]() {
            double *pairs = nullptr;
            uint32_t count = 0;
            check(orca_plater_object_height_profile(plater, object, &pairs, &count));
            std::unique_ptr<double, decltype(&orca_height_profile_dispose)> profile(pairs, orca_height_profile_dispose);
            if (count == 0) return std::vector<double>{};
            require(count >= 4 && count % 2 == 0 && pairs, "invalid profile");
            return std::vector<double>(pairs, pairs + count);
        };
        const double flat[] = {0, 0.2, 20, 0.2};
        check(orca_plater_object_set_height_profile(plater, object, flat, 4, &revision));
        const auto before = read_profile();
        require(before == std::vector<double>(flat, flat + 4), "initial profile");
        check(orca_plater_object_set_height_profile(plater, object, nullptr, 0, &revision));
        require(read_profile().empty(), "profile reset");
        check(orca_plater_undo(plater, &revision));
        require(read_profile() == before, "reset undo");
        check(orca_plater_object_height_profile_adjust(plater, bundle, object, 10, 0.005, 2, 0, &revision));
        const auto adjusted = read_profile();
        bool changed = false;
        for (size_t i = 0; i < adjusted.size(); i += 2) {
            const double z = adjusted[i], height = adjusted[i + 1];
            require(std::isfinite(z) && std::isfinite(height) && height > 0, "invalid height");
            if (z < 9 || z > 11)
                require(std::abs(height - 0.2) < 1e-6, "adjustment outside the requested band");
            if (std::abs(z - 10) < 0.11 && height > 0.2) changed = true;
        }
        require(changed, "no adjustment near half height");
        check(orca_plater_undo(plater, &revision));
        require(read_profile() == before, "profile undo");
        check(orca_plater_redo(plater, &revision));
        require(read_profile() == adjusted, "profile redo");
        check(orca_plater_undo(plater, &revision));
        check(orca_plater_undo(plater, &revision));

        require(read_profile().empty(), "initial profile undo");
        const auto snapshot = [&]() {
            orca_scene_snapshot scene{};
            check(orca_plater_snapshot(plater, &scene));
            require(scene.object_count == 1 && scene.objects[0].instance_count == 1, "cube missing");
            const auto instance = scene.objects[0].instances[0];
            orca_scene_snapshot_dispose(&scene);
            return instance;
        };
        const auto initial = snapshot();
        auto moved = initial.transform;
        moved.offset_x += 12.5;
        moved.offset_y -= 2.25;
        check(orca_plater_instance_set(plater, object, initial.id, &moved, "Move", &revision));
        const auto position = snapshot().transform;
        require(position.offset_x == moved.offset_x && position.offset_y == moved.offset_y, "XY offset");
        check(orca_plater_undo(plater, &revision));
        const auto restored = snapshot().transform;
        require(restored.offset_x == initial.transform.offset_x && restored.offset_y == initial.transform.offset_y,
                "move undo");
        auto scaled = restored;
        scaled.scale_x *= 1.25;
        scaled.scale_y *= 1.25;
        scaled.scale_z *= 1.25;
        check(orca_plater_instance_set(plater, object, initial.id, &scaled, "Scale", &revision));
        const auto resized = snapshot().transform;
        require(resized.scale_x == 1.25 && resized.scale_y == 1.25 && resized.scale_z == 1.25, "uniform scale");
        check(orca_plater_undo(plater, &revision));
        require(snapshot().transform.scale_z == restored.scale_z, "scale undo");
        std::cout << "Height band, profile undo/redo, XY offsets, uniform scaling and undo passed.\n";
    } catch (const std::exception &error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
