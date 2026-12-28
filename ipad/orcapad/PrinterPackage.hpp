// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca. Portable printer package export following CreatePresetsDialog.cpp.
#pragma once
#include "libslic3r/PrinterBedAssets.hpp"

namespace ipad_profiles {
inline files::path local_art(const files::path &data, const std::string &stored)
{
    const files::path path(stored);
    const auto folder = path.parent_path();
    const auto manual = data.parent_path() / "BedArt";
    const auto parent = folder.parent_path();
    files::path root;
    // Rebase an old iOS container prefix, without opening anything at that path.
    if (folder == data / "bed" || (folder.filename() == "bed" && parent.filename() == "orcapad-data" &&
                                    parent.parent_path().filename() == "Application Support"))
        root = data / "bed";
    else if (folder == manual || (folder.filename() == "BedArt" && parent.filename() == "Application Support"))
        root = manual;
    else if (parent == manual || (parent.filename() == "BedArt" && parent.parent_path().filename() == "Application Support")) {
        require(folder.filename() != "." && folder.filename() != ".." && !files::is_symlink(manual), "Bad bed directory.");
        root = manual / folder.filename();
    } else throw std::runtime_error("Choose a local bed file before exporting.");
    const auto file = root / path.filename();
    require(path.is_absolute() && stored.find('\0') == std::string::npos && !files::is_symlink(root) &&
            !files::is_symlink(file) && files::is_regular_file(file) && files::file_size(file) &&
            files::file_size(file) <= max_bed_bytes, "Missing or invalid local bed file.");
    return file;
}

// Use only saved local presets. Never turn a display name from the UI into a file path.
inline Json saved_document(const files::path &data, const Slic3r::Preset &preset, int k, size_t &remaining)
{
    const files::path source(preset.file);
    const auto folder = data / "user" / DEFAULT_USER_FOLDER_NAME / folders[k];
    require(preset.is_user() && !preset.is_external &&
            (source.parent_path() == folder || source.parent_path() == folder / "base") &&
            !files::is_symlink(folder) && !files::is_symlink(source.parent_path()) && !files::is_symlink(source) &&
            files::is_regular_file(source) && source.filename().string().find('\\') == std::string::npos,
            "Save a local user preset first: " + preset.name);
    const auto size = files::file_size(source);
    require(size && size <= max_profile && size <= remaining, "Profile selection exceeds the package size limit.");
    remaining -= size;
    std::ifstream input(source.string(), std::ios::binary);
    auto doc = parse(std::string(std::istreambuf_iterator<char>(input), {}));
    require(kind(doc) == k && doc.at("name") == preset.name && doc.value("inherits", "") == preset.inherits(),
            "Saved profile changed. Reload " + preset.name);
    return doc;
}

inline void export_printer(orca_presets &live, const Json &selection, orca_owned_string *out)
{
    const auto &printer = live.collection(0).get_selected_preset();
    require(out && live.app_config.get("preset_folder").empty() && printer.is_user() &&
            selection.at("printer") == printer.name, "Select a saved local printer and review the package again.");
    for (int k = 0; k < 3; ++k)
        require(!live.collection(k).current_is_dirty(), "Save pending preset edits before exporting.");
    const auto &filaments = selection.at("filaments");
    const auto &processes = selection.at("processes");
    require(filaments.is_array() && processes.is_array() && filaments.size() + processes.size() < max_profiles,
            "Choose up to 127 filament and process profiles.");
    size_t remaining = max_total;
    const files::path data(live.data_dir);
    auto doc = saved_document(data, printer, 0, remaining);
    const std::string entry = "printer/" + files::path(printer.file).filename().string();
    Json manifest{{"version", ""}, {"bundle_id", "offline_" + files::unique_path("%%%%-%%%%-%%%%-%%%%").string()},
                  {"bundle_type", "printer config bundle"}, {"printer_preset_name", printer.name},
                  {"printer_config", {entry}}, {"filament_config", Json::array()}, {"process_config", Json::array()}};
    Slic3r::DynamicPrintConfig assets;
    size_t expected = 0;
    for (const auto *key : {"bed_custom_model", "bed_custom_texture"}) {
        const auto stored = printer.config.opt_string(key);
        if (stored.empty()) continue;
        const auto file = local_art(data, stored);
        if (std::string(key) == "bed_custom_model") {
            Slic3r::TriangleMesh mesh;
            read_model(file.string(), mesh);
        }
        assets.option<Slic3r::ConfigOptionString>(key, true)->value = file.string();
        doc[key] = ""; // The manifest supplies portable paths on import.
        ++expected;
    }
    mz_zip_archive zip{};
    require(mz_zip_writer_init_heap(&zip, 0, 0), "Cannot create printer archive.");
    struct Close { mz_zip_archive *zip; ~Close() { mz_zip_writer_end(zip); } } close{&zip};
    auto add = [&](const char *name, const Json &value) {
        const auto text = value.dump();
        require(mz_zip_writer_add_mem(&zip, name, text.data(), text.size(), MZ_DEFAULT_COMPRESSION), "Cannot pack profile.");
    };
    add(entry.c_str(), doc);
    // Desktop uses separate manifest lists and loads ZIP entries in archive order.
    // Write user parents first. Do not silently include profiles the user unchecked.
    for (int k : {1, 2}) {
        auto &collection = live.collection(k);
        const auto &names = k == 1 ? filaments : processes;
        auto &list = manifest.at(k == 1 ? "filament_config" : "process_config");
        std::map<std::string, const Slic3r::Preset *> pending;
        for (const auto &value : names) {
            const auto name = value.get<std::string>();
            const auto *preset = collection.find_preset(name, false, true);
            require(preset && preset->name == name && preset->is_user() && !preset->is_external &&
                    preset->is_compatible && pending.emplace(name, preset).second,
                    "Missing, incompatible or duplicate profile: " + name);
        }
        std::set<std::string> written;
        while (!pending.empty()) {
            const auto before = pending.size();
            for (auto it = pending.begin(); it != pending.end();) {
                const auto &preset = *it->second;
                const auto parent = preset.inherits();
                if (pending.count(parent)) { ++it; continue; }
                if (!parent.empty() && !written.count(parent)) {
                    const auto *base = collection.find_preset2(parent, true);
                    require(base && base->is_system, "Include the parent preset " + parent + " for " + preset.name);
                }
                const auto profile = saved_document(data, preset, k, remaining);
                const auto member = (k == 1 ? "filament/" : "process/") + files::path(preset.file).filename().string();
                add(member.c_str(), profile);
                list.push_back(member);
                written.insert(it->first);
                it = pending.erase(it);
            }
            require(pending.size() < before, "Cyclic preset inheritance.");
        }
    }
    if (expected) require(Slic3r::append_printer_bed_assets(zip, assets, manifest, entry, 0) &&
            manifest["printer_asset"][entry].size() == expected, "Cannot embed every selected bed file.");
    add("bundle_structure.json", manifest);
    void *bytes = nullptr;
    size_t size = 0;
    require(mz_zip_writer_finalize_heap_archive(&zip, &bytes, &size), "Cannot finalize printer package.");
    std::unique_ptr<void, decltype(&mz_free)> owner(bytes, mz_free);
    ipad_orca_bed_files verify;
    const auto checked = inspect(&verify, static_cast<const uint8_t *>(bytes), size, true);
    require(checked.size() == 1 + filaments.size() + processes.size() &&
            (!expected || checked[0].at("assets").size() == expected), "Incomplete printer package.");
    out->data = static_cast<char *>(owner.release());
    out->length = size;
}
} // namespace ipad_profiles

orca_result ipad_orca_export_printer(orca_presets *live, const char *selection, orca_owned_string *out)
{
    return orcapad_guard("export printer package", [&]() -> orca_result {
        ipad_profiles::require(live && selection && out, "Missing printer session.");
        ipad_profiles::export_printer(*live, ipad_profiles::parse(selection), out);
        return orcapad_ok();
    });
}
