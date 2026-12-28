// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca. Portable printer-only export following CreatePresetsDialog.cpp.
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

inline void export_printer(orca_presets &live, orca_owned_string *out)
{
    const auto &printers = live.collection(0);
    const auto &printer = printers.get_selected_preset();
    const files::path data(live.data_dir), source(printer.file);
    const auto folder = data / "user" / DEFAULT_USER_FOLDER_NAME / PRESET_PRINTER_NAME;
    require(out && live.app_config.get("preset_folder").empty() && printer.is_user() && !printer.is_external &&
            !printers.current_is_dirty() && (source.parent_path() == folder || source.parent_path() == folder / "base") &&
            !files::is_symlink(folder) && !files::is_symlink(source.parent_path()) && !files::is_symlink(source) &&
            files::is_regular_file(source) && files::file_size(source) <= max_profile,
            "Save the selected printer as a local user preset first.");
    std::ifstream input(source.string(), std::ios::binary);
    auto doc = parse(std::string(std::istreambuf_iterator<char>(input), {}));
    require(kind(doc) == 0 && doc.at("name") == printer.name && source.filename().string().find('\\') == std::string::npos,
            "The saved printer changed. Reload it before exporting.");
    const std::string entry = "printer/" + source.filename().string();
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
    require(expected, "Choose a custom bed texture or model and save the printer first.");
    mz_zip_archive zip{};
    require(mz_zip_writer_init_heap(&zip, 0, 0), "Cannot create printer archive.");
    struct Close { mz_zip_archive *zip; ~Close() { mz_zip_writer_end(zip); } } close{&zip};
    auto add = [&](const char *name, const Json &value) {
        const auto text = value.dump();
        require(mz_zip_writer_add_mem(&zip, name, text.data(), text.size(), MZ_DEFAULT_COMPRESSION), "Cannot pack profile.");
    };
    add(entry.c_str(), doc);
    require(Slic3r::append_printer_bed_assets(zip, assets, manifest, entry, 0) &&
            manifest["printer_asset"][entry].size() == expected, "Cannot embed every selected bed file.");
    add("bundle_structure.json", manifest);
    void *bytes = nullptr;
    size_t size = 0;
    require(mz_zip_writer_finalize_heap_archive(&zip, &bytes, &size), "Cannot finalize printer package.");
    std::unique_ptr<void, decltype(&mz_free)> owner(bytes, mz_free);
    ipad_orca_bed_files verify;
    const auto checked = inspect(&verify, static_cast<const uint8_t *>(bytes), size, true);
    require(checked.size() == 1 && checked[0].at("assets").size() == expected, "Incomplete printer package.");
    out->data = static_cast<char *>(owner.release());
    out->length = size;
}
} // namespace ipad_profiles

orca_result ipad_orca_export_printer(orca_presets *live, orca_owned_string *out)
{
    return orcapad_guard("export printer with bed files", [&]() -> orca_result {
        ipad_profiles::require(live && out, "Missing printer session.");
        ipad_profiles::export_printer(*live, out);
        return orcapad_ok();
    });
}
