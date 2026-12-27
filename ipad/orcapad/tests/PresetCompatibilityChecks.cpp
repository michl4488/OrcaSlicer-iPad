// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. Exercise the pinned host bridge without slicing.
#include "orca_bridge.h"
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

static void check_pair(orca_presets *bundle, int32_t kind, const char *allowed, const char *blocked)
{
    int32_t count = 0;
    check(orca_presets_list_count(bundle, kind, &count));
    bool found_allowed = false, found_blocked = false;
    for (int32_t i = 0; i < count; ++i) {
        orca_preset_entry entry{};
        check(orca_presets_list_entry(bundle, kind, i, &entry));
        const std::string name(entry.name.data ? entry.name.data : "");
        const bool compatible = entry.compatible != 0;
        orca_preset_entry_dispose(&entry);
        if (name == allowed)
            found_allowed = compatible;
        if (name == blocked)
            found_blocked = !compatible;
    }
    if (!found_allowed || !found_blocked)
        throw std::runtime_error(std::string("Expected compatible ") + allowed + " and incompatible " + blocked);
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
        check(orca_presets_select(bundle, a1, pla_a1, standard_a1));
        check_pair(bundle, 1, pla_a1, pla_mk4);
        check_pair(bundle, 2, standard_a1, standard_mk4);
        check(orca_presets_select_machine(bundle, "Prusa MK4 0.4 nozzle"));
        check_pair(bundle, 1, pla_mk4, pla_a1);
        check_pair(bundle, 2, standard_mk4, standard_a1);
        check(orca_presets_select_machine(bundle, a1));
        check_pair(bundle, 1, pla_a1, pla_mk4);
        check_pair(bundle, 2, standard_a1, standard_mk4);
        std::cout << "A1 restore, MK4 switch and A1 return passed for filament and process.\n";
    } catch (const std::exception &error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
