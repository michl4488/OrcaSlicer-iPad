// AGPL v3. Offline validation only, no machine commands.
#include "A1Inputs.hpp"
#include "LocalesUtils.hpp"
#include "MaterialType.hpp"
#include <cmath>
#include <stdexcept>
#include <string_view>

namespace iPadOrca {
A1Inputs read_a1_inputs(const Settings &values)
{
    auto number = [&](const char *key, double low, double high, bool percent = false) {
        std::string_view text = values.at(key);
        if (percent) {
            if (text.empty() || text.back() != '%') throw std::invalid_argument(key);
            text.remove_suffix(1);
        }
        double value = 0;
        if (!Slic3r::try_parse_double_decimal_point(text, value) || value < low || value > high)
            throw std::invalid_argument(key);
        return value;
    };
    auto temperature = [&](const char *key, int low, int high) {
        const double value = number(key, low, high);
        if (std::trunc(value) != value) throw std::invalid_argument(key);
        return int(value);
    };
    const auto &material = values.at("filament_type");
    int low = 0, high = 0;
    if (material != "PLA" || !Slic3r::MaterialType::get_temperature_range(material, low, high))
        throw std::invalid_argument("filament_type");
    const int minimum = temperature("nozzle_temperature_range_low", low, high);
    const int maximum = temperature("nozzle_temperature_range_high", minimum, high);
    if (values.at("curr_bed_type") != "Textured PEI Plate" ||
        values.at("sparse_infill_pattern") != "gyroid" || values.at("enable_support") != "0" ||
        values.at("enable_prime_tower") != "0" || values.at("raft_layers") != "0")
        throw std::invalid_argument("Unsupported plate or process");
    const double nozzle = number("nozzle_diameter", .4, .4);
    const double min_h = number("min_layer_height", .08, .08);
    const double max_h = number("max_layer_height", .28, .28);
    return {nozzle, number("layer_height", min_h, max_h), number("initial_layer_print_height", min_h, max_h),
            number("sparse_infill_density", 15, 15, true) / 100.,
            number("filament_diameter", 1.75, 1.75), number("filament_flow_ratio", .98, .98),
            number("filament_max_volumetric_speed", 21, 21),
            temperature("nozzle_temperature_initial_layer", minimum, maximum),
            temperature("nozzle_temperature", minimum, maximum),
            temperature("textured_plate_temp_initial_layer", 65, 65),
            temperature("textured_plate_temp", 65, 65)};
}
}
