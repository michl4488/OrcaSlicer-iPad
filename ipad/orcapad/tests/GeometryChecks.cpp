// SPDX-License-Identifier: AGPL-3.0-only
// Regression fixtures adapted from OrcaSlicer tests. See ../README.md for commit links.
// #18675 ZimengXiong, #18530 kisslorand, #18621 RF47 and andrewleek.
#include "libslic3r/Print.hpp"
#include "libslic3r/Layer.hpp"
#include "libslic3r/Arachne/WallToolPaths.hpp"
#include "libslic3r/ClipperUtils.hpp"
#include <array>
#include <cmath>
#include <iostream>
#include <stdexcept>
#include <string>

using namespace Slic3r;

#define CHECK(expr) do { if (!(expr)) throw std::runtime_error(#expr); } while (false)

static Slic3r::ExPolygon rectangle(double x, double y, double w, double h)
{
    return Slic3r::ExPolygon({Slic3r::Point::new_scale(x, y), Slic3r::Point::new_scale(x + w, y),
                              Slic3r::Point::new_scale(x + w, y + h), Slic3r::Point::new_scale(x, y + h)});
}

static Polylines layer_paths(const Layer &layer, ExtrusionRole role)
{
    Polylines polylines;
    for (const LayerRegion *region : layer.regions())
        for_each_extrusion_path(region->fills, [&](const ExtrusionPath &path) {
            if (path.role() == role)
                path.collect_polylines(polylines);
        });
    return polylines;
}

static void slice_parts(Print &print, DynamicPrintConfig config, const std::vector<TriangleMesh> &parts,
                          const std::vector<std::pair<TriangleMesh, DynamicPrintConfig>> &modifiers = {})
{
    config.set_deserialize_strict({{"layer_height", 0.2},
                                   {"initial_layer_print_height", 0.2},
                                   {"elefant_foot_compensation", 0},
                                   {"top_shell_thickness", 0},
                                   {"bottom_shell_thickness", 0}});
    Model model;
    auto *object = model.add_object();
    object->name = "geometry.stl";
    object->add_volume(parts.front(), false);
    object->add_instance();
    for (size_t i = 1; i < parts.size(); ++ i)
        model.objects.front()->add_volume(TriangleMesh(parts[i]), ModelVolumeType::MODEL_PART, false);
    for (const auto &[mesh, modifier_config] : modifiers)
        model.objects.front()->add_volume(TriangleMesh(mesh), ModelVolumeType::PARAMETER_MODIFIER, false)->config.apply(modifier_config);
    print.auto_assign_extruders(object);
    print.set_status_silent();
    print.apply(model, config);
    print.process();
}

static const Layer &layer_at_print_z(const Print &print, double z)
{
    const Layer *layer = print.objects().front()->get_layer_at_printz(z, EPSILON);
    CHECK(layer != nullptr);
    return *layer;
}

static ExPolygons top_mask(const Layer &layer, bool from_slices = false)
{
    ExPolygons top;
    for (const LayerRegion *region : layer.regions())
        append(top, to_expolygons((from_slices ? region->slices : region->fill_surfaces).filter_by_type(stTop)));
    translate(top, layer.object()->instances().front().shift);
    return union_ex(top);
}

static double mask_difference_area(const ExPolygons &a, const ExPolygons &b)
{
    return (area(diff_ex(a, b)) + area(diff_ex(b, a))) * SCALING_FACTOR * SCALING_FACTOR;
}

static void modifier_setting(const std::string &setting)
{
    auto config = DynamicPrintConfig::full_print_config();
    config.set_deserialize_strict({{"top_surface_expansion", 2.}, {"top_shell_layers", 3},
                                   {"bottom_shell_layers", 3}, {"wall_loops", 2},
                                   {"top_surface_pattern", "monotonicline"}});
    TriangleMesh body = make_cube(40, 40, 3);
    // Put the same feature in each half, away from the modifier boundary.
    // The direction case needs enclosed holes; the margin case needs features
    // reaching the physical walls.
    const bool margin = setting == "top_surface_expansion_margin";
    TriangleMesh feature = make_cube(8, margin ? 40 : 16, 3);
    feature.translate(8, margin ? 0 : 12, 3);
    body.merge(feature);
    feature.translate(16, 0, 0);
    body.merge(feature);
    TriangleMesh modifier = make_cube(20, 40, 6);
    DynamicPrintConfig override_config;
    if (setting == "top_surface_expansion")
        override_config.set_deserialize_strict({{setting, 0.}});
    else if (setting == "top_surface_expansion_margin")
        override_config.set_deserialize_strict({{setting, 2.}});
    else
        override_config.set_deserialize_strict(setting, "outward");
    Print baseline, modified, control;
    slice_parts(baseline, config, {body});
    slice_parts(modified, config, {body}, {{modifier, override_config}});
    DynamicPrintConfig control_config = config;
    control_config.apply(override_config);
    slice_parts(control, control_config, {body});
    // Sample the covered features and include the wall-adjacent band.
    const Polygon left = rectangle(7, 0, 10, 40).contour;
    const Polygon right = rectangle(23, 0, 10, 40).contour;
    auto top = [](const Print &print, const Polygon &clip) {
        return intersection_ex(top_mask(layer_at_print_z(print, 3.)), Polygons{clip});
    };
    // Verify that both samples respond to the setting before checking isolation.
    const ExPolygons baseline_left = top(baseline, left), control_left = top(control, left);
    const ExPolygons baseline_right = top(baseline, right), control_right = top(control, right);
    CHECK(mask_difference_area(baseline_left, control_left) > 0.1);
    CHECK(mask_difference_area(baseline_right, control_right) > 0.1);
    CHECK(mask_difference_area(top(modified, left), control_left) < 0.01);
    CHECK(mask_difference_area(top(modified, right), baseline_right) < 0.01);
}

static void thin_strip(const std::string &walls, bool raised_feature)
{
    auto config = DynamicPrintConfig::full_print_config();
    config.set_deserialize_strict({{"wall_generator", walls}, {"wall_loops", 2},
                                   {"top_shell_layers", 3}, {"top_surface_density", "100%"},
                                   {"bottom_shell_layers", 3}, {"minimum_sparse_infill_area", 0.},
                                   {"sparse_infill_density", "15%"}, {"top_surface_expansion", 0.},
                                   {"top_surface_pattern", "monotonicline"}});
    constexpr double width = 0.15;
    TriangleMesh modifier = make_cube(width, 32, 4);
    modifier.translate(15 - width / 2, -1, -0.5);
    DynamicPrintConfig no_top;
    no_top.set_deserialize_strict({{"top_shell_layers", 0}, {"top_shell_thickness", 0.}});
    TriangleMesh body = make_cube(30, 30, 3);
    if (raised_feature) {
        TriangleMesh feature = make_cube(4, 4, 2);
        feature.translate(4, 4, 3);
        body.merge(feature);
    }
    Print print;
    slice_parts(print, config, {body}, {{modifier, no_top}});
    const Layer &layer = layer_at_print_z(print, 3.);
    const Polygon strip = rectangle(15 - width / 2 + EPSILON, 3, width - 2 * EPSILON, 24).contour;
    const ExPolygons top = top_mask(layer);
    CHECK(!top.empty());
    CHECK(intersection_ex(top, Polygons{strip}).empty());
    Polylines paths = layer_paths(layer, erTopSolidInfill);
    CHECK(!paths.empty());
    for (Polyline &path : paths)
        path.translate(layer.object()->instances().front().shift);
    CHECK(intersection_pl(paths, Polygons{strip}).empty());
}

static void filter_width()
{
    auto config = DynamicPrintConfig::full_print_config();
    config.set_deserialize_strict({{"outer_wall_line_width", 0.4}, {"top_surface_expansion", 0.}});
    // The raised feature leaves a 0.1 mm exposed strip, wider than twice the
    // narrow region's filtering radius but narrower than twice the wide one's.
    TriangleMesh narrow = make_cube(20, 20, 3);
    TriangleMesh feature = make_cube(19.9, 16, 3);
    feature.translate(0.1, 2, 3);
    narrow.merge(feature);
    TriangleMesh wide = narrow;
    wide.translate(25, 0, 0);
    TriangleMesh modifier = make_cube(22, 22, 7);
    modifier.translate(24, -1, -0.5);
    DynamicPrintConfig wide_config;
    wide_config.set_deserialize_strict({{"outer_wall_line_width", 0.6}});
    Print print;
    slice_parts(print, config, {narrow, wide}, {{modifier, wide_config}});

    const ExPolygons top = top_mask(layer_at_print_z(print, 3.), true);
    Polygon strip = rectangle(0.03, 4, 0.04, 12).contour;
    CHECK(area(intersection_ex(top, Polygons{strip})) * SCALING_FACTOR * SCALING_FACTOR > 0.4);
    strip.translate(Point::new_scale(25, 0));
    CHECK(intersection_ex(top, Polygons{strip}).empty());
}

static void inactive_modifier(bool change_solid_speed)
{
    auto config = DynamicPrintConfig::full_print_config();
    config.set_deserialize_strict({{"top_shell_layers", 3}, {"bottom_shell_layers", 3},
                                   {"top_surface_expansion", 0.}, {"top_surface_pattern", "monotonicline"},
                                   {"top_layer_direction", 0.}, {"top_surface_density", "100%"},
                                   {"top_surface_line_width", 0.4},
                                   {"sparse_infill_density", "20%"}});
    TriangleMesh body = make_cube(40, 40, 3);
    TriangleMesh feature = make_cylinder(3.25, 3);
    feature.translate(20, 20, 3);
    body.merge(feature);
    // A curved shared boundary exposes the independent-offset rounding defect.
    TriangleMesh active = make_cylinder(7, 4);
    active.translate(20, 20, 0);
    TriangleMesh second_active = make_cylinder(4, 4);
    second_active.translate(30, 10, 0);
    TriangleMesh inactive = make_cube(10, 10, 1);
    inactive.translate(25, 25, 0);
    DynamicPrintConfig dense, lower;
    dense.set_deserialize_strict({{"sparse_infill_density", "60%"}});
    if (change_solid_speed)
        dense.set_deserialize_strict({{"internal_solid_infill_speed", 42.}});
    lower.set_deserialize_strict({{"top_surface_expansion", 1.}});
    Print unmodified, baseline, modified;
    slice_parts(unmodified, config, {body}, {});
    slice_parts(baseline, config, {body}, {{active, dense}, {second_active, dense}});
    slice_parts(modified, config, {body}, {{active, dense}, {second_active, dense}, {inactive, lower}});
    std::vector<ExPolygons> masks;
    std::array<size_t, 2> reference_line_counts{};
    for (const Print *print : {&unmodified, &baseline, &modified}) {
        const Layer &layer = layer_at_print_z(*print, 3.);
        ExPolygons top = top_mask(layer);
        CHECK(top.size() == 1);
        // Physical classification has only the raised feature's hole. Fill grouping
        // uses the standard safety offset to join independently rounded region edges.
        const ExPolygons classified = top_mask(layer, true);
        CHECK(classified.size() == 1);
        CHECK(classified.front().holes.size() == 1);
        const ExPolygons grouped = union_safety_offset_ex(top);
        CHECK(grouped.size() == 1);
        CHECK(grouped.front().holes.size() == 1);

        // Horizontal top lines cross the circular modifier edge in this window,
        // clear of the raised feature and all physical walls.
        Polylines paths = layer_paths(layer, erTopSolidInfill);
        for (Polyline &path : paths)
            path.translate(layer.object()->instances().front().shift);
        size_t window_id = 0;
        for (const Polygon &window : {rectangle(10, 24, 8, 2).contour, rectangle(24, 4, 12, 12).contour}) {
            const Polylines clipped = intersection_pl(paths, Polygons{window});
            CHECK(clipped.size() >= 3);
            if (print == &unmodified)
                reference_line_counts[window_id] = clipped.size();
            CHECK(clipped.size() == reference_line_counts[window_id++]);
            const double width = unscale<double>(get_extents(window).size().x());
            for (const Polyline &path : clipped)
                CHECK(std::abs(path.points.front().x() - path.points.back().x()) >= scale_(width - 0.02));
        }
        masks.push_back(std::move(top));
    }
    // Both modifier configurations must retain the physical top of the original.
    for (size_t i = 1; i < masks.size(); ++i)
        CHECK(mask_difference_area(masks.front(), masks[i]) < 0.01);
    CHECK(diff_ex(masks[1], masks[2], ApplySafetyOffset::Yes).empty());
    CHECK(diff_ex(masks[2], masks[1], ApplySafetyOffset::Yes).empty());
}

// The walls fill the webs between these holes, so the inner contours of neighbouring holes meet on the web's
// centerline. Joining them there with opposite directions leaves a path that never closes, and the fill then
// covers the holes and the walls around them.
static void arachne_holes()
{
    using namespace Slic3r::Arachne;
    // The bug depends on the order the skeletal graph is walked in, so the outline is slightly irregular on purpose.
    const Polygons holes{
        Polygon::new_scale({{10.2, 10.65}, {10.15, 17.65}, {17.75, 17.75}, {17.7, 10.65}}),
        Polygon::new_scale({{1.85, 10.15}, {1.8, 17.7}, {9.4, 17.7}, {9.45, 10.15}}),
        Polygon::new_scale({{10.15, 1.85}, {10.1, 8.85}, {17.75, 8.85}, {17.7, 1.8}})};
    Polygons outline{Polygon::new_scale({{19.55, 0.}, {19.55, 19.5}, {0., 19.55}, {0., 0.}})};
    outline.insert(outline.end(), holes.begin(), holes.end());

    // Two walls, 0.42 mm outer and 0.45 mm inner, at 0.2 mm layers with a 0.4 mm nozzle.
    constexpr double nozzle_mm = 0.4, layer_height = 0.2;
    WallToolPathsParams params;
    params.min_bead_width                   = static_cast<float>(0.85 * nozzle_mm);
    params.min_feature_size                 = static_cast<float>(0.25 * nozzle_mm);
    params.wall_transition_length           = static_cast<float>(nozzle_mm);
    params.wall_transition_angle            = 10.f;
    params.wall_transition_filter_deviation = static_cast<float>(0.25 * nozzle_mm);
    params.wall_distribution_count          = 1;

    const coord_t outer_spacing = scaled<coord_t>(Flow::rounded_rectangle_extrusion_spacing(0.42f, static_cast<float>(layer_height)));
    const coord_t inner_spacing = scaled<coord_t>(Flow::rounded_rectangle_extrusion_spacing(0.45f, static_cast<float>(layer_height)));
    WallToolPaths wall_tool_paths(outline, outer_spacing, inner_spacing, 2, 0, layer_height, params);
    const Polygons &inner_contour = wall_tool_paths.getInnerContour();

    // The solid quarter of the plate still gets its fill.
    CHECK(contains(inner_contour, Point::new_scale(5., 5.)));
    for (const Polygon &hole : holes) {
        CHECK(!contains(inner_contour, hole.centroid()));
    }
}

static void bridge(const char *wall_generator, const char *shape, float thickness, int wall_loops, bool bridged)
{
    TriangleMesh mesh;
    auto add_box = [&mesh](float x, float y, float z, float size_x, float size_y, float size_z) {
        TriangleMesh box = make_cube(size_x, size_y, size_z);
        box.translate(x, y, z);
        mesh.merge(box);
    };
    const std::string name = shape;
    if (name == "two walls" || name == "two walls with a hole") {
        const float gap = 10.f, length = 2.f * thickness + gap;
        add_box(0.f, 0.f, 0.f, thickness, 20.f, 5.f);
        add_box(thickness + gap, 0.f, 0.f, thickness, 20.f, 5.f);
        if (name == "two walls")
            add_box(0.f, 0.f, 5.f, length, 20.f, 1.f);
        else {
            add_box(0.f, 0.f, 5.f, length, 8.f, 1.f);
            add_box(0.f, 12.f, 5.f, length, 8.f, 1.f);
            add_box(0.f, 8.f, 5.f, thickness + 3.f, 4.f, 1.f);
            add_box(thickness + 7.f, 8.f, 5.f, thickness + 3.f, 4.f, 1.f);
        }
    } else if (name == "corner" || name == "small corner") {
        const float side = thickness + (name == "corner" ? 15.f : 5.f);
        add_box(0.f, 0.f, 0.f, thickness, side, 5.f);
        add_box(0.f, 0.f, 0.f, side, thickness, 5.f);
        add_box(0.f, 0.f, 5.f, side, side, 1.f);
    } else if (name == "ledge beside a rib" || name == "ledge joined to a rib") {
        const bool joined = name == "ledge joined to a rib";
        add_box(0.f, 0.f, 0.f, thickness, 40.f, 5.f);
        add_box(0.f, 0.f, 5.f, thickness + 5.f, 40.f, 1.f);
        add_box(thickness + 5.3f, 0.f, 0.f, 2.f, 40.f, joined ? 6.f : 5.f);
        if (joined)
            add_box(thickness + 4.f, 0.f, 5.f, 2.f, 1.5f, 1.f);
    } else {
        add_box(0.f, 0.f, 0.f, thickness, 20.f, 5.f);
        add_box(0.f, 0.f, 5.f, thickness + (name == "ledge" ? 15.f : 3.f), 20.f, 1.f);
    }
    DynamicPrintConfig config = DynamicPrintConfig::full_print_config();
    config.set_deserialize_strict({
        { "layer_height",                  0.2 },
        { "initial_layer_print_height",    0.2 },
        { "wall_loops",                    wall_loops },
        { "wall_generator",                wall_generator },
        { "outer_wall_line_width",         0.42 },
        { "inner_wall_line_width",         0.45 },
        { "detect_overhang_wall",          true },
        { "extra_perimeters_on_overhangs", true },
        { "only_one_wall_bottom",          name == "ledge joined to a rib" },
        { "enable_support",                false },
    });
    Print print;
    slice_parts(print, config, {mesh});
    const LayerRegion *deck = layer_at_print_z(print, 5.2).regions().front();
    CHECK(deck != nullptr);
    double bridge_lines = 0.;
    for_each_extrusion_path(deck->fills, [&bridge_lines](const ExtrusionPath &path) {
        if (path.role() == erBridgeInfill)
            bridge_lines += unscale<double>(path.length());
    });
    if (bridged)
        CHECK(bridge_lines > 100.);
    else
        CHECK(bridge_lines == 0.);
}

// #18530. Measure how much inner wall centerline is covered by top extrusion.
static void wall_overlap()
{
    auto config = DynamicPrintConfig::full_print_config();
    config.set_deserialize_strict({
        {"wall_generator", "classic"}, {"sparse_infill_density", "15%"}, {"top_shell_layers", 3},
        {"bottom_shell_layers", 3}, {"top_surface_density", "100%"}, {"top_surface_expansion", 0.},
        {"only_one_wall_top", true}, {"only_one_wall_first_layer", false}, {"min_width_top_surface", "300%"},
        {"wall_loops", 2}, {"outer_wall_line_width", 0.42}, {"inner_wall_line_width", 0.45},
        {"top_surface_line_width", 0.42}, {"internal_solid_infill_line_width", 0.42},
        {"infill_wall_overlap", "25%"}, {"top_bottom_infill_wall_overlap", "25%"}
    });
    DynamicPrintConfig dense;
    dense.set_deserialize_strict({{"sparse_infill_density", "60%"}});
    TriangleMesh block = make_cube(8, 10, 2);
    block.translate(10, 5, 4);
    TriangleMesh second = block;
    second.translate(10, 0, 0);
    Print print;
    slice_parts(print, config, {make_cube(40, 20, 5), block, second}, {{make_cube(20, 20, 6), dense}});
    const Layer &top = layer_at_print_z(print, 5.);
    size_t owners = 0;
    Polygons fill;
    Polylines walls;
    for (const LayerRegion *region : top.regions()) {
        owners += !region->fill_expolygons.empty();
        for_each_extrusion_path(region->fills, [&](const ExtrusionPath &path) {
            if (is_top_surface(path.role()))
                path.polygons_covered_by_width(fill, 0.f);
        });
        for_each_extrusion_path(region->perimeters, [&](const ExtrusionPath &path) {
            if (is_internal_perimeter(path.role()))
                path.collect_polylines(walls);
        });
    }
    CHECK(owners > 1 && !fill.empty() && !walls.empty());
    CHECK(unscale<double>(total_length(intersection_pl(walls, fill))) < 1.);
}

int main()
{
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
    run("Arachne holes", arachne_holes);
    for (const auto *key : {"top_surface_expansion", "top_surface_expansion_margin", "top_surface_expansion_direction"})
        run(key, [&] { modifier_setting(key); });
    run("Disjoint widths", filter_width);
    run("Inner wall overlap", wall_overlap);
    for (bool speed : {false, true})
        run(speed ? "Inactive modifier with speed change" : "Inactive modifier", [&] { inactive_modifier(speed); });
    struct BridgeCase {
        const char *shape;
        float thickness;
        int walls;
        bool bridged;
    };
    const BridgeCase cases[] = {
        { "two walls",             0.8f, 3, true },
        { "two walls",             1.2f, 2, true },
        { "two walls",             1.2f, 3, true },
        { "two walls",             1.6f, 5, true },
        { "two walls",             10.f, 2, true },
        // A hole in the middle of the deck.
        { "two walls with a hole", 1.2f, 2, true },
        { "two walls with a hole", 10.f, 2, true },
        // A shelf in a corner, where most lines would end in the air, and a ledge.
        { "corner",                1.2f, 3, false },
        { "corner",                10.f, 2, false },
        { "small corner",          1.2f, 3, false },
        { "small corner",          10.f, 3, false },
        { "ledge",                 1.2f, 3, false },
        { "ledge",                 10.f, 2, false },
        { "short ledge",           10.f, 5, false },
        // A separate rib just past the free edge of a long ledge does not hold it.
        { "ledge beside a rib",    10.f, 2, false },
        { "ledge beside a rib",    10.f, 3, false },
        // Nor does a rib that joins it at one end only, across the slot between them. The infill comes close to the slot,
        // as this one prints with one wall on its bottom surfaces.
        { "ledge joined to a rib", 10.f, 2, false },
        { "ledge joined to a rib", 10.f, 3, false },
    };
    for (const std::string generator : {"classic", "arachne"}) {
        for (bool raised : {false, true})
            run(generator + (raised ? " raised strip" : " flat strip"), [&] { thin_strip(generator, raised); });
        for (const auto &[shape, thickness, walls, bridged] : cases)
            run(generator + " " + shape + " " + std::to_string(thickness) + " mm, walls " + std::to_string(walls),
                [&] { bridge(generator.c_str(), shape, thickness, walls, bridged); });
    }
    std::cout << total - failed << "/" << total << " geometry cases passed.\n";
    return failed != 0;
}
