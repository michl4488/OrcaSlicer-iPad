// Keep the bridge checks active in CMake Release builds.
#ifdef NDEBUG
#undef NDEBUG
#endif
#include "OrcaCore.h"
#include <cassert>
#include <cmath>
#include <initializer_list>
#include <limits>

static int polls;
static bool interrupt() { return ++polls >= 6; }

int main() {
    OCPoint ends[]{{10,0},{9,0},{4,0},{1,0}};
    OCStep steps[2]{};
    assert(oc_chain(ends, 2, {0,0}, steps));
    assert(steps[0].index == 1 && steps[0].reversed && steps[1].index == 0 && steps[1].reversed);
    assert(!oc_chain(nullptr, 2, {0,0}, steps) && !oc_chain(ends, 2, {0,0}, nullptr));
    assert(!oc_chain(ends, 0, {0,0}, steps) && !oc_chain(ends, 9, {0,0}, steps));
    // Keeping the near end for the final link changes the best order.
    OCPoint returns[]{{1,0},{10,0},{3,0},{4,0}};
    assert(oc_chain_toward(returns,2,{0,0},{0,0},steps));
    double route = 0, x = 0;
    for (auto step : steps) {
        route += std::abs(returns[2 * step.index + step.reversed].x - x);
        x = returns[2 * step.index + !step.reversed].x;
    }
    assert(route + x == 10);
    assert(!oc_chain_toward(ends,65,{0,0},{0,0},steps));
    assert(!oc_chain_toward(ends,2,{0,0},{NAN,0},steps));
    assert(oc_chain(ends, 2, {10,0}, steps));
    assert(oc_chain(ends, 2, {0,0}, steps));
    ends[0].x = std::numeric_limits<float>::infinity();
    assert(!oc_chain(ends, 2, {0,0}, steps) && steps[0].index == 1);
    const OCVertex a{0,0,0}, b{20,0,0}, c{20,20,0}, d{0,20,0}, tip{10,10,20};
    OCVertex v[]{a,c,b, a,d,c, a,b,tip, b,c,tip, c,d,tip, d,a,tip};
    OCSettings settings{.20,.20,.08,.28,.42,.45,.50,2,false,true,true,15,true};
    const char *why = nullptr;
    assert(!oc_slice(v,18,settings,interrupt,&why) && why && polls == 6);
    assert(!oc_slice(nullptr,18,settings,nullptr,&why) && why);
    assert(!oc_slice(v,17,settings,nullptr,&why) && why);
    assert(!oc_slice(v,18,settings,nullptr,nullptr));
    // The A1 fill paths assume a 0.50 mm first width and the 0.4 nozzle
    // layer limits, including the Precise Z adjustment.
    for (auto field : {&OCSettings::first_width, &OCSettings::min_height, &OCSettings::max_height}) {
        auto mismatch = settings;
        mismatch.*field += .01;
        assert(!oc_slice(v,18,mismatch,nullptr,&why) && why);
        mismatch.solid_shells = false;
        mismatch.gyroid_percent = 0;
        auto *walls = oc_slice(v,18,mismatch,nullptr,&why);
        assert(walls && !why);
        oc_destroy(walls);
    }
    auto *r = oc_slice(v,18,settings,nullptr,&why);
    assert(r && !why && oc_count(r)==100);
    assert(oc_volume_mm3(nullptr,0,1) < 0 && oc_volume_mm3(r,100,1) < 0);
    assert(oc_volume_mm3(r,0,0) < 0 && oc_volume_mm3(r,0,8) < 0);
    assert(oc_volume_mm3(r,0,7) == 0 && oc_volume_mm3(r,68,7) > 0);
    assert(std::abs(oc_layer(r,49).area - 102.01) < .0001);
    assert(oc_path(r,0,0).count==4);
    // Pyramid cross section is 19.9 mm. Only the walls shrink by 0.075 per side.
    assert(std::abs(oc_layer(r,0).area - 19.9 * 19.9) < .0001);
    assert(std::abs(oc_layer(r,0).wall_length_mm - 4 * (19.25 + 18.25)) < .0001);
    assert(oc_path(r,0,3).kind == 4 && oc_path(r,0,3).count > 2);
    assert(oc_path(r,49,3).kind == 3 && oc_path(r,49,3).count >= 2);
    // Last mixed layer and first fully dense layer of the A1 pyramid.
    assert(oc_path(r,67,3).kind == 3 && oc_path(r,67,4).kind == 6);
    auto ring = oc_path(r,67,4);
    assert(ring.count >= 4 && ring.points[0].x == ring.points[ring.count-1].x &&
           ring.points[0].y == ring.points[ring.count-1].y);
    assert(oc_path(r,68,3).kind == 7 && oc_path(r,87,3).kind == 6);
    assert(oc_layer(r,88).path_count == 3);
    // A reduced outer wall fits on the 0.50 mm square, but not the 0.30 mm tip.
    assert(oc_path(r,97,1).kind == 1 && oc_layer(r,97).path_count == 2);
    assert(std::abs(oc_layer(r,97).wall_length_mm - 0.48592) < .00001);
    assert(oc_layer(r,98).wall_length_mm == 0);
    assert(!oc_path(r,0,-1).points && !oc_path(r,-1,0).points);
    assert(!oc_path(r,99,1).points && !oc_path(r,100,0).points);
    oc_destroy(r);
    oc_destroy(nullptr);
    v[0].x = std::numeric_limits<float>::quiet_NaN();
    assert(!oc_slice(v,18,settings,nullptr,&why) && why);
}
