// Feed the same parameters as the pinned Eigen implementation into the
// mobile implementation. Emit one line per wave in pattern coordinates.
#include "Gyroid.hpp"
#include <cstdio>

int main() {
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
