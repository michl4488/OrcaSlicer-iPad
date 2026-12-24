// AGPL v3. Numeric inputs for the single-material host reference.
#pragma once
#include <map>
#include <string>

namespace iPadOrca {
using Settings = std::map<std::string, std::string>;
struct A1Inputs {
    double nozzle, height, first_height, density_fraction;
    double filament_diameter, flow_ratio, max_mm3_s;
    int nozzle_first, nozzle_rest, bed_first, bed_rest;
};
// Requires the resolved A1 Standard subset. Throws on missing or invalid data.
A1Inputs read_a1_inputs(const Settings &values);
}
