// Tests for whole upstream files linked from the standalone archive.
#include "GCode/PchipInterpolatorHelper.hpp"
#include "MaterialType.hpp"
#include <cmath>
#include <cstdio>
#include <stdexcept>

int main()
{
    // These are table bounds, not temperatures to send to a printer.
    int low = 0, high = 0;
    if (!Slic3r::MaterialType::get_temperature_range("PLA", low, high) ||
        low != 180 || high != 240 || Slic3r::MaterialType::find("unknown-test-material")) {
        std::fputs("Unexpected upstream material lookup\n", stderr);
        return 1;
    }
    // A peak has zero intermediate slope. Hermite interpolation at 0.5
    // gives 0.625. Check sorting and both out-of-range clamps as well.
    PchipInterpolatorHelper curve({2, 0, 1}, {0, 0, 1});
    const double midpoint = curve.interpolate(0.5);
    if (!std::isfinite(midpoint) || std::abs(midpoint - 0.625) > 1e-12 ||
        curve.interpolate(-1) != 0 || curve.interpolate(3) != 0) {
        std::fputs("Unexpected upstream interpolation\n", stderr);
        return 1;
    }
    try {
        curve.setData({0, 1}, {0});
    } catch (const std::invalid_argument &) {
        return 0;
    }
    std::fputs("Expected rejection of unmatched samples\n", stderr);
    return 1;
}
