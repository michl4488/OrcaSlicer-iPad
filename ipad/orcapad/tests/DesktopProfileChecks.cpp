// SPDX-License-Identifier: AGPL-3.0-only
// Run only in a fresh, disposable host profile tree.
#include "orca_bridge.h"
#include <miniz.h>
#include <nlohmann/json.hpp>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <string>

using Json = nlohmann::json;
namespace fs = std::filesystem;
static void require(bool ok, const std::string &message)
{
    if (!ok) throw std::runtime_error(message);
}
static void check(orca_result r, bool success = true)
{
    const bool ok = r.code == ORCA_STATUS_OK;
    const std::string error = r.diagnostic.data ? r.diagnostic.data : "";
    orca_result_dispose(&r);
    require(ok == success, ok ? "Invalid import succeeded" : error);
}

static Json package(const std::string &member, const Json &profile, const Json &index, bool accept = true)
{
    mz_zip_archive zip{};
    require(mz_zip_writer_init_heap(&zip, 0, 0), "ZIP init");
    auto add = [&](const std::string &path, const Json &json) {
        auto value = json.dump();
        require(mz_zip_writer_add_mem(&zip, path.c_str(), value.data(), value.size(), MZ_DEFAULT_COMPRESSION), "ZIP add");
    };
    add(member, profile);
    if (!index.is_null()) add("bundle_structure.json", index);
    void *data = nullptr;
    size_t size = 0;
    require(mz_zip_writer_finalize_heap_archive(&zip, &data, &size), "ZIP finalize");
    mz_zip_writer_end(&zip);
    orca_owned_string text{};
    auto result = ipad_orca_read_profiles(static_cast<const uint8_t *>(data), size, 1, &text);
    mz_free(data);
    check(result, accept);
    if (!accept) return {};
    auto root = Json::parse(text.data);
    orca_owned_string_dispose(&text);
    require(root.size() == 1 && root.at(0).at("name") == profile.at("name"), "Wrong archive entry");
    return Json::parse(root.at(0).at("document").get<std::string>());
}

int main(int argc, char **argv)
{
    if (argc != 3) return 2;
    try {
        const fs::path dir = fs::path(argv[2]) / "user/default";
        require(fs::is_empty(dir), "Pass an empty user/default fixture directory");
        check(orca_engine_set_resources_dir(argv[1]));
        orca_presets *handle = nullptr;
        std::unique_ptr<orca_presets, decltype(&orca_presets_free)> owner(nullptr, orca_presets_free);
        auto restart = [&]() {
            owner.reset();
            check(orca_presets_new(argv[2], &handle));
            owner.reset(handle);
        };
        auto resolved = [&]() {
            orca_owned_string data{};
            check(orca_presets_resolved_config(handle, &data));
            auto root = Json::parse(data.data);
            orca_owned_string_dispose(&data);
            return root;
        };
        auto item = [](const Json &document, bool replace = false) {
            return Json{{"document", document.dump()}, {"replace", replace}};
        };
        restart();
        orca_owned_string bad{};
        check(ipad_orca_read_profiles(reinterpret_cast<const uint8_t *>("invalid"), 7, 1, &bad), false);
        for (const bool a1 : {true, false}) {
            const std::string vendor = a1 ? "A1" : "MK4";
            const char *machine = a1 ? "Bambu Lab A1 0.4 nozzle" : "Prusa MK4 0.4 nozzle";
            const char *filament = a1 ? "Bambu PLA Basic @BBL A1" : "Generic PLA @Prusa MK4";
            const char *process = a1 ? "0.20mm Standard @BBL A1" : "0.20mm Standard @MK4";
            const auto source = "Source " + vendor, target = "Imported " + vendor;
            check(orca_presets_select(handle, machine, filament, process));
            check(orca_presets_set_value(handle, 2, "sparse_infill_density", "19%"));
            check(orca_presets_save_user(handle, 2, source.c_str(), 0));
            const auto original = resolved();
            auto profile = Json::parse(std::ifstream(dir / "process" / (source + ".json")));
            require(profile.at("inherits") == process, "No parent in native export");
            const std::string member = "process/" + source + ".json";
            profile = package(member, profile, Json{{"process_config", Json::array({member})}});
            package(member, profile, nullptr);
            package("../outside.json", profile, nullptr, false);
            package(member, profile, Json{{"printer_config", Json::array({member})}}, false);
            package(member, profile, Json{{"process_config", Json::array({"missing.json"})}}, false);
            profile["name"] = profile["print_settings_id"] = target;
            auto plan = Json::array({item(profile)});
            auto invalid = profile;
            invalid["name"] = invalid["print_settings_id"] = "Orphan";
            invalid["inherits"] = "Missing parent";
            auto broken = plan;
            broken.push_back(item(invalid));
            check(ipad_orca_import_profiles(handle, broken.dump().c_str()), false);
            const auto file = dir / "process" / (target + ".json");
            require(!fs::exists(file) && resolved() == original, "Failed batch changed active data");
            auto collision = dir / "process" / (target + ".info");
            std::ofstream(collision) << "preserve user data";
            check(ipad_orca_import_profiles(handle, plan.dump().c_str()), false);
            require(!fs::exists(file) && fs::file_size(collision) == 18, "Publication rollback failed");
            fs::remove(collision);
            check(ipad_orca_import_profiles(handle, plan.dump().c_str()));
            check(ipad_orca_import_profiles(handle, plan.dump().c_str()), false);
            require(fs::exists(file) && resolved() == original, "Incorrect publication");
            auto updated = profile;
            updated["sparse_infill_density"] = "24%";
            auto replace = Json::array({item(updated, true)});
            check(ipad_orca_import_profiles(handle, replace.dump().c_str()));
            auto system = profile;
            system["name"] = system["print_settings_id"] = process;
            check(ipad_orca_import_profiles(handle, Json::array({item(system, true)}).dump().c_str()), false);
            const auto printer_name = vendor + " local printer", pla_name = vendor + " local PLA";
            auto printer = Json{{"name", printer_name}, {"inherits", machine}, {"version", profile.at("version")},
                                {"printer_settings_id", printer_name}, {"from", "User"}};
            auto pla = Json{{"name", pla_name}, {"inherits", filament}, {"version", profile.at("version")},
                            {"filament_settings_id", Json::array({pla_name})}, {"from", "User"},
                            {"filament_flow_ratio", Json::array({"0.97"})}};
            printer = package("printer/local.json", printer, Json{{"printer_config", {"printer/local.json"}}});
            pla = package("Vendor/local.json", pla, Json{{"printer_vendor", Json::array({
                Json{{"vendor", vendor}, {"filament_path", Json::array({"Vendor/local.json"})}}})}});
            auto pair = Json::array({item(printer), item(pla)});
            check(ipad_orca_import_profiles(handle, pair.dump().c_str()));
            restart();
            check(ipad_orca_restore_presets(handle, printer_name.c_str(), pla_name.c_str(), target.c_str()));
            const auto current = resolved();
            for (const auto *key : {"layer_height", "nozzle_diameter", "printable_area", "sparse_infill_pattern",
                                    "nozzle_temperature", "filament_type", "textured_plate_temp", "outer_wall_speed"})
                require(original.at(key) == current.at(key), std::string("Wrong inherited ") + key);
            require(current.at("filament_flow_ratio") == "0.97", "Lost filament override");
            require(current.at("sparse_infill_density") == "24%", "Wrong density after restart");
            check(ipad_orca_import_profiles(handle, replace.dump().c_str()), false);
            std::cout << vendor << " package, rejection, replacement and restart passed.\n";
        }
    } catch (const std::exception &e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
