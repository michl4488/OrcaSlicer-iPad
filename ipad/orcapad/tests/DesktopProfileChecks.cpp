// SPDX-License-Identifier: AGPL-3.0-only
// Run only in a fresh, disposable host profile tree.
#include "orca_bridge.h"
#include "libslic3r/PrintConfig.hpp"
#include "libslic3r/AppConfig.hpp"
#include "libslic3r/PresetBundle.hpp"
#include "libslic3r/PrinterBedAssets.hpp"
#include <nlohmann/json.hpp>
#include <algorithm>
#include <cstring>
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

static Json package(const std::string &member, const Json &profile, Json index, bool accept = true,
                    ipad_orca_bed_files *files = nullptr, const Slic3r::DynamicPrintConfig *bed = nullptr)
{
    mz_zip_archive zip{};
    require(mz_zip_writer_init_heap(&zip, 0, 0), "ZIP init");
    auto add = [&](const std::string &path, const Json &json) {
        auto value = json.dump();
        require(mz_zip_writer_add_mem(&zip, path.c_str(), value.data(), value.size(), MZ_DEFAULT_COMPRESSION), "ZIP add");
    };
    add(member, profile);
    if (bed) require(Slic3r::append_printer_bed_assets(zip, *bed, index, member, 0), "Desktop bed export");
    if (!index.is_null()) add("bundle_structure.json", index);
    void *data = nullptr;
    size_t size = 0;
    require(mz_zip_writer_finalize_heap_archive(&zip, &data, &size), "ZIP finalize");
    mz_zip_writer_end(&zip);
    orca_owned_string text{};
    auto result = ipad_orca_read_profiles(files, static_cast<const uint8_t *>(data), size, 1, &text);
    mz_free(data);
    check(result, accept);
    if (!accept) return {};
    auto root = Json::parse(text.data);
    orca_owned_string_dispose(&text);
    require(root.size() == 1 && root.at(0).at("name") == profile.at("name"), "Wrong archive entry");
    if (files) return root.at(0);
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
        check(ipad_orca_read_profiles(nullptr, reinterpret_cast<const uint8_t *>("invalid"), 7, 1, &bad), false);
        std::unique_ptr<ipad_orca_bed_files, decltype(&ipad_orca_bed_files_free)>
            files(ipad_orca_bed_files_new(), ipad_orca_bed_files_free);
        const auto model = fs::path(__FILE__).parent_path().parent_path().parent_path() / "Cube.stl";
        const auto root = fs::path(argv[2]);
        auto read = [](const fs::path &path) {
            std::ifstream input(path, std::ios::binary);
            return std::string(std::istreambuf_iterator<char>(input), {});
        };
        std::string savedModel;
        for (const bool a1 : {true, false}) {
            const std::string vendor = a1 ? "A1" : "MK4";
            const char *machine = a1 ? "Bambu Lab A1 0.4 nozzle" : "Prusa MK4 0.4 nozzle";
            const char *filament = a1 ? "Bambu PLA Basic @BBL A1" : "Generic PLA @Prusa MK4";
            const char *process = a1 ? "0.20mm Standard @BBL A1" : "0.20mm Standard @MK4";
            const auto source = "Source " + vendor, target = "Imported " + vendor;
            check(orca_presets_select(handle, machine, filament, process));
            check(ipad_orca_export_printer(handle, "{}", &bad), false);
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
            check(ipad_orca_import_profiles(handle, nullptr, broken.dump().c_str()), false);
            const auto file = dir / "process" / (target + ".json");
            require(!fs::exists(file) && resolved() == original, "Failed batch changed active data");
            auto collision = dir / "process" / (target + ".info");
            std::ofstream(collision) << "preserve user data";
            check(ipad_orca_import_profiles(handle, nullptr, plan.dump().c_str()), false);
            require(!fs::exists(file) && fs::file_size(collision) == 18, "Publication rollback failed");
            fs::remove(collision);
            check(ipad_orca_import_profiles(handle, nullptr, plan.dump().c_str()));
            check(ipad_orca_import_profiles(handle, nullptr, plan.dump().c_str()), false);
            require(fs::exists(file) && resolved() == original, "Incorrect publication");
            auto updated = profile;
            updated["sparse_infill_density"] = "24%";
            auto replace = Json::array({item(updated, true)});
            check(ipad_orca_import_profiles(handle, nullptr, replace.dump().c_str()));
            auto system = profile;
            system["name"] = system["print_settings_id"] = process;
            check(ipad_orca_import_profiles(handle, nullptr, Json::array({item(system, true)}).dump().c_str()), false);
            const auto printer_name = vendor + " local printer", pla_name = vendor + " local PLA";
            auto printer = Json{{"name", printer_name}, {"inherits", machine}, {"version", profile.at("version")},
                                {"printer_settings_id", printer_name}, {"from", "User"}};
            auto pla = Json{{"name", pla_name}, {"inherits", filament}, {"version", profile.at("version")},
                            {"filament_settings_id", Json::array({pla_name})}, {"from", "User"},
                            {"filament_flow_ratio", Json::array({"0.97"})}};
            printer = package("printer/local.json", printer, Json{{"printer_config", {"printer/local.json"}}});
            pla = package("Vendor/local.json", pla, Json{{"printer_vendor", Json::array({
                Json{{"vendor", vendor}, {"filament_path", Json::array({"Vendor/local.json"})}}})}});
            const auto texture = root / (a1 ? "example.svg" : "example.png");
            if (a1) {
                std::ofstream(texture) << R"(<svg width="40" height="20"><rect width="40" height="20" fill="red"/></svg>)";
            } else {
                size_t size = 0;
                const uint8_t rgb[] = {255, 0, 0, 0, 255, 0};
                void *png = tdefl_write_image_to_png_file_in_memory(rgb, 2, 1, 3, &size);
                require(png && size, "PNG generation");
                std::ofstream(texture, std::ios::binary).write(static_cast<const char *>(png), size);
                mz_free(png);
            }
            Slic3r::DynamicPrintConfig bed;
            bed.option<Slic3r::ConfigOptionString>("bed_custom_texture", true)->value = texture.string();
            bed.option<Slic3r::ConfigOptionString>("bed_custom_model", true)->value = model.string();
            printer["bed_custom_model"] = "D:/a/foreign/path.stl";
            const std::string entry = "printer/local.json";
            Json manifest{{"printer_config", {entry}}};
            auto missing = manifest;
            missing["printer_asset"][entry]["bed_custom_model"] = "bed/0/model.stl";
            package(entry, printer, missing, false, files.get());
            missing["printer_asset"][entry]["bed_custom_model"] = "bed/../model.stl";
            package(entry, printer, missing, false, files.get());
            auto damaged = bed;
            const auto invalidTexture = root / (a1 ? "invalid.svg" : "invalid.png");
            std::ofstream(invalidTexture) << "invalid";
            damaged.option<Slic3r::ConfigOptionString>("bed_custom_texture")->value = invalidTexture.string();
            package(entry, printer, manifest, false, files.get(), &damaged);
            auto row = package(entry, printer, manifest, true, files.get(), &bed);
            require(row.at("assets").size() == 2, "Missing bed review");
            row["replace"] = false;
            auto extra = pla;
            const auto extra_name = pla_name + " second";
            extra["name"] = extra_name;
            extra["filament_settings_id"] = Json::array({extra_name});
            extra["filament_flow_ratio"] = Json::array({"0.96"});
            auto plain = printer;
            const auto plain_name = vendor + " without artwork";
            plain["name"] = plain["printer_settings_id"] = plain_name;
            plain.erase("bed_custom_model");
            auto pair = Json::array({row, item(pla), item(extra), item(plain)});
            auto wrong = pair;
            wrong[0]["assets"][0]["index"] = 999;
            check(ipad_orca_import_profiles(handle, files.get(), wrong.dump().c_str()), false);
            auto count = [&]() {
                const auto folder = root / "bed";
                return fs::exists(folder) ? std::distance(fs::directory_iterator(folder), fs::directory_iterator()) : 0;
            };
            const auto before = count();
            const auto invalidModel = root / "invalid.stl";
            std::ofstream(invalidModel) << "not a mesh";
            damaged = bed;
            damaged.option<Slic3r::ConfigOptionString>("bed_custom_model")->value = invalidModel.string();
            auto invalidBed = package(entry, printer, manifest, true, files.get(), &damaged);
            invalidBed["replace"] = false;
            check(ipad_orca_import_profiles(handle, files.get(), Json::array({invalidBed}).dump().c_str()), false);
            require(count() == before, "Invalid model leaked files");
            const auto blocker = dir / "filament" / (pla_name + ".info");
            fs::create_directories(blocker.parent_path());
            std::ofstream(blocker) << "keep";
            check(ipad_orca_import_profiles(handle, files.get(), pair.dump().c_str()), false);
            require(count() == before && read(blocker) == "keep", "Bed rollback");
            fs::remove(blocker);
            check(ipad_orca_import_profiles(handle, files.get(), pair.dump().c_str()));
            require(count() == (a1 ? 2 : 3), "Expected shared model and distinct textures");
            restart();
            check(ipad_orca_restore_presets(handle, printer_name.c_str(), pla_name.c_str(), target.c_str()));
            const auto current = resolved();
            orca_owned_string dump{};
            check(orca_presets_config_dump(handle, 0, 1, &dump));
            const auto config = Json::parse(dump.data);
            orca_owned_string_dispose(&dump);
            const auto path = config.at("bed_custom_model").get<std::string>();
            const auto art = config.at("bed_custom_texture").get<std::string>();
            require(fs::path(path).parent_path() == root / "bed" && read(path) == read(model), "Wrong model");
            require(fs::path(art).parent_path() == root / "bed" && read(art) == read(texture), "Wrong texture");
            if (a1) savedModel = path;
            require(savedModel == path, "Model was not shared");
            orca_owned_string data{};
            check(ipad_orca_bed_mesh(path.c_str(), &data));
            require(data.length == 12 * 9 * sizeof(float), "Cube mesh");
            float lo = 1e6f, hi = -1e6f;
            for (size_t i = sizeof(float); i < data.length; i += 3 * sizeof(float)) {
                float y;
                std::memcpy(&y, data.data + i, sizeof(y));
                lo = std::min(lo, y);
                hi = std::max(hi, y);
            }
            require(hi < -0.1f && hi - lo > 19.99f && hi - lo < 20.01f, "Bed overlaps the print or changed scale");
            orca_owned_string_dispose(&data);
            if (a1) {
                uint32_t w, h;
                check(ipad_orca_bed_svg(art.c_str(), &data, &w, &h));
                require(w == 1536 && h == 768 && data.length == w*h*4 && uint8_t(data.data[0]) == 255, "SVG pixels");
                orca_owned_string_dispose(&data);
            }
            for (const auto *key : {"layer_height", "nozzle_diameter", "printable_area", "sparse_infill_pattern",
                                    "nozzle_temperature", "filament_type", "textured_plate_temp", "outer_wall_speed"})
                require(original.at(key) == current.at(key), std::string("Wrong inherited ") + key);
            // Import the actual portable output into a separate desktop preset folder.
            orca_owned_string archive{}, inspection{};
            Json selection{{"printer", printer_name}, {"filaments", {pla_name, extra_name}}, {"processes", {source, target}}};
            auto rejected = [&](Json choice) {
                check(ipad_orca_export_printer(handle, choice.dump().c_str(), &bad), false);
                require(!bad.data && resolved() == current, "Rejected package changed the session");
            };
            auto wrongChoice = selection;
            wrongChoice["filaments"] = {pla_name, pla_name};
            rejected(wrongChoice);
            wrongChoice["filaments"] = {filament};
            rejected(wrongChoice);
            wrongChoice = selection;
            wrongChoice["processes"] = {"Missing process"};
            rejected(wrongChoice);
            wrongChoice = selection;
            wrongChoice["printer"] = "Stale";
            rejected(wrongChoice);
            if (!a1) {
                wrongChoice = selection;
                wrongChoice["filaments"] = {"A1 local PLA"};
                rejected(wrongChoice);
            }
            auto subset = selection;
            subset["processes"] = Json::array();
            subset["filaments"] = {extra_name};
            check(ipad_orca_export_printer(handle, subset.dump().c_str(), &archive));
            check(ipad_orca_read_profiles(files.get(), reinterpret_cast<const uint8_t *>(archive.data),
                                          archive.length, 1, &inspection));
            const auto partial = Json::parse(inspection.data);
            require(partial.size() == 2 && partial[1]["name"] == extra_name, "Unchecked profiles were exported");
            orca_owned_string_dispose(&archive);
            orca_owned_string_dispose(&inspection);
            check(ipad_orca_export_printer(handle, selection.dump().c_str(), &archive));
            check(ipad_orca_read_profiles(files.get(), reinterpret_cast<const uint8_t *>(archive.data),
                                          archive.length, 1, &inspection));
            const auto rows = Json::parse(inspection.data);
            require(rows.size() == 5 && rows[0]["kind"] == 0 && rows[1]["kind"] == 1 && rows[2]["kind"] == 1 &&
                    rows[3]["kind"] == 2 && rows[4]["kind"] == 2, "Wrong package contents");
            const auto &imported = rows.at(0);
            require(imported.at("assets").size() == 2 &&
                    imported.at("document").get<std::string>().find(root.string()) == std::string::npos,
                    "Missing assets or leaked sandbox path");
            orca_owned_string_dispose(&inspection);
            const auto exported = root / (vendor + ".orca_printer");
            std::ofstream(exported, std::ios::binary).write(archive.data, archive.length);
            orca_owned_string_dispose(&archive);
            Slic3r::AppConfig app;
            app.set("preset_folder", std::string("desktop") + vendor);
            Slic3r::PresetBundle desktop;
            const auto rule = Slic3r::ForwardCompatibilitySubstitutionRule::EnableSilent;
            desktop.load_presets(app, rule);
            std::vector<std::string> input{exported.string()};
            desktop.import_presets(input, [](const std::string &) { return 1; }, rule, app);
            // Bundle profiles carry an internal origin prefix. Match the user's name
            // and require a new bundle identity, never the source user profile.
            const Slic3r::Preset *installed = nullptr;
            for (const auto &candidate : desktop.printers)
                if (!candidate.bundle_id.empty() && Slic3r::get_preset_bare_name(candidate.name) == printer_name)
                    installed = &candidate;
            require(installed && input.size() == rows.size(), "Original desktop importer rejected the package");
            auto verify = [&](const Slic3r::PresetCollection &presets, const std::string &name,
                              const char *parent, const char *key, const char *value) {
                for (const auto &candidate : presets) {
                    if (candidate.bundle_id != installed->bundle_id || Slic3r::get_preset_bare_name(candidate.name) != name)
                        continue;
                    require(candidate.inherits() == parent && candidate.config.opt_serialize(key) == value,
                            "Incorrect desktop preset: " + name);
                    return;
                }
                throw std::runtime_error("Missing desktop preset: " + name);
            };
            verify(desktop.filaments, pla_name, filament, "filament_flow_ratio", "0.97");
            verify(desktop.filaments, extra_name, filament, "filament_flow_ratio", "0.96");
            verify(desktop.prints, source, process, "sparse_infill_density", "19%");
            verify(desktop.prints, target, process, "sparse_infill_density", "24%");
            for (const auto *key : {"bed_custom_model", "bed_custom_texture"}) {
                const auto local = config.at(key).get<std::string>();
                const auto copy = installed->config.opt_string(key);
                require(local != copy && !copy.empty() && read(copy) == read(local), "Desktop bed mismatch");
            }
            const auto away = root / "unavailable.stl";
            fs::rename(path, away);
            rejected(selection);
            fs::rename(away, path);
            require(current.at("filament_flow_ratio") == "0.97", "Lost filament override");
            require(current.at("sparse_infill_density") == "24%", "Wrong density after restart");
            check(ipad_orca_import_profiles(handle, nullptr, replace.dump().c_str()), false);
            // Publish the inspected package under new names exactly as after a rename review.
            auto reimport = rows;
            for (auto &entry : reimport) {
                const auto k = entry.at("kind").get<int>();
                auto document = Json::parse(entry.at("document").get<std::string>());
                const auto renamed = "Copy " + entry.at("name").get<std::string>();
                document["name"] = renamed;
                if (k == 1) document["filament_settings_id"] = Json::array({renamed});
                else document[k == 0 ? "printer_settings_id" : "print_settings_id"] = renamed;
                entry["document"] = document.dump();
                entry["replace"] = false;
            }
            const auto conflict = dir / "process" / ("Copy " + target + ".info");
            std::ofstream(conflict) << "keep";
            check(ipad_orca_import_profiles(handle, files.get(), reimport.dump().c_str()), false);
            require(!fs::exists(dir / "machine" / ("Copy " + printer_name + ".json")) &&
                    !fs::exists(dir / "filament" / ("Copy " + pla_name + ".json")) && read(conflict) == "keep",
                    "Process collision leaked package files");
            fs::remove(conflict);
            check(ipad_orca_import_profiles(handle, files.get(), reimport.dump().c_str()));
            restart();
            check(ipad_orca_restore_presets(handle, ("Copy " + printer_name).c_str(), ("Copy " + pla_name).c_str(),
                                            ("Copy " + target).c_str()));
            const auto restored = resolved();
            for (const auto *key : {"filament_flow_ratio", "nozzle_temperature", "sparse_infill_density", "layer_height",
                                    "printable_area", "nozzle_diameter"})
                require(restored.at(key) == current.at(key), std::string("Reimport changed ") + key);
            check(ipad_orca_restore_presets(handle, plain_name.c_str(), pla_name.c_str(), target.c_str()));
            selection["printer"] = plain_name;
            check(ipad_orca_export_printer(handle, selection.dump().c_str(), &archive));
            check(ipad_orca_read_profiles(nullptr, reinterpret_cast<const uint8_t *>(archive.data),
                                          archive.length, 1, &inspection));
            const auto without_art = Json::parse(inspection.data);
            require(without_art.size() == 5 && !without_art[0].contains("assets"), "Unexpected bed artwork");
            orca_owned_string_dispose(&archive);
            orca_owned_string_dispose(&inspection);
            check(orca_presets_set_value(handle, 2, "sparse_infill_density", "21%"));
            check(ipad_orca_export_printer(handle, selection.dump().c_str(), &bad), false);
            std::cout << vendor << " multi-profile package and both importers passed with optional artwork.\n";
        }
    } catch (const std::exception &e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
