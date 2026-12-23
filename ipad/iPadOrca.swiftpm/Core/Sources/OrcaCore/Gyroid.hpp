// AGPL v3. Minimal value types for the pinned standard Gyroid routines.
// No Eigen, printer control, adaptive fields or optimized Gyroid.
#pragma once
#include <algorithm>
#include <cassert>
#include <cmath>
#include <cstdint>
#include <limits>
#include <utility>
#include <vector>

namespace OrcaGyroid {
using coord_t = int64_t;
constexpr double EPSILON = 1e-4;
constexpr double units = 1e6;
inline double scale_(double mm) { return mm * units; }
template<class T> T unscale(double n) { return T(n / units); }

template<class T> struct XY {
    T values[2];
    XY(T x, T y) : values{x, y} {}
    T x() const { return values[0]; }
    T y() const { return values[1]; }
    T operator()(int i) const { return values[i]; }
    T &operator()(int i) { return values[i]; }
    XY operator-(XY b) const { return {x()-b.x(), y()-b.y()}; }
    XY operator*(T k) const { return {x()*k, y()*k}; }
    XY operator/(T k) const { return {x()/k, y()/k}; }
    template<class U> XY<U> cast() const { return {U(x()), U(y())}; }
};
using Vec2d = XY<double>;
using Point = XY<coord_t>;
inline double cross2(Vec2d a, Vec2d b) { return a.x()*b.y()-a.y()*b.x(); }
struct BoundingBox { Point min, max; };
struct Polyline {
    std::vector<Point> points;
    void translate(Point delta) {
        for (auto &p : points) {
            p(0) += delta.x();
            p(1) += delta.y();
        }
    }
};
using Polylines = std::vector<Polyline>;
#include "Gyroid.inc"

// PrintObject.cpp centers the mesh in XY. Keep this origin fixed even
// when the section narrows or splits. The A1 45 degree angle cancels
// FillGyroid::CorrectionAngle, so no additional rotation is needed.
inline Polylines waves(BoundingBox box, Point center, double print_z, double spacing, unsigned percent) {
    if (!percent) return {};
    if (percent > 40 || spacing < 0.3 || spacing > 0.6 || !std::isfinite(spacing))
        throw "Unsupported Gyroid preview parameters.";
    const double adjusted = (percent / 100.) * FillGyroid::DensityAdjust;
    // FillGyroid.cpp:334-338, applied in object space before padding.
    const coord_t distance = coord_t(scale_(spacing) / adjusted);
    const coord_t period = coord_t(2 * M_PI * distance);
    const Point aligned = align_to_grid(box.min - center, Point(period, period));
    const coord_t shift = coord_t(10 * scale_(spacing));
    const coord_t margin = coord_t(scale_(spacing));
    box.min = box.min - Point(margin, margin);
    box.max = box.max - Point(-margin, -margin);
    return make_gyroid_waves(scale_(print_z), adjusted, spacing, box, aligned - Point(shift-center.x(), shift-center.y()));
}
} // namespace OrcaGyroid
