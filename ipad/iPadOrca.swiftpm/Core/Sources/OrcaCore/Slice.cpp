// AGPL v3. Local, single-threaded geometry pass. No printer commands.
#include "OrcaCore.h"
#include "Geometry.hpp"
#include "Gyroid.hpp"
#include "GyroidLinks.hpp"
#include <clipper2/clipper.h>
#include <deque>
#include <numeric>

struct StoredPath {
    int32_t start, count, kind;
};
struct StoredLayer {
    OCLayer info;
    std::vector<StoredPath> paths;
};
struct OCResult {
    std::vector<StoredLayer> layers;
    std::vector<OCPoint> points;
};

namespace {
using namespace Slic3r;
namespace C = Clipper2Lib;
constexpr double units = 1. / SCALING_FACTOR;
constexpr auto too_complex = "This mesh exceeds the preview budget. Simplify the STL or choose thicker layers.";
constexpr auto bad_mesh = "Every edge needs two oppositely oriented faces. Repair the STL and try again.";

void check_cancel(OCCancel cancel) {
    if (cancel && cancel()) throw "Cancelled";
}

bool between(double x, double lo, double hi) { return x >= lo && x <= hi; }

void validate(OCSettings s) {
    if ((s.solid_shells || s.gyroid_percent) && (s.gyroid_percent > 40 || s.walls != 2 || s.height != .20 ||
                             s.first_height != .20 || s.outer_width != .42 || s.inner_width != .45))
        throw "Fill preview requires A1 0.20mm Standard and up to 40 percent sparse density.";
    if (!between(s.min_height, .01, 1) || !between(s.max_height, s.min_height, 1) ||
        !between(s.first_height, s.min_height, s.max_height) || !between(s.height, s.min_height, s.max_height) ||
        !between(s.outer_width, s.height, 3) || !between(s.inner_width, s.height, 3) ||
        !between(s.first_width, s.first_height, 3) || !between(s.walls, 1, 10))
        throw "Invalid layer height, wall count or line width.";
}

// Weld exact STL duplicates. Keep close but distinct corners separate.
indexed_triangle_set index_vertices(const OCVertex *input, int n, double &height, OCCancel cancel) {
    std::vector<int> order(n);
    std::iota(order.begin(), order.end(), 0);
    auto xyz = [&](int i) {
        const auto &p = input[i];
        return std::array<float, 3>{p.x, p.y, p.z};
    };
    for (int i = 0; i < n; ++i) {
        for (auto v : xyz(i))
            if (!between(v, 0, 256)) throw "The A1 preview requires a model within 256 × 256 × 256 mm.";
        height = std::max(height, double(input[i].z));
    }
    std::sort(order.begin(), order.end(), [&](int a, int b) { return xyz(a) < xyz(b); });
    check_cancel(cancel);
    indexed_triangle_set mesh;
    mesh.indices.resize(n / 3);
    for (int i : order) {
        const auto v = xyz(i);
        if (mesh.vertices.empty() || mesh.vertices.back().data != v)
            mesh.vertices.push_back({v});
        mesh.indices[i/3].data[i%3] = int(mesh.vertices.size()) - 1;
    }
    return mesh;
}

// Pair each manifold edge exactly once. No automatic gap filling or face flips.
std::vector<Vec3i32> edge_table(const indexed_triangle_set &mesh, OCCancel cancel) {
    struct Edge { int a, b, slot; bool forward; };
    std::vector<Edge> edges;
    edges.reserve(mesh.indices.size()*3);
    for (const auto &face : mesh.indices) {
        auto p = [&](int i){ return mesh.vertices[face(i)].cast<double>(); };
        if ((p(1)-p(0)).cross(p(2)-p(0)).norm() == 0) throw "The STL contains a degenerate triangle.";
        for (int j = 0; j < 3; ++j) {
            const int a = face(j), b = face((j+1)%3);
            edges.push_back({std::min(a,b), std::max(a,b), int(edges.size()), a < b});
        }
    }
    std::sort(edges.begin(), edges.end(), [](const Edge &a, const Edge &b){
        return a.a != b.a ? a.a < b.a : a.b < b.b;
    });
    check_cancel(cancel);
    std::vector<Vec3i32> ids(mesh.indices.size());
    auto same = [](const Edge &a, const Edge &b){ return a.a == b.a && a.b == b.b; };
    for (size_t i = 0; i < edges.size(); i += 2) {
        if (i+1 == edges.size() || !same(edges[i], edges[i+1]) ||
            edges[i].forward == edges[i+1].forward || (i && same(edges[i-1], edges[i])))
            throw bad_mesh;
        for (int k : {edges[i].slot, edges[i+1].slot})
            ids[k/3].data[k%3] = int(i/2);
    }
    return ids;
}

void store_path(OCResult &result, StoredLayer &layer, const C::Path64 &path, int kind) {
    if (result.points.size() + path.size() > 3000000) throw too_complex;
    layer.paths.push_back({int32_t(result.points.size()), int32_t(path.size()), kind});
    for (const auto &p : path)
        result.points.push_back({float(p.x / units), float(p.y / units)});
}

void store_paths(OCResult &result, const C::Paths64 &paths, int kind) {
    for (const auto &loop : paths)
        if (loop.size() >= 3) store_path(result, result.layers.back(), loop, kind);
}

void build_walls(OCResult &result, const C::Paths64 &region, double area, bool first, float h, OCSettings s) {
    // Approximate constant-width wall centre lines for preview, not the
    // desktop PerimeterGenerator (no gap fill, ordering, seams or extrusion).
    const float outer = float(first ? s.first_width : s.outer_width);
    const float inner = float(first ? s.first_width : s.inner_width);
    // Classic generator with detect_thin_wall off, PerimeterGenerator.cpp
    // 1552-1557 and 1640-1659. The upstream area test is per island, including
    // its holes. Avoid the two extra offsets on islands above the area limit.
    const float outer_spacing = Flow::rounded_rectangle_extrusion_spacing(outer, h);
    const coord_t width = coord_t(outer / SCALING_FACTOR);
    const coord_t spacing = coord_t(outer_spacing / SCALING_FACTOR);
    const coord_t clearance = coord_t(spacing * (1 - SMALLER_EXT_INSET_OVERLAP_TOLERANCE));
    const double threshold = double(width + clearance);
    bool narrow = false;
    if (area < threshold * (narrow_loop_length_threshold / SCALING_FACTOR)) {
        auto core = C::InflatePaths(region, -threshold / 2., C::JoinType::Miter, C::EndType::Polygon);
        narrow = core.empty() || C::InflatePaths(core, clearance / 2., C::JoinType::Miter,
                                                 C::EndType::Polygon).empty();
    }
    const float line_width = narrow
        ? float(SCALING_FACTOR * (width - 0.5 * SMALLER_EXT_INSET_OVERLAP_TOLERANCE * spacing))
        : outer;
    const double inset = narrow ? coord_t(line_width / SCALING_FACTOR) * SCALING_FACTOR / 2. : outer / 2.;
    // Classic walls, PerimeterGenerator.cpp:1513-1518,1675 at 70c9b161.
    // Point.hpp scaled<coord_t> truncates the float distance to integer units.
    const float inner_spacing = Flow::rounded_rectangle_extrusion_spacing(inner, h);
    const float first_gap = s.precise_outer_wall && s.inner_outer_sequence
        ? 0.5f * (outer + inner)
        : 0.5f * (outer_spacing + inner_spacing);
    const coord_t outer_gap = coord_t(first_gap / float(SCALING_FACTOR));
    const coord_t inner_gap = coord_t(inner_spacing / SCALING_FACTOR);
    const coord_t min_spacing = coord_t(inner_gap * (1 - INSET_OVERLAP_TOLERANCE));
    // PerimeterGenerator.cpp:1693. Erode the previous loop by an extra
    // half-clearance, then grow it back. Collapsed regions stay empty.
    // Round once on the Clipper2 grid to keep both offsets symmetric.
    const double half_clearance = std::round(min_spacing / 2. - 1.);
    auto paths = C::InflatePaths(region, -inset * units, C::JoinType::Miter, C::EndType::Polygon);
    for (int wall = 0; wall < s.walls; ++wall) {
        if (wall > 0) {
            const coord_t gap = wall == 1 ? outer_gap : inner_gap;
            auto core = C::InflatePaths(paths, -(gap + half_clearance), C::JoinType::Miter, C::EndType::Polygon);
            if (core.empty()) break;
            paths = C::InflatePaths(core, half_clearance, C::JoinType::Miter, C::EndType::Polygon);
        }
        if (paths.empty()) break;
        store_paths(result, paths, wall ? 2 : 1);
        // Sum before narrowing coordinates for Swift. Include the closing
        // segment of each wall, including the walls around holes.
        const Flow flow{wall ? inner : line_width, h};
        const double volume_per_mm = flow.mm3_per_mm();
        auto &info = result.layers.back().info;
        for (const auto &path : paths) {
            if (path.size() < 3) continue;
            const double wall_length = C::Length(path, true) / units;
            info.wall_length_mm += wall_length;
            info.wall_volume_mm3 += wall_length * volume_per_mm;
        }
        if (narrow) break; // Smaller loops are excluded from the next inward offset.
    }
}

template<class Visitor>
void for_each_island(const C::PolyTree64 &tree, Visitor visit) {
    // Direct children of an island are holes. Islands inside those holes
    // must be tested separately, even on a layer with a large main part.
    std::vector<const C::PolyPath64 *> islands;
    for (const auto &node : tree) islands.push_back(node.get());
    for (size_t i = 0; i < islands.size(); ++i) {
        const auto &node = *islands[i];
        C::Paths64 region;
        region.push_back(node.Polygon());
        for (const auto &hole : node) {
            region.push_back(hole->Polygon());
            for (const auto &child : *hole) islands.push_back(child.get());
        }
        const double area = C::Area(region);
        visit(region, area);
    }
}

void build_layer(OCResult &result, IntersectionLines &lines, const CoplanarEdges &flat,
                 double slice_z, double print_z, double layer_height, OCSettings s) {
    Polygons loops;
    std::vector<OpenPolyline> open;
    chain_lines_by_triangle_connectivity(lines, flat, loops, open);
    if (!open.empty()) throw "Open section. Check the STL for missing faces.";
    C::Paths64 raw;
    for (const auto &loop : loops) {
        if (loop.size() < 3) continue;
        auto &path = raw.emplace_back();
        path.reserve(loop.size());
        for (const auto &p : loop) path.emplace_back(p.u, p.v);
    }
    C::Clipper64 clip;
    clip.AddSubject(raw);
    C::PolyTree64 tree;
    if (!clip.Execute(C::ClipType::Union, C::FillRule::NonZero, tree))
        throw "The polygon union failed.";
    const bool first = result.layers.empty();
    result.layers.push_back({{slice_z, print_z, 0., 0, 0., 0.}, {}});

    for_each_island(tree, [&](const C::Paths64 &region, double area) {
        result.layers.back().info.area += area / (units * units);
        store_paths(result, region, 0);
        build_walls(result, region, area, first, float(layer_height), s);
    });
    auto &layer = result.layers.back();
    layer.info.path_count = int32_t(layer.paths.size());
}

// Reconstruct polygons for a preview-only pass after slicing. All contours
// retain their winding, including holes and islands inside holes.
C::Paths64 polygons(const OCResult &result, size_t index, int kind) {
    C::Paths64 paths;
    for (const auto &path : result.layers[index].paths) {
        if (path.kind != kind) continue;
        auto &loop = paths.emplace_back();
        loop.reserve(path.count);
        for (int j = 0; j < path.count; ++j) {
            const auto &p = result.points[path.start + j];
            loop.emplace_back(std::llround(p.x * units), std::llround(p.y * units));
        }
    }
    return paths;
}

void add_gyroid(OCResult &result, StoredLayer &layer, const C::Paths64 &interior,
                OrcaGyroid::Point center, double spacing, unsigned percent, OCCancel cancel) {
    const auto bounds = C::GetBounds(interior);
    auto waves = OrcaGyroid::waves({{bounds.left, bounds.top}, {bounds.right, bounds.bottom}},
                                   center, layer.info.print_z, spacing, percent);
    C::Paths64 lines;
    for (const auto &wave : waves) {
        auto &line = lines.emplace_back();
        line.reserve(wave.points.size());
        for (const auto &p : wave.points) line.emplace_back(p.x(), p.y());
    }
    check_cancel(cancel);
    C::Clipper64 clip;
    clip.AddOpenSubject(lines);
    clip.AddClip(interior);
    C::Paths64 closed, segments;
    if (!clip.Execute(C::ClipType::Intersection, C::FillRule::NonZero, closed, segments))
        throw "Gyroid clipping failed.";
    segments.erase(std::remove_if(segments.begin(), segments.end(), [&](const auto &line) {
        return line.size() < 2 || C::Length(line, false) < 0.8 * spacing * units;
    }), segments.end());
    check_cancel(cancel);
    GyroidLinks::connect(segments, interior, spacing * units);
    for (const auto &line : segments)
        if (!line.empty()) store_path(result, layer, line, 3);
}

// Classic solid preview. Generate parallel lines at alternating 45/135 degrees,
// clip them as open paths and order each island across the sweep direction.
// Travel, connections between lines and bridge direction are separate stages.
void add_solid(OCResult &result, size_t index, const C::Paths64 &regions,
               coord_t nominal, int kind, OCCancel cancel) {
    if (regions.empty()) return;
    C::PolyTree64 tree;
    C::Clipper64 split;
    split.AddSubject(regions);
    if (!split.Execute(C::ClipType::Union, C::FillRule::NonZero, tree))
        throw "Could not classify solid surfaces.";
    auto &layer = result.layers[index];
    const double sign = index % 2 ? -1. : 1.;
    const double k = std::sqrt(0.5);
    const auto across = [=](C::Point64 p) { return k * (p.x - sign * p.y); };
    const auto along = [=](C::Point64 p) { return k * (sign * p.x + p.y); };
    const auto point = [=](double a, double b) {
        return C::Point64(std::llround(k * (a + sign * b)), std::llround(k * (b - sign * a)));
    };
    for_each_island(tree, [&](const C::Paths64 &island, double) {
        check_cancel(cancel);
        double lo = across(island.front().front()), hi = lo;
        double start = along(island.front().front()), end = start;
        for (auto p : island.front()) {
            lo = std::min(lo, across(p));
            hi = std::max(hi, across(p));
            start = std::min(start, along(p));
            end = std::max(end, along(p));
        }
        const coord_t width = coord_t(std::llround(hi - lo));
        if (width <= 0) return;
        const coord_t gap = Fill::_adjust_solid_spacing(width, nominal);
        const double first = width < gap ? (lo + hi) / 2 : lo + (gap + EPSILON * units) / 2;
        C::Paths64 lines;
        for (double a = first; a < hi; a += gap)
            lines.push_back({point(a, start - gap), point(a, end + gap)});
        C::Clipper64 clip;
        clip.AddOpenSubject(lines);
        clip.AddClip(island);
        C::Paths64 closed, segments;
        if (!clip.Execute(C::ClipType::Intersection, C::FillRule::NonZero, closed, segments))
            throw "Could not clip solid lines.";
        // Clipping can reverse a segment or split one row at a hole.
        for (auto &line : segments)
            if (along(line.front()) > along(line.back())) std::reverse(line.begin(), line.end());
        auto key = [&](const C::Path64 &line) {
            return std::make_pair(std::llround((across(line.front()) - first) / gap), along(line.front()));
        };
        std::sort(segments.begin(), segments.end(), [&](const auto &a, const auto &b) { return key(a) < key(b); });
        for (const auto &line : segments)
            if (line.size() >= 2) store_path(result, layer, line, kind);
    });
}

// PrintObject::discover_vertical_shells at 70c9b161. Remove shell strips
// narrower than 0.65 spacings, close small gaps and add a small overlap.
C::Paths64 vertical_shell(const C::Paths64 &middle, const C::Paths64 &common, double spacing) {
    auto band = C::Difference(middle, common, C::FillRule::NonZero);
    if (band.empty()) return {};
    const double pitch = 1.05 * spacing;
    const double opening = 0.5 * 0.65 * pitch, closing = 0.5 * 1.2 * pitch;
    auto offset = [](const C::Paths64 &paths, double by) {
        return C::InflatePaths(paths, by, C::JoinType::Square, C::EndType::Polygon);
    };
    band = offset(band, -opening);
    band = offset(band, opening + closing);
    band = offset(band, 0.2 * pitch - closing);
    return C::Intersect(middle, band, C::FillRule::NonZero);
}

// FillConcentricInternal works on surfaces with the wall overlap removed.
// Approximate a single narrow ring by its midline. Reject a centerline
// that leaves the band or cuts across a hole. Other regions use scan lines.
bool solid_ring(OCResult &result, size_t index, const C::Paths64 &region, double spacing) {
    double width;
    if (region.size() == 2) {
        const double perimeter = C::Length(region[0], true) + C::Length(region[1], true);
        width = 2 * C::Area(region) / perimeter;
        if (width < 0.65 * spacing || width > 1.5 * spacing) return false;
    } else if (region.size() == 1) {
        // Compact tips: estimate one concentric line. The variable-width
        // generator uses 0.85 nozzle diameters as its minimum bead width
        // (FillConcentricInternal.cpp:48). Opposite sides need two beads.
        constexpr double min_bead = 0.85 * 0.4 * units;
        const auto bounds = C::GetBounds(region);
        const double span = std::max(bounds.Width(), bounds.Height());
        if (span < 2 * min_bead) return true; // too small even for a loop
        if (span > 3 * spacing || std::min(bounds.Width(), bounds.Height()) < 2 * min_bead) return false;
        width = 0.5 * std::min(bounds.Width(), bounds.Height());
    } else {
        return false;
    }
    auto center = C::InflatePaths({region[0]}, -width / 2, C::JoinType::Miter, C::EndType::Polygon);
    if (center.size() != 1 || center.front().size() < 3) return false;
    auto &loop = center.front();
    loop.push_back(loop.front());
    C::Clipper64 clip;
    clip.AddOpenSubject(center);
    clip.AddClip(region);
    C::Paths64 closed, outside;
    if (!clip.Execute(C::ClipType::Difference, C::FillRule::NonZero, closed, outside) || !outside.empty())
        return false;
    store_path(result, result.layers[index], loop, 6);
    return true;
}

void add_fill(OCResult &result, OCSettings s, OrcaGyroid::Point center, OCCancel cancel) {
    constexpr size_t bottom = 3, top = 5;
    constexpr double line_width = 0.45, min_area = 15 * units * units;
    const double sparse_spacing = Flow::rounded_rectangle_extrusion_spacing(line_width, float(s.height));
    auto offset = [](const C::Paths64 &paths, double by) {
        return C::InflatePaths(paths, by, C::JoinType::Miter, C::EndType::Polygon);
    };
    auto intersect = [](const C::Paths64 &a, const C::Paths64 &b) {
        return C::Intersect(a, b, C::FillRule::NonZero);
    };
    // Only keep the nearby layers in memory. A fill surface is the area
    // inside the last wall before the final half-spacing toolpath inset.
    struct Surface {
        C::Paths64 area;
        double wall_spacing, solid_spacing;
    };
    std::deque<Surface> window;
    size_t first = 0;
    auto surface = [&](size_t j) -> const Surface & {
        while (first + window.size() <= j) {
            check_cancel(cancel);
            const size_t k = first + window.size();
            const float h = float(result.layers[k].info.print_z - (k ? result.layers[k-1].info.print_z : 0.));
            auto spacing = [h](float width) { return Flow::rounded_rectangle_extrusion_spacing(width, h) * units; };
            const double wall = spacing(k ? float(s.inner_width) : float(s.first_width));
            const double solid = spacing(k ? 0.42f : float(s.first_width));
            // PerimeterGenerator.cpp:2096-2114, A1 Standard.
            const double overlap = (k == 0 || k+1 == result.layers.size() ? 0.25 : 0.15) * (wall + solid) / 2;
            window.push_back({offset(polygons(result, k, 2), overlap - wall / 2), wall, solid});
        }
        return window[j-first];
    };
    for (size_t i = 0; i < result.layers.size(); ++i) {
        check_cancel(cancel);
        if (i >= bottom) { window.pop_front(); ++first; }
        auto &layer = result.layers[i];
        const auto &current = surface(i);
        const coord_t solid_spacing = coord_t(current.solid_spacing);
        const double base_z = i == 0 ? 0. : result.layers[i-1].info.print_z;
        const double margin = i == 0 ? s.first_width : 0.5 * (s.inner_width + line_width);
        const auto walls = polygons(result, i, 2);
        const auto interior = offset(walls, -margin * units);
        if (interior.empty()) continue;

        // Raw sections identify exposed roofs and floors. Common fill
        // surfaces also account for the thickness of the neighboring walls.
        auto covered = current.area;
        auto common = current.area;
        // The build plate takes priority when top and bottom overlap.
        for (size_t j = i + 1; i > 0 && !covered.empty(); ++j) {
            if (j >= result.layers.size()) {
                covered.clear();
                break;
            }
            covered = intersect(covered, polygons(result, j, 0));
            if (j-i >= top && result.layers[j-1].info.print_z - base_z >= 1.0 - EPSILON)
                break;
            if (!common.empty()) common = intersect(common, surface(j).area);
        }
        auto middle = i < bottom ? C::Paths64{} : covered;
        for (size_t j = 1; j <= bottom && !middle.empty(); ++j) {
            middle = intersect(middle, polygons(result, i-j, 0));
            if (j < bottom && !common.empty()) common = intersect(common, surface(i-j).area);
        }
        if (s.solid_shells) {
            const auto roof = intersect(interior, covered);
            add_solid(result, i, C::Difference(roof, middle, C::FillRule::NonZero), solid_spacing, 4, cancel);
            add_solid(result, i, C::Difference(interior, roof, C::FillRule::NonZero), solid_spacing, 5, cancel);
        }
        if (!middle.empty()) {
            auto solid = vertical_shell(middle, common, current.solid_spacing);
            C::Paths64 sparse;
            if (s.gyroid_percent) {
                // LayerRegion.cpp:621. Test area before subtracting half
                // the sparse spacing. Small islands merge with the shell.
                C::PolyTree64 tree;
                C::Clipper64 split;
                split.AddSubject(middle);
                split.AddClip(solid);
                if (!split.Execute(C::ClipType::Difference, C::FillRule::NonZero, tree))
                    throw "Could not classify infill regions.";
                for_each_island(tree, [&](const C::Paths64 &region, double area) {
                    if (area > min_area) sparse.insert(sparse.end(), region.begin(), region.end());
                });
                solid = C::Difference(middle, sparse, C::FillRule::NonZero);
                auto lines = offset(sparse, -0.5 * sparse_spacing * units);
                if (!lines.empty()) add_gyroid(result, layer, lines, center, sparse_spacing, s.gyroid_percent, cancel);
            }
            if (s.solid_shells && !solid.empty()) {
                C::PolyTree64 tree;
                C::Clipper64 split;
                split.AddSubject(solid);
                split.AddClip(offset(walls, -current.wall_spacing / 2));
                if (!split.Execute(C::ClipType::Intersection, C::FillRule::NonZero, tree))
                    throw "Could not classify internal shells.";
                C::Paths64 scan;
                for_each_island(tree, [&](const C::Paths64 &region, double) {
                    check_cancel(cancel);
                    if (!solid_ring(result, i, region, current.solid_spacing))
                        scan.insert(scan.end(), region.begin(), region.end());
                });
                if (!scan.empty())
                    add_solid(result, i, offset(scan, -current.solid_spacing / 2), solid_spacing, 6, cancel);
            }
        }
        layer.info.path_count = int32_t(layer.paths.size());
    }
}

void slice_all(OCResult &result, const indexed_triangle_set &mesh, double height, OCSettings s, OCCancel cancel) {
    const auto ids = edge_table(mesh, cancel);
    const auto flat = coplanar_edges(mesh, ids, Transform3d{});
    SlicingParameters params{s.first_height, s.min_height, s.max_height, height};
    const auto layers = generate_object_layers(params, {0, s.height, height, s.height}, s.precise_z_height);
    std::vector<float> zs;
    for (size_t i = 0; i < layers.size(); i+=2)
        zs.push_back(float((layers[i] + layers[i+1]) / 2.));
    if (zs.empty() || zs.front() >= height) throw "Model too thin for this first layer.";
    result.layers.reserve(zs.size());

    // Count the potential line segments by a difference array. Limit batches
    // before allocating any line buffers, even for very tall vertical faces.
    std::vector<int> load(zs.size()+1);
    struct Extent { int first, end; };
    std::vector<Extent> spans;
    for (const auto &f : mesh.indices) {
        const auto [low, high] = std::minmax({mesh.vertices[f[0]].z(),mesh.vertices[f[1]].z(),mesh.vertices[f[2]].z()});
        int a = int(std::lower_bound(zs.begin(), zs.end(), low)-zs.begin());
        int b = low == high ? a : int(std::upper_bound(zs.begin()+a, zs.end(), high)-zs.begin());
        spans.push_back({a,b});
        ++load[a];
        --load[b];
    }
    std::partial_sum(load.begin(), load.end(), load.begin());
    if (std::accumulate(load.begin(), load.end(), int64_t(0)) > 12000000 ||
        *std::max_element(load.begin(), load.end()) > 100000) throw too_complex;

    std::array<std::mutex, 64> locks;
    auto scale_xy = [](Vec3f p) {
        p.data[0] = float(p.x() * units);
        p.data[1] = float(p.y() * units);
        return p;
    };
    for (int a = 0; a < int(zs.size()); ) {
        int b = a, total = 0;
        while (b < int(zs.size()) && total + load[b] <= 250000)
            total += load[b++];
        std::vector<float> batch(zs.begin()+a, zs.begin()+b);
        std::vector<IntersectionLines> lines(batch.size());
        for (int k = a; k < b; ++k) lines[k-a].reserve(load[k]);
        for (size_t i = 0; i < mesh.indices.size(); ++i) {
            if (i % 4096 == 0) check_cancel(cancel);
            if (spans[i].end > a && spans[i].first < b)
                slice_facet_at_zs(mesh.vertices, scale_xy, mesh.indices[i], ids[i], batch, lines, locks);
        }
        for (int k = a; k < b; ++k) {
            check_cancel(cancel);
            build_layer(result, lines[k-a], flat, zs[k], layers[k*2+1], layers[k*2+1] - layers[k*2], s);
        }
        a = b;
    }
    if (s.gyroid_percent || s.solid_shells) {
        const auto bounds = std::minmax_element(mesh.vertices.begin(), mesh.vertices.end(),
            [](const Vec3f &a, const Vec3f &b) { return a.y() < b.y(); });
        // index_vertices sorts by x, then y and z.
        const auto midpoint = [](double a, double b) { return std::llround(0.5 * (a + b) * units); };
        add_fill(result, s, {midpoint(mesh.vertices.front().x(), mesh.vertices.back().x()),
                             midpoint(bounds.first->y(), bounds.second->y())}, cancel);
    }
    if (result.points.empty()) throw "No printable cross section at these layer heights.";
}
} // namespace

OCResult *oc_slice(const OCVertex *vertices, int32_t count, OCSettings s, OCCancel cancel, const char **error) {
    if (!error) return nullptr;
    *error = nullptr;
    try {
        check_cancel(cancel);
        validate(s);
        if (!vertices || count <= 0 || count > 1500000 || count % 3) throw "Invalid triangle count.";
        double height = 0;
        auto mesh = index_vertices(vertices, count, height, cancel);
        auto result = std::make_unique<OCResult>();
        slice_all(*result, mesh, height, s, cancel);
        return result.release();
    } catch (const char *message) { *error = message; }
      catch (const std::bad_alloc &) { *error = "Not enough memory to slice this model."; }
      catch (...) { *error = "Could not resolve the mesh geometry. Check the STL."; }
    return nullptr;
}

int32_t oc_count(const OCResult *r) { return r ? int32_t(r->layers.size()) : 0; }
OCLayer oc_layer(const OCResult *r, int32_t i) {
    return i >= 0 && i < oc_count(r) ? r->layers[i].info : OCLayer{};
}
OCPath oc_path(const OCResult *r, int32_t i, int32_t j) {
    if (j < 0 || j >= oc_layer(r,i).path_count) return {};
    const auto &p = r->layers[i].paths[j];
    return {r->points.data()+p.start, p.count, p.kind};
}
void oc_destroy(OCResult *r) { delete r; }

namespace OrcaTravel {
struct Vec2d {
    double x, y;
    Vec2d(OCPoint p) : x(p.x), y(p.y) {}
    Vec2d(double x, double y) : x(x), y(y) {}
    Vec2d operator-(Vec2d b) const { return {x-b.x, y-b.y}; }
    double norm() const { return std::sqrt(x*x + y*y); }
};
#include "ShortestPath.inc"
}

bool oc_chain(const OCPoint *endpoints, int32_t count, OCPoint start, OCStep *steps) {
    // Limit exponential work and storage on the preview thread.
    if (!endpoints || !steps || count < 1 || count > 8) return false;
    auto valid = [](OCPoint p) { return std::isfinite(p.x) && std::isfinite(p.y); };
    if (!valid(start) || !std::all_of(endpoints, endpoints + 2*count, valid)) return false;
    try {
        const OrcaTravel::Vec2d anchor(start);
        const std::vector<OrcaTravel::Vec2d> points(endpoints, endpoints + 2*count);
        const auto order = OrcaTravel::chain_segments_exact(points, std::vector<char>(count, 1), &anchor);
        for (int32_t i = 0; i < count; ++i)
            steps[i] = {int32_t(order[i].first), order[i].second};
        return true;
    } catch (...) {
        return false;
    }
}
