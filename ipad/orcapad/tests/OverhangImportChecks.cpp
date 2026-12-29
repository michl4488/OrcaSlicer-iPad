// SPDX-License-Identifier: AGPL-3.0-only
// Regression for the 2.5.4 legacy filter. Never overwrite a preset with silently dropped speeds.
#include "orca_bridge.h"
#include "nlohmann/json.hpp"
#include <iostream>
#include <fstream>
#include <filesystem>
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
    if (!std::filesystem::is_empty(std::filesystem::path(argv[2]) / "user/default")) return 2;
    check(orca_engine_set_resources_dir(argv[1]));
    orca_presets *bundle = nullptr;
    check(orca_presets_new(argv[2], &bundle));
    std::unique_ptr<orca_presets, decltype(&orca_presets_free)> owner(bundle, orca_presets_free);
    using Json = nlohmann::json;
    namespace fs = std::filesystem;
    const auto dir = fs::path(argv[2]) / "user/default/process";
    check(orca_presets_select(bundle, "Bambu Lab A1 0.4 nozzle", "Bambu PLA Basic @BBL A1", "0.20mm Standard @BBL A1"));
    check(orca_presets_set_value(bundle, 2, "sparse_infill_density", "19%"));
    check(orca_presets_save_user(bundle, 2, "SourceSpeed", 0));
    auto doc = Json::parse(std::ifstream(dir / "SourceSpeed.json"));
    doc["name"] = doc["print_settings_id"] = "CustomSpeed";
    auto unsupported = [](orca_result result) {
        const auto code = result.code;
        const std::string message(result.diagnostic.data ? result.diagnostic.data : "");
        orca_result_dispose(&result);
        if (code == ORCA_STATUS_OK || message.find("100% overhang") == std::string::npos)
            throw std::runtime_error("Missing compatibility error " + message);
    };
    auto review = [](const Json &profile) {
        const auto bytes = profile.dump();
        orca_owned_string data{};
        check(ipad_orca_read_profiles(nullptr, reinterpret_cast<const uint8_t *>(bytes.data()),
                                      bytes.size(), 0, &data));
        auto rows = Json::parse(data.data);
        orca_owned_string_dispose(&data);
        if (rows.size() != 1 || Json::parse(rows.at(0).at("document").get<std::string>()) != profile)
            throw std::runtime_error("Review changed the source");
        return rows.at(0).contains("importIssue");
    };
    for (auto value : {Json("0%"), Json::array({"0.0", "nil", nullptr}), Json(0)}) {
        doc["overhang_totally_speed"] = value;
        if (review(doc)) throw std::runtime_error("Neutral speed rejected");
    }
    doc["overhang_totally_speed"] = Json::array({"0", "12%"});
    if (!review(doc)) throw std::runtime_error("Missing multi-nozzle warning");
    auto safe = doc;
    safe["name"] = safe["print_settings_id"] = "DefaultSpeed";
    safe["overhang_totally_speed"] = Json::array({"0"});
    const auto item = [](const Json &profile, bool replace = false) {
        return Json{{"document", profile.dump()}, {"replace", replace}};
    };
    auto plan = Json::array({item(safe), item(doc)});
    unsupported(ipad_orca_import_profiles(bundle, nullptr, plan.dump().c_str()));
    const auto target = dir / "DefaultSpeed.json";
    if (fs::exists(target) || fs::exists(dir / "CustomSpeed.json"))
        throw std::runtime_error("Partial import");
    plan = Json::array({item(safe)});
    check(ipad_orca_import_profiles(bundle, nullptr, plan.dump().c_str()));
    const auto saved = Json::parse(std::ifstream(target));
    auto replacement = safe;
    replacement["overhang_totally_speed"] = "9";
    plan = Json::array({item(replacement, true)});
    unsupported(ipad_orca_import_profiles(bundle, nullptr, plan.dump().c_str()));
    if (saved != Json::parse(std::ifstream(target))) throw std::runtime_error("Existing user preset changed");
    const auto single = fs::path(argv[2]) / "SingleSpeed.json";
    std::ofstream(single) << doc.dump();
    orca_owned_string name{};
    unsupported(orca_presets_import_preset(bundle, single.c_str(), &name));
    orca_owned_string_dispose(&name);
    auto filament = Json{{"name", "Curves"}, {"filament_settings_id", Json::array({"Curves"})},
                         {"version", "2.5.4"}, {"filament_overhang_totally_speed", Json::array({"25"})}};
    if (!review(filament)) throw std::runtime_error("Missing filament override warning");
    std::cout << "Overhang review, single import, neutral speeds, batch rollback and replacement checks passed\n";
    return 0;
} catch (const std::exception &error) {
    std::cerr << error.what() << '\n';
    return 1;
}
