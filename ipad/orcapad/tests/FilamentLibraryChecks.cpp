// SPDX-License-Identifier: AGPL-3.0-only
// Exercise the packaged filament catalog and the effective engine values without printing.
#include "orca_bridge.h"
#include "nlohmann/json.hpp"
#include <iostream>
#include <memory>
#include <stdexcept>
#include <string>

static void check(orca_result result)
{
    const auto code = result.code;
    const std::string message(result.diagnostic.data ? result.diagnostic.data : "");
    orca_result_dispose(&result);
    if (code != ORCA_STATUS_OK) throw std::runtime_error("Bridge error " + message);
}

int main(int argc, char **argv)
try {
    if (argc != 3) return 2;
    check(orca_engine_set_resources_dir(argv[1]));
    orca_presets *bundle = nullptr;
    check(orca_presets_new(argv[2], &bundle));
    std::unique_ptr<orca_presets, decltype(&orca_presets_free)> owner(bundle, orca_presets_free);
    const char *pom = "Generic POM @System";
    for (bool bambu : {false, true}) {
        const char *machine = bambu ? "Bambu Lab A1 0.4 nozzle" : "Prusa MK4 0.4 nozzle";
        const char *process = bambu ? "0.20mm Standard @BBL A1" : "0.20mm Standard @MK4";
        const char *pla = bambu ? "Bambu PLA Basic @BBL A1" : "Generic PLA @Prusa MK4";
        check(orca_presets_select(bundle, machine, pla, process));
        auto resolved = [&]() {
            orca_owned_string text{};
            check(orca_presets_resolved_config(bundle, &text));
            const std::string json(text.data);
            orca_owned_string_dispose(&text);
            return nlohmann::json::parse(json);
        };
        const auto original = resolved();
        int32_t count = 0;
        check(orca_presets_list_count(bundle, 1, &count));
        int found = 0;
        for (int32_t i = 0; i < count; ++i) {
            orca_preset_entry entry{};
            check(orca_presets_list_entry(bundle, 1, i, &entry));
            const std::string name(entry.name.data);
            const bool usable = entry.compatible && entry.origin == ORCA_PRESET_ORIGIN_SYSTEM;
            orca_preset_entry_dispose(&entry);
            if (name == "fdm_filament_pom") throw std::runtime_error("Base must not be selectable");
            if (name == pom) {
                if (!usable) throw std::runtime_error("System profile unavailable");
                ++found;
            }
        }
        if (found != 1) throw std::runtime_error("Generic POM entries: " + std::to_string(found));
        check(orca_presets_select(bundle, machine, pom, process));
        const auto config = resolved();
        if (config.at("filament_settings_id") != "\"Generic POM @System\"" ||
            config.at("printer_settings_id") != machine || config.at("print_settings_id") != process ||
            config.at("filament_type") != "POM" || config.at("filament_density") != "1.42" ||
            config.at("nozzle_temperature") != "230" || config.at("nozzle_temperature_initial_layer") != "230" ||
            config.at("textured_plate_temp") != "100" || config.at("textured_plate_temp_initial_layer") != "100" ||
            config.at("temperature_vitrification") != "150" || config.at("filament_max_volumetric_speed") != "4" ||
            config.at("filament_diameter") != "1.75" || config.at("filament_flow_ratio") != "1")
            throw std::runtime_error("Wrong resolved POM configuration");
        check(orca_presets_select(bundle, machine, pla, process));
        if (resolved() != original) throw std::runtime_error("PLA changed");
        std::cout << machine << " POM selection, inherited values and PLA restoration passed\n";
    }
    return 0;
} catch (const std::exception &error) {
    std::cerr << error.what() << '\n';
    return 1;
}
