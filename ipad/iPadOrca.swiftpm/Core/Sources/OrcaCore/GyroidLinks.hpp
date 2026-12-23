// AGPL v3. Mobile subset of FillBase.cpp:1591-1721, 1744-1980.
// Join adjacent ends along the same clipping contour, shortest arc first.
// No direct chords across corners, no closed chains, no machine moves.
#pragma once
#include <clipper2/clipper.h>
#include <numeric>

namespace GyroidLinks {
using namespace Clipper2Lib;

inline double distance(Point64 a, Point64 b) { return std::sqrt(DistanceSqr(a, b)); }

// Ignore 1.7 spacings at each end when testing candidate arcs against
// the waves. Keep the original points for output.
inline Paths64 trimmed(const Paths64 &lines, double amount) {
    Paths64 result;
    for (const auto &line : lines) {
        const double length = Length(line, false);
        if (length <= 2 * amount) continue;
        auto &out = result.emplace_back();
        double pos = 0;
        for (size_t i = 1; i < line.size(); ++i) {
            const auto a = line[i-1], b = line[i];
            const double d = distance(a, b);
            if (d > 0 && pos + d > amount && pos < length - amount) {
                auto at = [&](double s) {
                    const double t = (s - pos) / d;
                    return Point64(a.x + t * (b.x-a.x), a.y + t * (b.y-a.y));
                };
                if (out.empty()) out.push_back(at(amount));
                out.push_back(pos + d <= length - amount ? b : at(length - amount));
            }
            pos += d;
        }
    }
    return result;
}

inline bool blocked(const Path64 &arc, const Paths64 &waves, double radius) {
    auto near = [radius](Point64 p, Point64 a, Point64 b) {
        return DistanceSqr(p, GetClosestPointOnSegment(p, a, b)) <= radius * radius;
    };
    for (size_t i = 1; i < arc.size(); ++i) {
        const auto a = arc[i-1], b = arc[i];
        const double left = std::min(a.x,b.x)-radius, right = std::max(a.x,b.x)+radius;
        const double low = std::min(a.y,b.y)-radius, high = std::max(a.y,b.y)+radius;
        for (const auto &line : waves)
            for (size_t j = 1; j < line.size(); ++j) {
                const auto p = line[j-1], q = line[j];
                if (std::max(p.x,q.x) < left || std::min(p.x,q.x) > right ||
                    std::max(p.y,q.y) < low || std::min(p.y,q.y) > high) continue;
                if (SegmentsIntersect(a,b,p,q) || near(p,a,b) || near(q,a,b) ||
                    near(a,p,q) || near(b,p,q)) return true;
            }
    }
    return false;
}

inline void connect(Paths64 &lines, const Paths64 &boundary, double spacing) {
    // Limit the unindexed intersection search. Larger layers retain their
    // clipped waves. Each contour edge belongs to at most one candidate arc.
    size_t edges = 0, points = 0;
    for (const auto &loop : boundary) edges += loop.size();
    for (const auto &line : lines) points += line.size();
    if (lines.empty() || (edges + 2 * lines.size()) * points > 2000000) return;

    struct End { size_t id, edge; double offset; };
    struct Arc { size_t from, to; Path64 path; double length; };
    std::vector<Arc> arcs;
    auto endpoint = [&](size_t id) { return id % 2 ? lines[id/2].back() : lines[id/2].front(); };
    std::vector<bool> assigned(2*lines.size());
    for (const auto &loop : boundary) {
        std::vector<End> ends;
        for (size_t i = 0; i < loop.size(); ++i) {
            auto a = loop[i], b = loop[(i+1) % loop.size()];
            for (size_t id = 0; id < assigned.size(); ++id) {
                if (assigned[id]) continue;
                auto p = endpoint(id);
                if (DistanceSqr(p, GetClosestPointOnSegment(p, a, b)) <= 4) {
                    ends.push_back({id, i, DistanceSqr(a,p)});
                    assigned[id] = true;
                }
            }
        }
        if (ends.size() < 2) continue;
        std::stable_sort(ends.begin(), ends.end(), [](const End &a, const End &b) {
            return a.edge == b.edge ? a.offset < b.offset : a.edge < b.edge;
        });
        for (size_t i = 0; i < ends.size(); ++i) {
            const auto a = ends[i], b = ends[(i+1) % ends.size()];
            Path64 path{endpoint(a.id)};
            const auto stop = b.edge + (i+1 == ends.size() ? loop.size() : 0);
            for (size_t j = a.edge+1; j <= stop; ++j) {
                auto corner = loop[j % loop.size()];
                if (corner != path.back() && corner != endpoint(b.id)) path.push_back(corner);
            }
            path.push_back(endpoint(b.id));
            const double length = Length(path, false);
            if (length > 0) arcs.push_back({a.id,b.id,std::move(path),length});
        }
    }
    std::stable_sort(arcs.begin(), arcs.end(), [](const Arc &a, const Arc &b) { return a.length < b.length; });
    const auto obstacles = trimmed(lines, 1.7 * spacing);
    std::vector<size_t> parent(lines.size());
    std::iota(parent.begin(), parent.end(), 0);
    auto root = [&](size_t k) {
        while (parent[k] != k) k = parent[k];
        return k;
    };
    std::vector<bool> used(2*lines.size());
    for (const auto &arc : arcs) {
        // A1 Standard, infill_anchor_max = 20 mm. Scale is 1e6 units/mm.
        if (arc.length >= 20e6 || used[arc.from] || used[arc.to]) continue;
        const size_t i = root(arc.from/2), j = root(arc.to/2);
        if (i == j || blocked(arc.path, obstacles, 0.8 * spacing)) continue;
        auto &a = lines[i], &b = lines[j];
        if (a.front() == arc.path.front()) std::reverse(a.begin(), a.end());
        if (b.back() == arc.path.back()) std::reverse(b.begin(), b.end());
        a.insert(a.end(), arc.path.begin()+1, arc.path.end()-1);
        a.insert(a.end(), b.begin(), b.end());
        b.clear();
        used[arc.from] = used[arc.to] = true;
        parent[j] = i;
    }

    // Limited anchors (FillBase.cpp:736, 2064). Prefer the longer free
    // side and reserve half a spacing where two hooks could meet.
    for (auto it = arcs.rbegin(); it != arcs.rend(); ++it) {
        const auto &arc = *it;
        if (used[arc.from] && used[arc.to]) continue;
        const double available = (arc.length - 0.5 * spacing) /
                                 (used[arc.from] || used[arc.to] ? 1 : 2);
        if (available < 100) continue;
        for (bool reverse : {false, true}) {
            const size_t id = reverse ? arc.to : arc.from;
            if (used[id]) continue;
            auto at = [&](size_t i) { return arc.path[reverse ? arc.path.size()-1-i : i]; };
            Path64 hook{at(0)};
            double left = std::min(4 * spacing, available); // infill_anchor = 400%
            for (size_t i = 1; i < arc.path.size() && left > 0; ++i) {
                const auto a = at(i-1), b = at(i);
                const double d = distance(a,b);
                if (d > left)
                    hook.emplace_back(a.x + (b.x-a.x)*left/d, a.y + (b.y-a.y)*left/d);
                else
                    hook.push_back(b);
                left -= d;
            }
            if (blocked(hook, obstacles, 0.8 * spacing)) continue;
            auto &line = lines[root(id/2)];
            if (line.front() == hook.front()) std::reverse(line.begin(), line.end());
            line.insert(line.end(), hook.begin()+1, hook.end());
            used[id] = true;
        }
    }
}
} // namespace GyroidLinks
