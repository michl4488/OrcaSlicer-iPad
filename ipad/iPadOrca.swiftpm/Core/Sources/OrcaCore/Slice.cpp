// AGPL v3. Local, single-threaded geometry pass. No printer commands.
#include "OrcaCore.h"
#include "Geometry.hpp"
#include "Gyroid.hpp"
#include "GyroidLinks.hpp"
#include <clipper2/clipper.h>
#include <deque>
#include <map>
#include <numeric>

struct StoredPath {
    int32_t start, count, kind;
};
struct StoredLayer {
    OCLayer info;
    std::vector<StoredPath> paths;
    float height;
    std::array<double, 8> volume_mm3{};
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
                             s.first_height != .20 || s.first_width != .50 || s.min_height != .08 ||
                             s.max_height != .28 || s.outer_width != .42 || s.inner_width != .45))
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
    if (kind >= 3) {
        // A1 Standard only. Flow.cpp:226-238 and LayerRegion.cpp:58-77.
        // Thick internal bridges use a round 0.4 mm strand at unit flow.
        // Fill paths already include any return segment around a ring.
        const bool first = &layer == &result.layers.front();
        const bool bridge = kind == 7;
        const float width = bridge ? 0.40f : first ? 0.50f : kind == 3 ? 0.45f : 0.42f;
        const Flow flow{width, bridge ? width : layer.height, bridge};
        layer.volume_mm3[kind] += (C::Length(path, false) / units) * flow.mm3_per_mm();
    }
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
            const double volume = wall_length * volume_per_mm;
            info.wall_volume_mm3 += volume;
            result.layers.back().volume_mm3[wall ? 2 : 1] += volume;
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

#include "ElephantFoot.inc"

// A1 Standard shell preview. Use the original distance rule with a
// conservative width for the entire island instead of a sampled ray fan.
// Orthogonal edges have exact box distances, including across holes.
double first_layer_offset(const C::Paths64 &region, double area, float width, float height) {
    const double min_contour_width = double(width + Flow::rounded_rectangle_extrusion_spacing(width, height)) * units;
    const auto box = C::GetBounds(region.front());
    const double span = std::min(box.Width(), box.Height());
    // ElephantFootCompensation.cpp:565–570. Preserve tiny components.
    const double threshold = min_contour_width + 2 * scaled_compensation;
    if (span < threshold + EPSILON * units || area < threshold * threshold * 5.) return 0;
    struct Edge { C::Point64 a, b; };
    std::vector<Edge> edges;
    double clearance = span;
    for (const auto &path : region) {
        const auto loop = C::TrimCollinear(path);
        if (loop.size() < 4 || edges.size() + loop.size() > 128) return 0;
        auto a = loop.back();
        const size_t start = edges.size();
        for (auto b : loop) {
            if (a.x != b.x && a.y != b.y) return 0;
            for (size_t j = 0; j < edges.size(); ++j) {
                // Only adjacent edges of the same loop share a corner.
                if (j >= start && (j + 1 == edges.size() ||
                    (j == start && edges.size() + 1 == start + loop.size()))) continue;
                const auto &other = edges[j];
                auto gap = [](coord_t p, coord_t q, coord_t r, coord_t s) {
                    return std::max<coord_t>(0, std::max(std::min(p,q), std::min(r,s)) -
                                                std::min(std::max(p,q), std::max(r,s)));
                };
                const auto dx = gap(a.x, b.x, other.a.x, other.b.x);
                const auto dy = gap(a.y, b.y, other.a.y, other.b.y);
                // Square offset corners can approach along both axes.
                clearance = std::min(clearance, double(std::max(dx,dy)));
            }
            edges.push_back({a,b});
            a = b;
        }
    }
    return compensated_offset(float(clearance), min_contour_width);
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
    result.layers.push_back({{slice_z, print_z, 0., 0, 0., 0.}, {}, float(layer_height)});

    for_each_island(tree, [&](const C::Paths64 &region, double area) {
        result.layers.back().info.area += area / (units * units);
        store_paths(result, region, 0);
        // Preserve the model section. Only generated paths and their
        // material use the compensated region (PrintObjectSlice.cpp:1536).
        if (first && s.solid_shells) {
            const double delta = first_layer_offset(region, area, float(s.first_width), float(layer_height));
            if (delta < 0) {
                auto inset = C::InflatePaths(region, delta, C::JoinType::Miter, C::EndType::Polygon);
                if (inset.size() == region.size() && C::Area(inset) > 0) {
                    build_walls(result, inset, C::Area(inset), true, float(layer_height), s);
                    return;
                }
            }
        }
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

C::Paths64 gyroid_paths(const StoredLayer &layer, const C::Paths64 &interior,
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
    return segments;
}

// PrintObject.cpp:3635-3705. Vote perpendicular to the nearest Gyroid
// strand at samples spaced at most 2 mm on the candidate boundary. Use
// a bounded linear search in place of the desktop spatial index.
double bridge_angle(const C::Paths64 &region, const C::Paths64 &anchors, size_t &budget) {
    std::map<double, int> counted_directions;
    const auto box = C::GetBounds(region);
    const double fallback = box.Width() < box.Height() ? 0. : PI / 2;
    if (anchors.empty()) return fallback;
    // PrintObject.cpp:4033 expands the bridge candidate by one pitch
    // before sampling. The clipped centerline area already lost half.
    const auto sample = C::InflatePaths(region, 1.5 * Flow::bridge_extrusion_spacing(0.4f) * units,
                                        C::JoinType::Miter, C::EndType::Polygon);
    for (const auto &loop : sample) {
        double accumulated = 0;
        for (size_t j = 1; j < loop.size(); ++j) {
            const auto a = loop[j-1], b = loop[j];
            const double length = std::sqrt(C::DistanceSqr(a,b));
            accumulated += length;
            if (accumulated <= 2 * units || length == 0) continue;
            accumulated = 0;
            const int n = int(std::ceil(length / (2 * units)));
            const float step = float(length / n);
            for (int k = 0; k < n; ++k) {
                const C::Point64 p(coord_t(a.x + (b.x-a.x)*(k*step)/length),
                                   coord_t(a.y + (b.y-a.y)*(k*step)/length));
                double best = std::numeric_limits<double>::max(), angle = 0;
                for (const auto &line : anchors) {
                    for (size_t h = 1; h < line.size(); ++h) {
                        if (budget == 0) return fallback;
                        --budget;
                        const auto u = line[h-1], v = line[h];
                        if (u == v) continue;
                        const double d = C::DistanceSqr(p, C::GetClosestPointOnSegment(p,u,v));
                        if (d >= best) continue;
                        best = d;
                        angle = std::atan2(double(v.y-u.y), double(v.x-u.x));
                        if (angle < 0) angle += PI;
                        if (angle >= PI) angle -= PI;
                    }
                }
                ++counted_directions[angle + 0.5 * PI];
            }
        }
    }
    if (counted_directions.empty()) return fallback;
#include "BridgeAngle.inc"
}

// PrintObject.cpp:3773-3798. Search each end independently for the
// nearest lower Gyroid crossing and overlap it by one strand width.
// Only the continuous ray inside the inset fill may contribute. A second
// intersection interval across a gap or hole must never become a join.
struct BridgeReach {
    C::Paths64 allowed, supports, extensions;
    double reach = 0;
    size_t budget = 1000000;

    void extend(C::Point64 &tip, double dx, double dy) {
        if (allowed.empty() || supports.empty() || !budget) return;
        auto point = [&](double distance) {
            return C::Point64(tip.x + std::llround(dx * distance), tip.y + std::llround(dy * distance));
        };
        const auto end = point(reach);
        double nearest = reach;
        for (const auto &line : supports) {
            for (size_t i = 1; i < line.size(); ++i) {
                if (!budget) return;
                --budget;
                C::Point64 hit;
                if (C::SegmentsIntersect(tip, end, line[i-1], line[i], true) &&
                    C::GetLineIntersectPt(tip, end, line[i-1], line[i], hit))
                    nearest = std::min(nearest, std::sqrt(C::DistanceSqr(tip, hit)));
            }
        }
        if (nearest >= reach) return;
        for (const auto &loop : allowed) {
            if (budget < loop.size()) { budget = 0; return; }
            budget -= loop.size();
        }
        C::Clipper64 clip;
        clip.AddOpenSubject({{tip, point(nearest + 0.4 * units)}});
        clip.AddClip(allowed);
        C::Paths64 closed, pieces;
        if (!clip.Execute(C::ClipType::Intersection, C::FillRule::NonZero, closed, pieces))
            throw "Could not clip bridge extension.";
        for (auto &part : pieces) {
            if (part.size() < 2) continue;
            if (part.back() == tip) std::reverse(part.begin(), part.end());
            if (part.front() != tip || std::sqrt(C::DistanceSqr(tip, part.back())) <= nearest) continue;
            extensions.push_back({tip, part.back()});
            tip = part.back();
            return;
        }
    }
};

// Restricted FillRectilinear connection. A short turn on one edge cannot
// shortcut a corner, skip a missing row or cut through a separate island.
bool same_edge(C::Point64 p, C::Point64 q, const C::Path64 &boundary, double pitch) {
    if (C::DistanceSqr(p, q) > 4 * pitch * pitch) return false;
    auto a = boundary.back();
    for (const auto &b : boundary) {
        if (C::DistanceSqr(p, C::GetClosestPointOnSegment(p, a, b)) <= 4 &&
            C::DistanceSqr(q, C::GetClosestPointOnSegment(q, a, b)) <= 4) return true;
        a = b;
    }
    return false;
}

// Classic solid preview. Generate parallel lines at alternating 45/135 degrees,
// clip them as open paths and order each island across the sweep direction.
// A bridge uses its own angle per island and fixed extrusion spacing.
void add_solid(OCResult &result, size_t index, const C::Paths64 &regions,
               coord_t nominal, int kind, OCCancel cancel, const C::Paths64 &anchors = {}, BridgeReach *reach = nullptr) {
    if (regions.empty()) return;
    C::PolyTree64 tree;
    C::Clipper64 split;
    split.AddSubject(regions);
    if (!split.Execute(C::ClipType::Union, C::FillRule::NonZero, tree))
        throw "Could not classify solid surfaces.";
    auto &layer = result.layers[index];
    const bool bridge = kind == 7;
    size_t budget = 1000000;
    for_each_island(tree, [&](const C::Paths64 &island, double) {
        check_cancel(cancel);
        const double angle = bridge ? bridge_angle(island, anchors, budget) : (index % 2 ? 3 : 1) * PI / 4;
        const double dx = std::cos(angle), dy = std::sin(angle);
        const auto across = [=](C::Point64 p) { return dy*p.x - dx*p.y; };
        const auto along = [=](C::Point64 p) { return dx*p.x + dy*p.y; };
        const auto point = [=](double a, double b) {
            return C::Point64(std::llround(dy*a + dx*b), std::llround(dy*b - dx*a));
        };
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
        const coord_t gap = bridge ? nominal : Fill::_adjust_solid_spacing(width, nominal);
        const double first = bridge ? (lo + hi - (std::max<coord_t>(1, width/gap)-1)*gap) / 2 :
                             width < gap ? (lo + hi) / 2 : lo + (gap + EPSILON * units) / 2;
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
        // Monotonic line on the exposed top uses an ordered sweep with
        // alternating direction but no connecting extrusion.
        const bool top = kind == 5 && index+1 == result.layers.size();
        const bool simple = island.size() == 1 && island.front().size() <= 64;
        const bool connect = simple && !top && !reach && kind != 6;
        if (top && simple) std::reverse(segments.begin(), segments.end());
        if (reach) {
            for (auto &line : segments) {
                if (line.size() < 2) continue;
                reach->extend(line.front(), -dx, -dy);
                reach->extend(line.back(), dx, dy);
            }
        }
        // Restricted monotonic regions (FillRectilinear.cpp:2986–3002).
        // Keep each fragment rank in its own run until the row splits,
        // merges or disappears. Never draw a turn between ranks. Only
        // follow a single straight contour edge, including hole edges.
        size_t edges = 0;
        for (const auto &loop : island) edges += loop.size();
        if (island.size() > 1 && !reach && kind != 6 && edges <= 128 && segments.size() <= 8192) {
            using Row = std::pair<size_t, size_t>;
            std::vector<Row> rows;
            for (size_t begin = 0; begin < segments.size();) {
                size_t end = begin + 1;
                while (end < segments.size() && key(segments[end]).first == key(segments[begin]).first) ++end;
                rows.emplace_back(begin, end - begin);
                begin = end;
            }
            // FillRectilinear.cpp:1925–1939. Adjacent runs must be
            // each other's only overlapping neighbor. With disjoint
            // intervals in sorted order, checking adjacent ranks suffices.
            auto exclusive = [&](Row a, Row b) {
                auto overlaps = [&](size_t left, size_t right) {
                    const auto &p = segments[a.first + left];
                    const auto &q = segments[b.first + right];
                    return along(p.front()) < along(q.back()) && along(q.front()) < along(p.back());
                };
                for (size_t k = 0; k < a.second; ++k)
                    if (!overlaps(k,k) || (k && (overlaps(k-1,k) || overlaps(k,k-1)))) return false;
                return true;
            };
            for (size_t first = 0; first < rows.size();) {
                check_cancel(cancel);
                size_t stop = first + 1;
                while (stop < rows.size() && rows[stop].second == rows[first].second &&
                       key(segments[rows[stop].first]).first == key(segments[rows[stop-1].first]).first + 1 &&
                       exclusive(rows[stop-1], rows[stop]))
                    ++stop;
                for (size_t rank = 0; rank < rows[first].second; ++rank) {
                    C::Path64 run;
                    for (size_t j = first; j < stop; ++j) {
                        // Traverse neighboring bands in opposite sweep order.
                        const size_t row = rank % 2 ? stop - 1 - (j-first) : j;
                        auto &line = segments[rows[row].first + rank];
                        if (line.size() < 2) continue;
                        if ((j-first) % 2) std::reverse(line.begin(), line.end());
                        if (!run.empty()) {
                            const bool turn = !top && std::any_of(island.begin(), island.end(), [&](const auto &loop) {
                                return same_edge(run.back(), line.front(), loop, gap);
                            });
                            if (!turn) { store_path(result, layer, run, kind); run.clear(); }
                        }
                        run.insert(run.end(), line.begin(), line.end());
                    }
                    if (!run.empty()) store_path(result, layer, run, kind);
                }
                first = stop;
            }
            return;
        }
        // Conservative fallback for complex contours or extended bridges.
        const bool split_rows = !simple && index > 0 && kind != 6;
        if (split_rows) {
            for (auto begin = segments.begin(); begin != segments.end();) {
                auto end = begin + 1;
                while (end != segments.end() && key(*end).first == key(*begin).first) ++end;
                if (key(*begin).first % 2 != 0) {
                    std::reverse(begin, end);
                    for (auto it = begin; it != end; ++it) std::reverse(it->begin(), it->end());
                }
                begin = end;
            }
        }
        bool reverse = top && simple;
        C::Path64 run;
        long long previous = 0;
        for (auto &line : segments) {
            if (line.size() < 2) continue;
            const auto row = key(line).first;
            if (!split_rows && (bridge || connect || top) && reverse) std::reverse(line.begin(), line.end());
            if (!run.empty() && (!connect || row != previous+1 ||
                !same_edge(run.back(), line.front(), island.front(), gap))) {
                store_path(result, layer, run, kind);
                run.clear();
            }
            run.insert(run.end(), line.begin(), line.end());
            previous = row;
            reverse = !reverse;
        }
        if (!run.empty()) store_path(result, layer, run, kind);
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
    auto single_wall = [&](size_t i) { return s.solid_shells && i > 0 && i+1 == result.layers.size(); };
    auto surface = [&](size_t j) -> const Surface & {
        while (first + window.size() <= j) {
            check_cancel(cancel);
            const size_t k = first + window.size();
            const float h = float(result.layers[k].info.print_z - (k ? result.layers[k-1].info.print_z : 0.));
            auto spacing = [h](float width) { return Flow::rounded_rectangle_extrusion_spacing(width, h) * units; };
            const double wall = spacing(k ? float(single_wall(k) ? s.outer_width : s.inner_width) : float(s.first_width));
            const double solid = spacing(k ? 0.42f : float(s.first_width));
            // PerimeterGenerator.cpp:2096-2114, A1 Standard.
            const double overlap = (k == 0 || k+1 == result.layers.size() ? 0.25 : 0.15) * (wall + solid) / 2;
            window.push_back({offset(polygons(result, k, single_wall(k) ? 1 : 2), overlap - wall / 2), wall, solid});
        }
        return window[j-first];
    };
    const coord_t bridge_pitch = coord_t(Flow::bridge_extrusion_spacing(0.4f) * units);
    struct Zones {
        C::Paths64 floor, roof, solid, sparse, bridge, anchors, rim;
    };
    auto classify = [&](size_t i) {
        check_cancel(cancel);
        Zones z;
        const auto &current = surface(i);
        if (current.area.empty()) return z;
        const double base_z = i == 0 ? 0. : result.layers[i-1].info.print_z;
        auto covered = current.area;
        auto common = current.area;
        size_t above_roof = result.layers.size();
        // The build plate takes priority when top and bottom overlap.
        for (size_t j = i + 1; i > 0 && !covered.empty(); ++j) {
            if (j >= result.layers.size()) {
                covered.clear();
                break;
            }
            covered = intersect(covered, polygons(result, j, 0));
            if (j-i >= top && result.layers[j-1].info.print_z - base_z >= 1.0 - EPSILON) {
                above_roof = j;
                break;
            }
            if (!common.empty()) common = intersect(common, surface(j).area);
        }
        auto middle = i < bottom ? C::Paths64{} : covered;
        for (size_t j = 1; j <= bottom && !middle.empty(); ++j) {
            middle = intersect(middle, polygons(result, i-j, 0));
            if (j < bottom && !common.empty()) common = intersect(common, surface(i-j).area);
        }
        z.floor = C::Difference(covered, middle, C::FillRule::NonZero);
        z.roof = C::Difference(current.area, covered, C::FillRule::NonZero);
        if (middle.empty()) return z;
        // The contour above a ledge bounds its exposed roof, but the
        // continuing walls also need solid support. Project their footprint
        // only next to the ledge, before choosing Gyroid and bridge anchors.
        if (!z.roof.empty() && above_roof < result.layers.size()) {
            auto walls = C::Difference(middle, surface(above_roof).area, C::FillRule::NonZero);
            auto nearby = offset(z.roof, (s.outer_width + s.inner_width) * units);
            common = C::Difference(common, intersect(walls, nearby), C::FillRule::NonZero);
        }
        z.solid = vertical_shell(middle, common, current.solid_spacing);
        if (s.gyroid_percent) {
            // LayerRegion.cpp:621. Test area before subtracting half
            // the sparse spacing. Small islands merge with the shell.
            C::PolyTree64 tree;
            C::Clipper64 split;
            split.AddSubject(middle);
            split.AddClip(z.solid);
            if (!split.Execute(C::ClipType::Difference, C::FillRule::NonZero, tree))
                throw "Could not classify infill regions.";
            for_each_island(tree, [&](const C::Paths64 &region, double area) {
                if (area > min_area) z.sparse.insert(z.sparse.end(), region.begin(), region.end());
            });
            z.solid = C::Difference(middle, z.sparse, C::FillRule::NonZero);
        }
        return z;
    };

    // PrintObject::bridge_over_infill (3290-3347, 4210-4264). Look ahead
    // one plane so the last sparse layer can support the bridge perimeter.
    auto prepare_bridge = [&](size_t i, Zones &lower, Zones &upper) {
        if (lower.sparse.empty() || (upper.roof.empty() && upper.solid.empty())) return;
        const double pitch = surface(i+1).solid_spacing;
        auto unsupported = intersect(offset(surface(i).area, -3*pitch), lower.sparse);
        // Exclude the reach of substantial supported areas. In particular
        // a bridge on a ledge must not trigger another one just above it.
        auto support = C::Difference(surface(i).area, lower.sparse, C::FillRule::NonZero);
        support = offset(offset(support, -pitch), 4*pitch);
        unsupported = C::Difference(unsupported, support, C::FillRule::NonZero);
        if (unsupported.empty()) return;
        auto dense = C::Union(upper.roof, upper.solid, C::FillRule::NonZero);
        auto candidates = intersect(dense, unsupported);
        C::PolyTree64 tree;
        C::Clipper64 split;
        split.AddSubject(candidates);
        if (!split.Execute(C::ClipType::Union, C::FillRule::NonZero, tree))
            throw "Could not classify internal bridges.";
        C::Paths64 large;
        for_each_island(tree, [&](const C::Paths64 &region, double area) {
            if (area > 9*pitch*pitch) large.insert(large.end(), region.begin(), region.end());
        });
        if (large.empty()) return;
        upper.bridge = intersect(dense, offset(large, 4*pitch));
        upper.roof = C::Difference(upper.roof, upper.bridge, C::FillRule::NonZero);
        upper.solid = C::Difference(upper.solid, upper.bridge, C::FillRule::NonZero);

        // Sample the lower pattern before adding the support rim, as in
        // PrintObject.cpp:3536,4003. Exclude joins close to the perimeter.
        const auto &base = surface(i);
        auto anchor_area = offset(lower.sparse, -0.5 * sparse_spacing * units);
        if (!anchor_area.empty()) {
            auto anchors = gyroid_paths(result.layers[i], anchor_area, center, sparse_spacing, s.gyroid_percent, cancel);
            C::Clipper64 clip;
            clip.AddOpenSubject(anchors);
            clip.AddClip(offset(surface(i+1).area, -bridge_pitch));
            C::Paths64 closed;
            if (!clip.Execute(C::ClipType::Intersection, C::FillRule::NonZero, closed, upper.anchors))
                throw "Could not clip bridge anchors.";
        }
        auto rim = C::Difference(upper.bridge, offset(upper.bridge, -pitch), C::FillRule::NonZero);
        rim = C::Difference(intersect(rim, lower.sparse), offset(base.area, -base.solid_spacing), C::FillRule::NonZero);
        if (!rim.empty()) {
            lower.sparse = C::Difference(lower.sparse, rim, C::FillRule::NonZero);
            // The one-line rim may be open on a ledge. Follow the
            // perimeter midway between the no-overlap edge and the rim.
            const double overlap = 0.15 * (base.wall_spacing + base.solid_spacing) / 2;
            auto loops = offset(base.area, -0.5 * (base.solid_spacing + overlap));
            for (auto &loop : loops) loop.push_back(loop.front());
            C::Clipper64 clip;
            clip.AddOpenSubject(loops);
            clip.AddClip(rim);
            C::Paths64 closed;
            if (!clip.Execute(C::ClipType::Intersection, C::FillRule::NonZero, closed, lower.rim))
                throw "Could not clip bridge rim.";
        }
    };

    Zones z = classify(0);
    for (size_t i = 0; i < result.layers.size(); ++i) {
        check_cancel(cancel);
        Zones next;
        if (i+1 < result.layers.size()) {
            next = classify(i+1);
            prepare_bridge(i, z, next);
        }
        auto &layer = result.layers[i];
        const auto &current = surface(i);
        const auto solid_spacing = coord_t(current.solid_spacing);
        if (s.solid_shells) {
            const bool single = single_wall(i);
            // FillRectilinear.cpp:2871. The first layer uses its own
            // spacing and 25% overlap, already included in surface().
            auto interior = offset(current.area, -0.5 * current.solid_spacing);
            add_solid(result, i, intersect(interior, z.floor), solid_spacing, 4, cancel);
            // FillRectilinear.cpp:2834, 45% overlap after half-spacing inset.
            auto roof = single ? offset(z.roof, -0.05 * current.solid_spacing) : intersect(interior, z.roof);
            add_solid(result, i, roof, solid_spacing, 5, cancel);
            if (!z.bridge.empty()) {
                BridgeReach reach;
                if (i && !z.sparse.empty() && !z.anchors.empty()) {
                    const auto space = C::Union(z.sparse, z.bridge, C::FillRule::NonZero);
                    reach.allowed = intersect(offset(space, -0.5 * bridge_pitch),
                                              offset(z.sparse, 0.5 * bridge_pitch + 2));
                    // Use the actual underlying paths after rim clipping.
                    reach.supports = polygons(result, i-1, 3);
                    reach.reach = sparse_spacing * units * 100 / s.gyroid_percent;
                }
                add_solid(result, i, offset(z.bridge, -0.5 * bridge_pitch), bridge_pitch, 7, cancel,
                          z.anchors, reach.allowed.empty() ? nullptr : &reach);
                if (!reach.extensions.empty()) {
                    auto occupied = C::InflatePaths(reach.extensions, 0.5 * bridge_pitch,
                                                     C::JoinType::Round, C::EndType::Square);
                    z.sparse = C::Difference(z.sparse, occupied, C::FillRule::NonZero);
                }
            }
        }
        if (!z.sparse.empty()) {
            auto lines = offset(z.sparse, -0.5 * sparse_spacing * units);
            if (!lines.empty())
                for (const auto &line : gyroid_paths(layer, lines, center, sparse_spacing, s.gyroid_percent, cancel))
                    if (!line.empty()) store_path(result, layer, line, 3);
        }
        if (s.solid_shells)
            for (const auto &line : z.rim)
                if (line.size() >= 2) store_path(result, layer, line, 6);
        if (s.solid_shells && !z.solid.empty()) {
            C::PolyTree64 tree;
            C::Clipper64 split;
            split.AddSubject(z.solid);
            split.AddClip(offset(polygons(result, i, 2), -current.wall_spacing / 2));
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
        layer.info.path_count = int32_t(layer.paths.size());
        z = std::move(next);
        if (i+1 >= bottom) { window.pop_front(); ++first; }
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
            // Classic only_one_wall_top, PerimeterGenerator.cpp:1596.
            // Restrict this to the A1 shell preview and the final plane.
            auto layer_settings = s;
            if (s.solid_shells && k > 0 && k+1 == int(zs.size())) layer_settings.walls = 1;
            build_layer(result, lines[k-a], flat, zs[k], layers[k*2+1], layers[k*2+1] - layers[k*2], layer_settings);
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
double oc_volume_mm3(const OCResult *r, int32_t i, int32_t kind) {
    if (i < 0 || i >= oc_count(r) || kind < 1 || kind > 7) return -1.;
    return r->layers[i].volume_mm3[kind];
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
// Bounded groups of at most 128 endpoints. A linear search avoids
// bringing the desktop KD tree into SliceKit. Equal distances keep index order.
template<size_t N> struct NearestPoints {
    static_assert(N == 1);
    const std::vector<Vec2d> &points;
    explicit NearestPoints(const std::vector<Vec2d> &p) : points(p) {}
    template<class Filter> std::array<size_t, 1> query(Vec2d at, Filter accept) const {
        size_t best = 0;
        double distance = std::numeric_limits<double>::max();
        for (size_t i = 0; i < points.size(); ++i) if (accept(i)) {
            const double d = (points[i] - at).norm();
            if (d < distance) { best = i; distance = d; }
        }
        return {best};
    }
};
#include "ShortestPath.inc"
}

static bool plan_chain(const OCPoint *endpoints, int32_t count, OCPoint start, const OCPoint *target, OCStep *steps) {
    // Limit exponential work and storage on the preview thread.
    if (!endpoints || !steps || count < 1 || count > (target ? 64 : 8)) return false;
    auto valid = [](OCPoint p) { return std::isfinite(p.x) && std::isfinite(p.y); };
    if (!valid(start) || (target && !valid(*target)) || !std::all_of(endpoints, endpoints + 2*count, valid)) return false;
    try {
        const OrcaTravel::Vec2d anchor(start);
        const std::vector<OrcaTravel::Vec2d> points(endpoints, endpoints + 2*count);
        const std::vector<char> reversible(count, 1);
        const OrcaTravel::Vec2d finish(target ? *target : start);
        std::vector<std::pair<size_t, bool>> order;
        if (count <= 8) {
            order = OrcaTravel::chain_segments_exact(points, reversible, &anchor, target ? &finish : nullptr);
        } else {
            order = OrcaTravel::chain_nearest_next(points, reversible, anchor);
            auto backward = OrcaTravel::chain_nearest_next(points, reversible, finish);
            std::reverse(backward.begin(), backward.end());
            for (auto &step : backward) step.second = !step.second;
            auto cost = [&](const auto &candidate) {
                const auto last = candidate.back();
                return OrcaTravel::chain_travel(candidate, points, anchor) +
                       (points[2 * last.first + !last.second] - finish).norm();
            };
            if (cost(backward) < cost(order)) order.swap(backward);
        }
        for (int32_t i = 0; i < count; ++i)
            steps[i] = {int32_t(order[i].first), order[i].second};
        return true;
    } catch (...) {
        return false;
    }
}

bool oc_chain(const OCPoint *points, int32_t count, OCPoint start, OCStep *steps) {
    return plan_chain(points, count, start, nullptr, steps);
}

bool oc_chain_toward(const OCPoint *points, int32_t count, OCPoint start, OCPoint target, OCStep *steps) {
    return plan_chain(points, count, start, &target, steps);
}
