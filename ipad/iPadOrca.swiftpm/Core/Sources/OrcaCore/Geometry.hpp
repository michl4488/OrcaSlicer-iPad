// AGPL v3. Narrow value types for the OrcaSlicer code in Orca.inc.
// No GUI, Eigen, Boost, TBB or runtime loading in this build.
#pragma once
#include <algorithm>
#include <array>
#include <cassert>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <memory>
#include <mutex>
#include <stdexcept>
#include <utility>
#include <vector>

namespace Slic3r {
using std::abs;
using std::size_t;
using coord_t = int64_t;
using coordf_t = double;
constexpr double EPSILON = 1e-4;
constexpr double SCALING_FACTOR = 1e-6;
constexpr double PI = 3.141592653589793238;

struct SlicingParameters {
    double first_object_layer_height, min_layer_height, max_layer_height, object_height;
    double object_shrinkage_compensation_z = 1;
    bool first_object_layer_height_fixed() const { return true; } // no raft
    double object_print_z_height() const { return object_height; }
};

struct Fill {
    static coord_t _adjust_solid_spacing(coord_t width, coord_t distance);
};

struct FlowErrorNegativeFlow {};
struct Flow {
    float m_width, m_height;
    bool m_bridge = false;
    double mm3_per_mm() const;
    static float bridge_extrusion_spacing(float dmr);
    static float rounded_rectangle_extrusion_spacing(float width, float height);
};
struct FlowErrorNegativeSpacing {};

template<class T> struct Vec3 {
    std::array<T, 3> data{};
    static Vec3 Zero() { return {}; }
    T operator[](int i) const { return data[i]; }
    T operator()(int i) const { return data[i]; }
    T x() const { return data[0]; }
    T y() const { return data[1]; }
    T z() const { return data[2]; }
    T maxCoeff() const { return *std::max_element(data.begin(), data.end()); }
    template<class U> Vec3<U> cast() const { return {{U(x()), U(y()), U(z())}}; }
    Vec3 operator-(Vec3 b) const { return {{x()-b.x(), y()-b.y(), z()-b.z()}}; }
    Vec3 cross(Vec3 b) const {
        return {{y()*b.z()-z()*b.y(), z()*b.x()-x()*b.z(), x()*b.y()-y()*b.x()}};
    }
    T dot(Vec3 b) const { return x()*b.x()+y()*b.y()+z()*b.z(); }
    T norm() const { return std::sqrt(dot(*this)); }
    void operator/=(T scale) { for (auto &v : data) v /= scale; }
};
using Vec3i32 = Vec3<int32_t>;
using Vec3d = Vec3<double>;
using Vec3f = Vec3<float>;
using stl_vertex = Vec3f;
using stl_triangle_vertex_indices = Vec3i32;

struct Transform3d { // vertices are already in local model space
    Vec3d operator*(Vec3d v) const { return v; }
};
struct indexed_triangle_set {
    std::vector<Vec3f> vertices;
    std::vector<Vec3i32> indices;
};
struct Point {
    coord_t u{}, v{};
    coord_t &x() { return u; }
    coord_t &y() { return v; }
    bool operator==(const Point &b) const { return u == b.u && v == b.v; }
    bool operator!=(const Point &b) const { return !(*this == b); }
};
struct Line { Point a, b; };
using Points = std::vector<Point>;
using Polygons = std::vector<Points>;
inline double length(const Points &points) {
    double sum = 0;
    for (size_t i = 1; i < points.size(); ++i)
        sum += std::hypot(points[i].u-points[i-1].u, points[i].v-points[i-1].v);
    return sum;
}

// Convert upstream assumptions into a recoverable error for imported files,
// including Release builds. Keep this override confined to the source excerpt.
#pragma push_macro("assert")
#undef assert
#define assert(expr) do { if (!(expr)) throw std::domain_error("Invalid geometry"); } while (false)
#include "Orca.inc"
#pragma pop_macro("assert")
} // namespace Slic3r
