// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca. Import reviewed desktop FFF presets using OrcaSlicer's own JSON loader.
// Included by the staged orca_bridge.cpp after its preset helpers.
#pragma once
#include <miniz.h>
#include <boost/filesystem.hpp>
#include <nlohmann/json.hpp>
#include <fstream>
#include <map>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>

namespace ipad_profiles {
using Json = nlohmann::json;
namespace files = boost::filesystem;
constexpr size_t max_profile = 2 * 1024 * 1024;
constexpr size_t max_total = 16 * 1024 * 1024;
constexpr size_t max_profiles = 128;
constexpr const char *ids[] = {"printer_settings_id", "filament_settings_id", "print_settings_id"};
constexpr const char *folders[] = {PRESET_PRINTER_NAME, PRESET_FILAMENT_NAME, PRESET_PRINT_NAME};

inline void require(bool ok, const std::string &reason)
{
    if (!ok) throw std::runtime_error(reason);
}

// 2.5.5 silently removes the process option in PrintConfigDef::handle_legacy.
// Do not flatten an explicit speed to the bridge default. Ignore only neutral
// entries, including unused nozzle variants from desktop exports.
inline bool unsupported_overhang_speed(const Json &doc)
{
    const auto neutral = [](const Json &v) {
        if (v.is_null()) return true;
        if (v.is_number()) return v.get<double>() == 0.;
        if (!v.is_string()) return false;
        auto text = v.get<std::string>();
        if (text == "nil") return true;
        if (!text.empty() && text.back() == '%') text.pop_back();
        return text.find('0') != std::string::npos && text.find_first_not_of("0.") == std::string::npos &&
               text.find('.') == text.rfind('.');
    };
    for (const auto *key : {"overhang_totally_speed", "filament_overhang_totally_speed"}) {
        const auto it = doc.find(key);
        if (it == doc.end()) continue;
        if (it->is_array()) {
            for (const auto &value : *it)
                if (!neutral(value)) return true;
        } else if (!neutral(*it)) return true;
    }
    return false;
}

constexpr const char *overhang_issue =
    "OrcaSlicer 2.5.5 cannot apply the separate 100% overhang speed. "
    "Keep the original file and choose a compatible preset.";

inline int kind(const Json &doc)
{
    int result = -1;
    for (int i = 0; i < 3; ++i)
        if (doc.contains(ids[i])) {
            require(result < 0, "Ambiguous desktop settings IDs.");
            result = i;
        }
    require(result >= 0 && doc.contains("version") && doc.contains("name"),
            "Expected an exported desktop user profile with name, version and settings ID.");
    return result;
}

inline Json parse(const std::string &text)
{
    std::set<std::string> keys[26];
    return Json::parse(text, [&](int depth, Json::parse_event_t event, Json &value) {
        require(depth <= 24, "Profile JSON is too deeply nested.");
        if (event == Json::parse_event_t::object_start) keys[depth + 1].clear();
        if (event == Json::parse_event_t::key)
            require(keys[depth].insert(value.get<std::string>()).second, "Duplicate JSON field.");
        return true;
    });
}

} // namespace ipad_profiles
#include "BedAssets.hpp"
namespace ipad_profiles {

inline Json inspect(ipad_orca_bed_files *review, const uint8_t *bytes, size_t length, bool archive)
{
    require(bytes && length && length <= max_total, "Empty or oversized package.");
    Json result = Json::array();
    auto add = [&](const Json &doc, int expected) {
        const int k = kind(doc);
        require(expected < 0 || expected == k, "Profile kind disagrees with the package manifest.");
        const auto name = doc.at("name").get<std::string>();
        require(!name.empty() && result.size() < max_profiles, "Empty name or too many profiles.");
        result.push_back({{"name", name}, {"kind", k}, {"parent", doc.value("inherits", "")},
                          {"document", doc.dump()}});
        if (unsupported_overhang_speed(doc)) result.back()["importIssue"] = overhang_issue;
    };
    if (!archive) {
        require(length <= max_profile, "Oversized profile.");
        add(parse(std::string(reinterpret_cast<const char *>(bytes), length)), -1);
        return result;
    }
    mz_zip_archive zip{};
    require(mz_zip_reader_init_mem(&zip, bytes, length, 0), "Invalid desktop ZIP.");
    struct Close { mz_zip_archive *zip; ~Close() { mz_zip_reader_end(zip); } } close{&zip};
    const auto count = mz_zip_reader_get_num_files(&zip);
    require(count <= 512, "Too many ZIP members.");
    size_t total = 0;
    std::map<std::string, Json> entries;
    Members members;
    for (mz_uint i = 0; i < count; ++i) {
        mz_zip_archive_file_stat st{};
        require(mz_zip_reader_file_stat(&zip, i, &st) && !st.m_is_encrypted, "Unreadable ZIP member.");
        if (st.m_is_directory) continue;
        std::string member(st.m_filename);
        require(mz_zip_reader_get_filename(&zip, i, nullptr, 0) == member.size() + 1,
                "Invalid ZIP member name.");
        std::replace(member.begin(), member.end(), '\\', '/');
        require(!member.empty() && member.front() != '/' && member.find(':') == std::string::npos &&
                ("/" + member + "/").find("/../") == std::string::npos, "Unsafe ZIP member name.");
        require(members.emplace(member, i).second, "Duplicate ZIP member: " + member);
        if (!boost::iends_with(member, ".json") || member.find("__MACOSX/") == 0) continue;
        require(st.m_uncomp_size && st.m_uncomp_size <= max_profile &&
                st.m_uncomp_size <= max_total - total && !entries.count(member), "Duplicate or oversized JSON member.");
        total += st.m_uncomp_size;
        std::string data(st.m_uncomp_size, '\0');
        require(mz_zip_reader_extract_to_mem(&zip, i, data.data(), data.size(), 0), "Damaged profile data.");
        entries.emplace(member, parse(data));
    }
    // Never extract paths, executables or external assets into the app's data directory.
    auto manifest = entries.find("bundle_structure.json");
    if (manifest == entries.end()) {
        for (const auto &entry : entries) add(entry.second, -1);
    } else {
        const auto &index = manifest->second;
        std::map<std::string, Json> assets;
        std::map<std::string, size_t> read;
        if (index.contains("printer_asset")) {
            const auto &map = index.at("printer_asset");
            require(review && map.is_object(), "Missing printer asset map.");
            for (auto it = map.begin(); it != map.end(); ++it) {
                auto printer = it.key();
                std::replace(printer.begin(), printer.end(), '\\', '/');
                require(assets.emplace(printer, it.value()).second, "Duplicate printer asset mapping.");
            }
        }
        std::set<std::string> seen;
        auto listed = [&](const Json &list, int k) {
            require(list.is_array() || list.is_null(), "Bad manifest list.");
            for (const auto &path : list) {
                auto key = path.get<std::string>();
                std::replace(key.begin(), key.end(), '\\', '/');
                require(entries.count(key) && seen.insert(key).second, "Missing or duplicate manifest entry.");
                add(entries.at(key), k);
                if (assets.count(key)) {
                    require(k == 0, "Bed assets must reference a printer.");
                    result.back()["assets"] = review_bed(*review, zip, members, assets.at(key), read);
                    assets.erase(key);
                }
            }
        };
        if (index.contains("printer_vendor")) {
            for (const auto &vendor : index.at("printer_vendor")) listed(vendor.at("filament_path"), 1);
        } else {
            const char *keys[] = {"printer_config", "filament_config", "process_config"};
            for (int k = 0; k < 3; ++k) if (index.contains(keys[k])) listed(index.at(keys[k]), k);
        }
        require(assets.empty(), "Bed asset references an unlisted printer.");
        require(seen.size() + 1 == entries.size(), "Package contains unlisted profiles.");
    }
    require(!result.empty(), "Package has no desktop presets.");
    return result;
}

struct Stage {
    files::path root;
    bool keep = false;
    ~Stage() {
        boost::system::error_code ec;
        if (!keep) files::remove_all(root, ec);
    }
};

struct Change {
    files::path source, target, backup;
    bool replace, backed = false, installed = false;
};

inline void publish(Stage &stage, std::vector<Change> &changes)
{
    try {
        for (auto &change : changes) {
            files::create_directories(change.target.parent_path());
            if (files::exists(change.target)) {
                require(change.replace && files::is_regular_file(change.target) && !files::is_symlink(change.target),
                        "The destination already exists. Review the selection.");
                files::rename(change.target, change.backup);
                change.backed = true;
            }
            files::rename(change.source, change.target);
            change.installed = true;
        }
    } catch (...) {
        for (auto it = changes.rbegin(); it != changes.rend(); ++it) {
            boost::system::error_code ec;
            if (it->installed) files::remove(it->target, ec);
            if (it->backed) files::rename(it->backup, it->target, ec);
            if (ec) stage.keep = true;
        }
        if (stage.keep) throw std::runtime_error("Rollback incomplete. Retained backups at " + stage.root.string());
        throw;
    }
}

inline std::map<std::string, std::string> stage_bed(const ipad_orca_bed_files *review, const Json &item,
                                                    int kind, const files::path &data, const files::path &stage,
                                                    std::vector<Change> &changes)
{
    std::map<std::string, std::string> result;
    if (!item.contains("assets") || item.at("assets").empty()) return result;
    require(review && kind == 0 && item.at("assets").is_array(), "Missing bed review.");
    const auto directory = data / "bed";
    require(!files::is_symlink(directory), "Refusing a linked bed directory.");
    for (const auto &slot : item.at("assets")) {
        const auto &asset = review->items.at(slot.at("index").get<size_t>());
        require(slot.at("option") == asset.option && !result.count(asset.option), "Wrong bed asset assignment.");
        // A compact lookup key only. Always compare bytes before reusing a file.
        const auto crc = mz_crc32(0, reinterpret_cast<const unsigned char *>(asset.bytes.data()), asset.bytes.size());
        const auto filename = std::to_string(crc) + "-" + std::to_string(asset.bytes.size()) + asset.extension;
        const auto target = directory / filename;
        const auto staged = stage / filename;
        require(!files::is_symlink(target), "Refusing a linked bed file.");
        if (files::exists(target) || files::exists(staged)) {
            const auto source = files::exists(target) ? target : staged;
            require(files::is_regular_file(source) && files::file_size(source) == asset.bytes.size(),
                    "Conflicting local bed file.");
            std::ifstream input(source.string(), std::ios::binary);
            require(std::equal(asset.bytes.begin(), asset.bytes.end(), std::istreambuf_iterator<char>(input),
                               std::istreambuf_iterator<char>()), "Conflicting bed file contents.");
        } else {
            std::ofstream out(staged.string(), std::ios::binary);
            out.write(asset.bytes.data(), asset.bytes.size());
            out.close();
            require(bool(out), "Cannot stage bed file.");
            if (asset.extension == ".stl") {
                Slic3r::TriangleMesh mesh;
                read_model(staged.string(), mesh);
            }
            changes.push_back({staged, target, {}, false});
        }
        result[asset.option] = target.string();
    }
    return result;
}

inline void apply(orca_presets *live, const ipad_orca_bed_files *review, const Json &plan)
{
    require(live && plan.is_array() && !plan.empty() && plan.size() <= max_profiles, "Invalid import selection.");
    require(live->app_config.get("preset_folder").empty(), "Switch to the offline preset folder first.");
    const auto user = files::path(live->data_dir) / "user" / DEFAULT_USER_FOLDER_NAME;
    require(files::is_directory(user) && !files::is_symlink(user), "Local preset directory unavailable.");
    const auto path = files::path(live->data_dir) / files::unique_path("import-%%%%-%%%%-%%%%");
    require(files::create_directory(path), "Cannot stage desktop presets.");
    Stage stage{path};
    orca_presets next;
    next.bundle = orcapad_clone_bundle(*live->bundle);
    for (int k = 0; k < 3; ++k)
        next.collection(k).update_user_presets_directory(path.string(), folders[k]);
    std::vector<Change> changes;
    std::set<std::pair<int, std::string>> names;
    for (const auto &item : plan) {
        auto doc = parse(item.at("document").get<std::string>());
        const int k = kind(doc);
        const auto name = doc.at("name").get<std::string>();
        require(!unsupported_overhang_speed(doc), name + ": " + overhang_issue);
        const bool replace = item.at("replace").get<bool>();
        auto &collection = next.collection(k);
        require(!name.empty() && name.size() <= 220 && name.find('\0') == std::string::npos && name.front() != '.' &&
                !boost::iends_with(name, ".json") && !orcapad_invalid_preset_name(collection, name) &&
                names.emplace(k, name).second, "Invalid or duplicate preset name: " + name);
        const auto parent = doc.value("inherits", "");
        require(parent.find('\0') == std::string::npos && name.find_first_of("\r\n\t") == std::string::npos,
                "Invalid profile name or inheritance.");
        require(parent.empty() || (parent != name && collection.find_preset2(parent, true)),
                "Missing parent: " + parent);
        const auto target = files::path(live->collection(k).path_from_name(name, parent.empty()));
        const auto alternate = files::path(live->collection(k).path_from_name(name, !parent.empty()));
        require(!files::exists(alternate), "A preset with this name already exists in another folder.");
        const auto dir = user / folders[k];
        require(target.parent_path() == (parent.empty() ? dir / "base" : dir) &&
                !files::is_symlink(dir) && !files::is_symlink(target.parent_path()), "Unexpected preset location.");
        auto *existing = collection.find_preset(name, false, true);
        if (replace) {
            require(existing && existing->is_user() && !existing->is_external && existing->name == name &&
                    existing->file == target.string() && files::is_regular_file(target) &&
                    collection.get_selected_preset().name != name, "Only inactive local user presets can be replaced: " + name);
            for (const auto &p : collection)
                require(p.inherits() != name, "Another preset inherits from " + name + ". Rename instead.");
            if (k == 1)
                for (const auto &slot : next.bundle->filament_presets)
                    require(slot != name, "A filament slot still uses " + name);
        } else require(!existing, "Preset already exists: " + name);

        // Never allow a desktop absolute path to select a file on this device.
        if (k == 0) {
            for (const auto *key : {"bed_custom_model", "bed_custom_texture"})
                if (doc.contains(key) && doc.at(key) != "") doc.erase(key);
        }
        auto bed = stage_bed(review, item, k, live->data_dir, path, changes);
        bool applied_bed = false;
        auto input = (path / "input.json").string();
        std::ofstream stream(input, std::ios::binary | std::ios::trunc);
        stream << doc.dump();
        stream.close();
        require(bool(stream), "Failed to stage " + name);
        const auto errors = next.bundle->error_count();
        Slic3r::PresetsConfigSubstitutions substitutions;
        std::vector<std::string> imported;
        int overwrite = 1;
        require(next.bundle->import_json_presets(substitutions, input,
                    [replace](const std::string &) { return replace ? 1 : 0; },
                    Slic3r::ForwardCompatibilitySubstitutionRule::Enable, overwrite, imported, "", bed, &applied_bed) &&
                imported.size() == 1 && substitutions.empty() && next.bundle->error_count() == errors,
                "Desktop import rejected settings or requires substitutions: " + name);
        auto *saved = collection.find_preset(name, false, true);
        const files::path staged = path / target.lexically_relative(user);
        require(saved && saved->is_user() && saved->file == staged.string() &&
                saved->inherits() == parent && files::is_regular_file(staged), "Cannot verify saved preset: " + name);
        for (const auto &asset : bed)
            require(applied_bed && saved->config.opt_string(asset.first) == asset.second,
                    "Engine discarded " + asset.first + " for " + name);
        saved->file = target.string();
        saved->is_external = false;
        saved->is_visible = true;
        for (const auto *extension : {".json", ".info"}) {
            auto from = staged, to = target;
            from.replace_extension(extension);
            to.replace_extension(extension);
            require(!files::is_symlink(to), "Refusing to overwrite a link.");
            require(files::is_regular_file(from), "Missing staged profile data: " + name);
            changes.push_back({from, to, path / ("backup-" + std::to_string(changes.size())), replace});
        }
    }
    for (int k = 0; k < 3; ++k)
        next.collection(k).update_user_presets_directory(user.string(), folders[k]);
    next.bundle->update_compatible(Slic3r::PresetSelectCompatibleType::Never);
    publish(stage, changes);
    live->bundle.swap(next.bundle);
}
} // namespace ipad_profiles

#include "PrinterPackage.hpp"

orca_result ipad_orca_read_profiles(ipad_orca_bed_files *review, const uint8_t *data, uint32_t count, uint8_t archive, orca_owned_string *out)
{
    return orcapad_guard("read desktop profiles", [&]() -> orca_result {
        if (!out || !orcapad_copy_string(ipad_profiles::inspect(review, data, count, archive != 0).dump().c_str(), out))
            return orcapad_fail(ORCA_STATUS_OUT_OF_MEMORY, "read desktop profiles", "Cannot allocate profile review.");
        return orcapad_ok();
    });
}

orca_result ipad_orca_import_profiles(orca_presets *live, const ipad_orca_bed_files *review, const char *plan)
{
    return orcapad_guard("import desktop profiles", [&]() -> orca_result {
        ipad_profiles::require(plan, "Missing profile plan.");
        ipad_profiles::apply(live, review, ipad_profiles::Json::parse(plan));
        return orcapad_ok();
    });
}
