// SPDX-License-Identifier: AGPL-3.0-only
// Exercise the shared assignment used by scene snapshots and plate slicing.
#include "orca_bridge.h"
#include <iostream>
#include <memory>
#include <stdexcept>
#include <string>

static void check(orca_result result)
{
    const auto code = result.code;
    const std::string message(result.diagnostic.data ? result.diagnostic.data : "");
    orca_result_dispose(&result);
    if (code != ORCA_STATUS_OK) throw std::runtime_error(message);
}

int main()
try {
    orca_plater *raw = nullptr;
    check(orca_plater_new(&raw));
    std::unique_ptr<orca_plater, decltype(&orca_plater_free)> holder(raw, orca_plater_free);
    orca_scene_snapshot scene{};
    // IdeaFormer IR3 V2 bed, two rows and two columns.
    check(orca_plater_set_bed(raw, 0, 0, 250, 2000, 250, &scene));
    const auto first = scene.plates[0].id;
    orca_scene_snapshot_dispose(&scene);
    orca_revision revision = 0;
    orca_plate_id fourth = 0;
    for (int i = 0; i < 3; ++i)
        check(orca_plater_plate_add(raw, &fourth, &revision));
    check(orca_plater_plate_select(raw, fourth, &scene));
    const double x = scene.plates[3].origin[0] + 125.;
    const double y = scene.plates[3].origin[1] + 1600.;
    orca_scene_snapshot_dispose(&scene);
    orca_object_id object = 0;
    check(orca_plater_add_shape_object(raw, ORCA_SHAPE_CUBE, 20, x, y, &object, &revision));
    auto expect = [&](int expected) {
        check(orca_plater_snapshot(raw, &scene));
        if (scene.object_count != 1 || scene.objects[0].instance_count != 1)
            throw std::runtime_error("Expected one instance");
        const auto instance = scene.objects[0].instances[0];
        orca_scene_snapshot_dispose(&scene);
        if (instance.plate != expected)
            throw std::runtime_error("Expected plate index " + std::to_string(expected) +
                                     ", got " + std::to_string(instance.plate));
        return instance;
    };
    auto seed = expect(3);
    auto move = [&](double cx, double cy, double width, double length) {
        auto transform = seed.transform;
        transform.offset_x += cx - x;
        transform.offset_y += cy - y;
        transform.scale_x = width / 20.;
        transform.scale_y = length / 20.;
        check(orca_plater_instance_set(raw, object, seed.id, &transform, "Resize strip", &revision));
    };
    move(x, y, 20, 3000); // 100 mm from the start, reaching into the row above.
    expect(3);
    check(orca_plater_plate_select(raw, first, &scene));
    orca_scene_snapshot_dispose(&scene);
    expect(3);
    check(orca_plater_plate_lock(raw, fourth, 1, &revision));
    move(125, 1000, 20, 20);
    expect(3);
    check(orca_plater_plate_lock(raw, fourth, 0, &revision));
    expect(0);
    move(x, y, 450, 20); // Cross the column gap in X.
    expect(3);
    move(-100, y, 20, 20);
    expect(-1);
    move(-5, y, 20, 20); // A single partial intersection still counts.
    expect(2);
    move(310, 1000, 180, 20); // Ordinary models preserve the existing first intersection.
    expect(0);
    move(275, 1000, 400, 20); // Center in the gap retains the first overlap.
    expect(0);
    std::cout << "Plate row, column, lock, selection, gap and off-bed checks passed\n";
    return 0;
} catch (const std::exception &error) {
    std::cerr << error.what() << '\n';
    return 1;
}
