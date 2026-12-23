// Feed the same parameters as the pinned Eigen implementation into the
// mobile implementation. Emit one line per wave in pattern coordinates.
#include "Gyroid.hpp"
#include "GyroidLinks.hpp"
#include <cstdio>

// Synthetic boundaries isolate arc selection from the wave generator.
static void check_links() {
    using namespace Clipper2Lib;
    const Paths64 box{{{0,0},{10000,0},{10000,10000},{0,10000}}};
    Paths64 waves{{{0,2000},{10000,2000}},{{10000,8000},{0,8000}}};
    GyroidLinks::connect(waves, box, 400);
    // Join once. The second side must stay open with two 4-spacing hooks.
    size_t count = 0;
    for (const auto &line : waves) if (!line.empty()) {
        ++count;
        assert(line.front() != line.back());
        assert(Length(line, false) == 29200);
    }
    assert(count == 1);

    // Nearby but disjoint contours must never be joined.
    Paths64 islands = box;
    islands.push_back({{11000,0},{21000,0},{21000,10000},{11000,10000}});
    Paths64 separate{{{0,2000},{10000,2000}},{{11000,2000},{21000,2000}}};
    GyroidLinks::connect(separate, islands, 400);
    assert(!separate[0].empty() && !separate[1].empty());
    for (auto p : separate[0]) assert(p.x <= 10000);
    for (auto p : separate[1]) assert(p.x >= 11000);

    // The clipping pass must keep a passing strand clear of a new link.
    const Paths64 obstacles{{{100,2000},{100,6000}}};
    assert(GyroidLinks::blocked({{0,0},{0,9000}}, obstacles, 320));
    assert(!GyroidLinks::blocked({{500,0},{500,9000}}, obstacles, 320));
    Paths64 large(1100, {{0,2000},{10000,2000}});
    const auto original = large;
    GyroidLinks::connect(large, box, 400);
    assert(large == original);
}

int main() {
    check_links();
    using namespace OrcaGyroid;
    double density, spacing, height;
    while (std::scanf("%lf %lf %lf", &density, &spacing, &height) == 3) {
        const double scale = scale_(spacing) / (density * FillGyroid::DensityAdjust);
        const double tolerance = std::min(spacing / 2, FillGyroid::PatternTolerance) / unscale<double>(scale);
        const double phase = scale_(height) / scale;
        const double s = std::sin(phase), c = std::cos(phase);
        const bool vertical = std::abs(s) <= std::abs(c);
        for (bool flip : {!vertical, vertical}) {
            const auto wave = make_one_period(scale, c, s, vertical, flip, tolerance);
            std::printf("%d", int(vertical));
            for (const auto &p : wave)
                std::printf(" %.12g %.12g", p.x(), p.y());
            std::puts("");
        }
    }
}
