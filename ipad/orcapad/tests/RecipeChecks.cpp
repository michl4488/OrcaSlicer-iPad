// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. Exercise the pinned host bridge without slicing.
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
    if (code != ORCA_STATUS_OK)
        throw std::runtime_error("Bridge error " + std::to_string(code) + " " + message);
}

int main(int argc, char **argv)
{
    if (argc != 3)
        return 2;
    try {
        check(orca_engine_set_resources_dir(argv[1]));
        orca_presets *bundle = nullptr;
        check(orca_presets_new(argv[2], &bundle));
        std::unique_ptr<orca_presets, decltype(&orca_presets_free)> owner(bundle, orca_presets_free);
        constexpr auto a1 = "Bambu Lab A1 0.4 nozzle";
        constexpr auto pla_a1 = "Bambu PLA Basic @BBL A1";
        constexpr auto pla_mk4 = "Generic PLA @Prusa MK4";
        constexpr auto standard_a1 = "0.20mm Standard @BBL A1";
        constexpr auto standard_mk4 = "0.20mm Standard @MK4";
        constexpr auto mk4 = "Prusa MK4 0.4 nozzle";
        auto dump = [&](int kind, bool edited) {
            orca_owned_string text{};
            check(orca_presets_config_dump(bundle, kind, edited, &text));
            const std::string result(text.data);
            orca_owned_string_dispose(&text);
            return result;
        };
        auto plate = [&]() {
            orca_bed_type_state state{};
            check(orca_presets_bed_type(bundle, &state));
            return state.current;
        };
        check(orca_presets_select(bundle, a1, pla_a1, standard_a1));
        const auto unedited = dump(2, false);
        check(orca_presets_select(bundle, mk4, pla_mk4, standard_mk4));
        const auto mk4plate = plate();
        check(ipad_orca_select_recipe(bundle, a1, pla_a1, standard_a1, 4, "gyroid", "15%", "0", "0"));
        const auto active = dump(2, true);
        if (plate() != 4 || dump(2, false) != unedited ||
            active.find("\"sparse_infill_pattern\":\"gyroid\"") == std::string::npos ||
            active.find("\"sparse_infill_density\":\"15%\"") == std::string::npos ||
            active.find("\"enable_support\":\"0\"") == std::string::npos ||
            active.find("\"enable_prime_tower\":\"0\"") == std::string::npos)
            throw std::runtime_error("A1 recipe readback");
        auto resolved = [&]() {
            orca_owned_string text{};
            check(orca_presets_resolved_config(bundle, &text));
            const std::string json(text.data);
            orca_owned_string_dispose(&text);
            return nlohmann::json::parse(json);
        };
        auto verify = [&](bool bambu, const char *bed, const char *pattern) {
            const auto config = resolved();
            const std::string expected[] = {bambu ? a1 : mk4, bambu ? pla_a1 : pla_mk4,
                                            bambu ? standard_a1 : standard_mk4};
            for (int kind = 0; kind < 3; ++kind) {
                orca_owned_string name{};
                check(orca_presets_current(bundle, kind, &name));
                const std::string actual(name.data);
                orca_owned_string_dispose(&name);
                if (actual != expected[kind])
                    throw std::runtime_error("Wrong selected profile: " + actual);
            }
            if (config.at("printer_settings_id") != expected[0] ||
                config.at("filament_settings_id") != "\"" + expected[1] + "\"" ||
                config.at("print_settings_id") != expected[2] ||
                config.at("nozzle_diameter") != "0.4" || config.at("layer_height") != "0.2" ||
                config.at("curr_bed_type") != bed || config.at("sparse_infill_pattern") != pattern ||
                config.at("filament_type") != "PLA" || config.at("nozzle_temperature") != "220" ||
                config.at("textured_plate_temp") != (bambu ? "65" : "60") ||
                config.at("printable_height") != (bambu ? "256" : "220") ||
                config.at("printable_area") != (bambu ? "0x0,256x0,256x256,0x256" : "0x0,250x0,250x210,0x210"))
                throw std::runtime_error("Wrong resolved printer, material or process settings");
        };
        verify(true, "Textured PEI Plate", "gyroid");
        const auto before = resolved();
        const auto machine = dump(0, true), filament = dump(1, true);
        auto reject = [&](orca_result result) {
            const bool failed = result.code != ORCA_STATUS_OK;
            orca_result_dispose(&result);
            if (!failed || dump(0, true) != machine || dump(1, true) != filament ||
                dump(2, true) != active || plate() != 4)
                throw std::runtime_error("Bad recipe accepted or altered current settings");
        };
        reject(ipad_orca_restore_presets(bundle, mk4, pla_a1, standard_mk4));
        reject(ipad_orca_restore_presets(bundle, mk4, pla_mk4, standard_a1));
        reject(ipad_orca_restore_presets(bundle, "Missing printer", pla_mk4, standard_mk4));
        if (resolved() != before) throw std::runtime_error("Rejected restore changed resolved settings");
        reject(ipad_orca_select_recipe(bundle, mk4, pla_a1, standard_mk4, mk4plate, "grid", "10%", "1", "0"));
        reject(ipad_orca_select_recipe(bundle, mk4, pla_mk4, standard_a1, mk4plate, "grid", "10%", "1", "0"));
        reject(ipad_orca_select_recipe(bundle, mk4, pla_mk4, standard_mk4, 100, "grid", "10%", "1", "0"));
        reject(ipad_orca_select_recipe(bundle, mk4, pla_mk4, standard_mk4, mk4plate, "unknown", "5%", "1", "0"));
        reject(ipad_orca_select_recipe(bundle, mk4, pla_mk4, standard_mk4, mk4plate, "grid", "150%", "0", "0"));
        reject(ipad_orca_select_recipe(bundle, mk4, pla_mk4, standard_mk4, mk4plate, "grid", "5%", "1", "bad"));
        check(ipad_orca_select_recipe(bundle, mk4, pla_mk4, standard_mk4, mk4plate, "grid", "10%", "1", "0"));
        if (plate() != mk4plate || dump(2, true).find("\"sparse_infill_density\":\"10%\"") == std::string::npos)
            throw std::runtime_error("MK4 recipe readback");
        verify(false, "High Temp Plate", "grid");
        // Fresh bundle per launch. Restore the names and remembered bed only.
        // Unsaved infill overrides must not leak into a later session.
        for (const bool bambu : {false, true}) {
            owner.reset();
            bundle = nullptr;
            check(orca_presets_new(argv[2], &bundle));
            owner.reset(bundle);
            if (bambu) {
                check(ipad_orca_restore_presets(bundle, a1, pla_a1, standard_a1));
                check(orca_presets_set_bed_type(bundle, 4));
                verify(true, "Textured PEI Plate", "grid");
            } else {
                check(ipad_orca_restore_presets(bundle, mk4, pla_mk4, standard_mk4));
                verify(false, "High Temp Plate", "crosshatch");
            }
        }
        std::cout << "A1 and MK4 names, inherited settings, fresh bundles and atomic rejection passed.\n";
    } catch (const std::exception &error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
