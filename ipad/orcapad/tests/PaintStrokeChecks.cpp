// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca. Run against the staged bridge and a cached Linux host engine.
#include "orca_bridge.h"
#include <array>
#include <cstdio>
#include <cstdlib>
#include <limits>
#include <vector>

static void check(bool passed, const char *what)
{
    if (!passed) {
        std::fprintf(stderr, "Stroke check failed: %s\n", what);
        std::exit(1);
    }
}

static void expect(orca_result result, orca_status_code code = ORCA_STATUS_OK)
{
    if (result.code != code)
        std::fprintf(stderr, "Expected %d, received %d (%s)\n", code, result.code,
                     result.diagnostic.data ? result.diagnostic.data : "");
    const bool match = result.code == code;
    orca_result_dispose(&result);
    check(match, "unexpected bridge status");
}

int main()
{
    orca_plater *plater = nullptr;
    orca_object_id object = 0;
    orca_revision revision = 0;
    expect(orca_plater_new(&plater));
    expect(orca_plater_add_shape_object(plater, ORCA_SHAPE_CUBE, 20, 100, 100, &object, &revision));
    orca_scene_snapshot scene{};
    expect(orca_plater_snapshot(plater, &scene));
    const auto volume = scene.objects[0].volumes[0].id;
    const auto baseline = scene.undo_count;
    orca_scene_snapshot_dispose(&scene);
    auto history = [&](uint32_t undo, uint32_t redo) {
        orca_scene_snapshot snap{};
        expect(orca_plater_snapshot(plater, &snap));
        check(snap.undo_count == baseline + undo && snap.redo_count == redo, "history counts");
        check(snap.revision == revision && snap.object_count == 1, "revision and object");
        orca_scene_snapshot_dispose(&snap);
    };
    auto faces = [&](uint8_t layer, int state) {
        orca_paint_mesh mesh{};
        expect(orca_plater_volume_paint(plater, object, volume, layer, &mesh));
        std::vector<float> result;
        for (uint32_t i = 0; i < mesh.count; ++i) {
            const auto &face = mesh.triangles[i];
            check(face.state == state, "annotation state");
            result.insert(result.end(), face.positions, face.positions + 9);
        }
        orca_paint_mesh_dispose(&mesh);
        return result;
    };
    // Exercise the same native fill commands the Pencil panel sends on a tap.
    auto fill = [&](uint8_t layer, int state, double angle, bool propagate, double x = 95.) {
        expect(orca_plater_volume_paint_fill(plater, object, volume, layer,
                                            x, 100, 20, 0, 0, -1,
                                            angle, propagate, state, &revision));
    };
    fill(ORCA_PAINT_SUPPORT, 2, 30, false);
    const auto top = faces(ORCA_PAINT_SUPPORT, 2);
    check(top.size() == 18, "smart fill covers both top triangles");
    for (size_t i = 2; i < top.size(); i += 3)
        check(top[i] == 20, "smart fill stops at vertical sides");
    fill(ORCA_PAINT_SEAM, 1, 0, true);
    check(faces(ORCA_PAINT_SEAM, 1) == top, "bucket covers connected flat surface");
    fill(ORCA_PAINT_MMU, 3, 0, false);
    check(faces(ORCA_PAINT_MMU, 3).size() == 9, "triangle selects exactly one facet");
    fill(ORCA_PAINT_MMU, 7, 0, true, 105);
    orca_paint_mesh colors{};
    expect(orca_plater_volume_paint(plater, object, volume, ORCA_PAINT_MMU, &colors));
    check(colors.count == 2 &&
          ((colors.triangles[0].state == 3 && colors.triangles[1].state == 7) ||
           (colors.triangles[0].state == 7 && colors.triangles[1].state == 3)),
          "bucket preserves adjacent color");
    orca_paint_mesh_dispose(&colors);
    history(4, 0);
    fill(ORCA_PAINT_MMU, 0, 0, true, 105);
    check(faces(ORCA_PAINT_MMU, 3).size() == 9, "bucket eraser respects the color boundary");
    history(5, 0);
    for (int i = 0; i < 5; ++i) expect(orca_plater_undo(plater, &revision));
    history(0, 5);
    check(faces(ORCA_PAINT_SUPPORT, 2).empty() && faces(ORCA_PAINT_SEAM, 1).empty() &&
          faces(ORCA_PAINT_MMU, 3).empty(), "undo all fill tools");
    expect(orca_plater_redo(plater, &revision));
    check(faces(ORCA_PAINT_SUPPORT, 2) == top, "redo smart fill");
    expect(orca_plater_undo(plater, &revision));

    ipad_orca_paint_dab dabs[] = {{95, 98, 20, 0, 0, -1, 2}, {100, 99, 20, 0, 0, -1, 3},
                                  {105, 101, 20, 0, 0, -1, 2.5}};
    auto stroke = [&](uint8_t layer, int state) {
        expect(ipad_orca_paint_stroke(plater, object, volume, layer, state, dabs, 3, &revision));
    };
    const auto start = revision;
    stroke(ORCA_PAINT_SUPPORT, 2);
    check(revision == start + 1, "one revision for three dabs");
    history(1, 0);
    const auto painted = faces(ORCA_PAINT_SUPPORT, 2);
    check(!painted.empty() && faces(ORCA_PAINT_SEAM, 1).empty(), "support only");
    expect(orca_plater_undo(plater, &revision));
    history(0, 1);
    check(faces(ORCA_PAINT_SUPPORT, 2).empty(), "undo complete stroke");

    // A later ray miss must discard the first dab and preserve the redo branch.
    orca_revision rejected = 0;
    auto reject = [&](uint32_t count, orca_status_code code) {
        expect(ipad_orca_paint_stroke(plater, object, volume, ORCA_PAINT_SUPPORT, 2,
                                     dabs, count, &rejected), code);
        check(rejected == 0 && faces(ORCA_PAINT_SUPPORT, 2).empty(), "partial mutation");
        history(0, 1);
    };
    dabs[1].hit_x = 200;
    reject(3, ORCA_STATUS_NOT_FOUND);
    dabs[1].hit_x = 100;
    dabs[2].radius_mm = std::numeric_limits<double>::quiet_NaN();
    reject(3, ORCA_STATUS_INVALID_ARGUMENT);
    dabs[2].radius_mm = 2.5;
    dabs[2].view_dz = 0;
    reject(3, ORCA_STATUS_INVALID_ARGUMENT);
    dabs[2].view_dz = -1;
    reject(0, ORCA_STATUS_INVALID_ARGUMENT);
    reject(IPAD_ORCA_MAX_PAINT_DABS + 1, ORCA_STATUS_INVALID_ARGUMENT);
    stroke(ORCA_PAINT_SUPPORT, 0); // Nothing to erase. Keep the redo branch.
    history(0, 1);
    expect(orca_plater_redo(plater, &revision));
    history(1, 0);
    check(faces(ORCA_PAINT_SUPPORT, 2) == painted, "redo geometry");
    stroke(ORCA_PAINT_SEAM, 1);
    stroke(ORCA_PAINT_MMU, 7);
    history(3, 0);
    check(faces(ORCA_PAINT_MMU, 7) == painted && faces(ORCA_PAINT_SEAM, 1) == painted,
          "consistent layers");
    stroke(ORCA_PAINT_MMU, 0);
    history(4, 0);
    check(faces(ORCA_PAINT_MMU, 7).empty(), "erase color");
    expect(orca_plater_undo(plater, &revision));
    check(faces(ORCA_PAINT_MMU, 7) == painted, "undo eraser");

    // Compare the original single-point calls on a clean layer.
    for (const auto &dab : dabs)
        expect(orca_plater_volume_paint_sphere(plater, object, volume, ORCA_PAINT_FUZZY,
               dab.hit_x, dab.hit_y, dab.hit_z, 0, 0, -1, dab.radius_mm, 1, &revision));
    check(faces(ORCA_PAINT_FUZZY, 1) == painted, "single-point geometry");
    // A stroke longer than the entire original undo stack still costs one step.
    std::array<ipad_orca_paint_dab, IPAD_ORCA_MAX_PAINT_DABS> line{};
    for (size_t i = 0; i < line.size(); ++i)
        line[i] = {92.0 + i * 0.125, 96, 20, 0, 0, -1, 0.5 + (i % 5) * 0.25};
    const auto beforeLine = revision;
    expect(ipad_orca_paint_stroke(plater, object, volume, ORCA_PAINT_SUPPORT, 1,
                                 line.data(), line.size(), &revision));
    check(revision == beforeLine + 1, "long stroke revision");
    history(7, 0);
    expect(orca_plater_undo(plater, &revision));
    history(6, 1);
    check(faces(ORCA_PAINT_SUPPORT, 2) == painted, "long stroke undo");
    orca_plater_free(plater);
    std::puts("Paint stroke checks passed");
}
