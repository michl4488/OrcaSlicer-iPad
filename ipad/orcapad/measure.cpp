// SPDX-License-Identifier: AGPL-3.0-only
// Offline measurement client for OrcaPad's public bridge. No printer APIs.
#include "orca_bridge.h"
#include <oneapi/tbb/global_control.h>
#include <oneapi/tbb/task_arena.h>

#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <ctime>
#include <fstream>
#include <memory>
#include <stdexcept>
#include <string>
#include <thread>

using Clock = std::chrono::steady_clock;
using Control = tbb::global_control;
static_assert(ORCA_BRIDGE_ABI_VERSION == 45, "Unexpected bridge ABI");

static void check(orca_result result)
{
    const auto code = result.code;
    std::string message(result.diagnostic.data ? result.diagnostic.data : "");
    orca_result_dispose(&result);
    if (code != ORCA_STATUS_OK)
        throw std::runtime_error("Bridge error " + std::to_string(code) + " " + message);
}

static double seconds(Clock::time_point start, Clock::time_point end)
{
    return std::chrono::duration<double>(end - start).count();
}

static std::ofstream output(const char *name)
{
    std::ofstream stream;
    stream.exceptions(std::ios::failbit | std::ios::badbit);
    stream.open(name);
    stream.precision(12);
    return stream;
}

// This is a separate process, outside the measured interval for both engines.
static void preview(const char *file)
{
    orca_gcode *raw = nullptr;
    check(orca_gcode_load(file, &raw));
    std::unique_ptr<orca_gcode, decltype(&orca_gcode_free)> code(raw, orca_gcode_free);
    orca_toolpath path{};
    check(orca_gcode_toolpath(code.get(), &path));
    std::unique_ptr<orca_toolpath, decltype(&orca_toolpath_dispose)> cleanup(&path, orca_toolpath_dispose);
    if (!path.layer_count || !path.segment_count || !path.layers || !path.segments ||
        path.extruder_count != 1 || !(path.total_volumes[0] > 0))
        throw std::runtime_error("Expected a single-material toolpath");
    uint64_t count = 0;
    for (uint32_t i = 0; i < path.layer_count; ++i) {
        const auto &layer = path.layers[i];
        if (layer.first_segment != count || count + layer.segment_count > path.segment_count)
            throw std::runtime_error("Invalid preview layer range");
        count += layer.segment_count;
    }
    if (count != path.segment_count)
        throw std::runtime_error("Incomplete layer coverage");
    auto out = output("preview.json");
    out << "{\"preview_layers\":" << path.layer_count << ",\"preview_segments\":" << count
        << ",\"preview_mm3\":" << path.total_volumes[0] << "}\n";
    out.close();
}

// ABI 45 emits these two synchronous markers immediately around Print::process().
// Ignore status updates forwarded from workers, even at the same percentages.
struct SlicePhases {
    const std::thread::id caller = std::this_thread::get_id();
    Clock::time_point processing{}, exporting{};
    std::clock_t cpu_start{}, cpu_end{};

    static void progress(int32_t percent, const char *message, void *context) noexcept
    {
        auto &phases = *static_cast<SlicePhases *>(context);
        if (!message || std::this_thread::get_id() != phases.caller)
            return;
        if (percent == 3 && std::strcmp(message, "slicing") == 0) {
            phases.cpu_start = std::clock();
            phases.processing = Clock::now();
        } else if (percent == 98 && std::strcmp(message, "exporting gcode") == 0) {
            phases.exporting = Clock::now();
            phases.cpu_end = std::clock();
        }
    }
};

static int measure(char **argv)
{
    const std::string mode(argv[1]);
    std::unique_ptr<Control> limit;
    if (mode == "serial")
        limit = std::make_unique<Control>(Control::max_allowed_parallelism, 1);
    else if (mode != "auto")
        throw std::runtime_error("Expected serial or auto");
    const auto start = Clock::now();
    check(orca_engine_set_resources_dir(argv[2]));
    orca_presets *bundle = nullptr;
    check(orca_presets_new("data", &bundle));
    std::unique_ptr<orca_presets, decltype(&orca_presets_free)> presets(bundle, orca_presets_free);
    check(orca_presets_select(bundle, argv[4], argv[5], argv[6]));
    check(orca_presets_set_bed_type(bundle, 4)); // ABI 45 Textured PEI Plate
    for (int i = 7; argv[i]; i += 2)
        check(orca_presets_set_value(bundle, 2, argv[i], argv[i + 1]));
    orca_filament_slots slots{};
    check(orca_presets_filament_slots(bundle, &slots));
    const auto colors = slots.count;
    orca_filament_slots_dispose(&slots);
    if (colors != 1)
        throw std::runtime_error("Expected exactly one filament slot");

    const auto configured = Clock::now();
    orca_plater *raw = nullptr;
    check(orca_plater_new(&raw));
    std::unique_ptr<orca_plater, decltype(&orca_plater_free)> plate(raw, orca_plater_free);
    orca_object_id first{};
    orca_revision revision{};
    uint32_t objects{};
    check(orca_plater_import_model(raw, argv[3], 128., 128., &first, &objects, &revision));
    if (objects != 1)
        throw std::runtime_error("Expected one object");

    orca_slice_report report{};
    SlicePhases phases;
    const auto cap = Control::active_value(Control::max_allowed_parallelism);
    const auto arena = tbb::this_task_arena::max_concurrency();
    if (mode == "serial" && (arena != 1 || cap != 1))
        throw std::runtime_error("Serial benchmark requires one arena slot and one thread");
    const auto cpu = std::clock();
    const auto imported = Clock::now();
    auto result = orca_plater_slice_to_gcode_with_presets(
        raw, bundle, "./plate_1.gcode", SlicePhases::progress, &phases, nullptr, &report);
    const auto sliced = Clock::now();
    const auto cpu_end = std::clock();
    check(result);
    std::unique_ptr<orca_slice_report, decltype(&orca_slice_report_dispose)> cleanup(
        &report, orca_slice_report_dispose);
    uint32_t critical = 0;
    for (uint32_t i = 0; i < report.warning_count; ++i) {
        const auto &warning = report.warnings[i];
        std::fprintf(stderr, "Slice warning %d %s %s\n", warning.level,
                     warning.code.data ? warning.code.data : "",
                     warning.message.data ? warning.message.data : "");
        if (warning.level == ORCA_SLICE_WARNING_CRITICAL)
            ++critical;
    }
    if (critical && std::rename("plate_1.gcode", "plate_1.gcode.blocked") != 0)
        throw std::runtime_error("Cannot quarantine critical slice output");
    if (phases.processing < imported || phases.exporting <= phases.processing || phases.exporting > sliced)
        throw std::runtime_error("Missing or unordered Print::process markers");
    auto out = output("phases.json");
    out << "{\"abi\":" << orca_bridge_abi_version() << ",\"tbb_limit\":" << cap
        << ",\"arena_slots\":" << arena
        << ",\"setup_s\":" << seconds(start, configured)
        << ",\"import_s\":" << seconds(configured, imported)
        << ",\"slice_export_s\":" << seconds(imported, sliced)
        << ",\"apply_validate_s\":" << seconds(imported, phases.processing)
        << ",\"print_process_s\":" << seconds(phases.processing, phases.exporting)
        << ",\"export_finalize_s\":" << seconds(phases.exporting, sliced)
        << ",\"critical_warnings\":" << critical
        << ",\"warnings\":" << report.warning_count;
    if (phases.cpu_start != std::clock_t(-1) && phases.cpu_end >= phases.cpu_start)
        out << ",\"print_process_cpu_s\":" << double(phases.cpu_end - phases.cpu_start) / CLOCKS_PER_SEC;
    if (cpu != std::clock_t(-1) && cpu_end >= cpu)
        out << ",\"slice_cpu_s\":" << double(cpu_end - cpu) / CLOCKS_PER_SEC;
    out << "}\n";
    out.close();
    return critical ? 3 : 0;
}

int main(int argc, char **argv)
{
    try {
        if (orca_bridge_abi_version() != ORCA_BRIDGE_ABI_VERSION)
            throw std::runtime_error("Linked ABI mismatch");
        if (argc == 3 && std::string(argv[1]) == "preview")
            preview(argv[2]);
        else if (argc >= 7 && (argc - 7) % 2 == 0) {
            // Thread.cpp waits for one task per arena slot at first slice.
            // global_control alone caps workers but leaves that barrier unchanged.
            if (std::strcmp(argv[1], "serial") == 0)
                return tbb::task_arena(1).execute([&] { return measure(argv); });
            return measure(argv);
        } else
            throw std::runtime_error("Use benchmark.py to supply the pinned test inputs");
        return 0;
    } catch (const std::exception &error) {
        std::fprintf(stderr, "%s\n", error.what());
        return 1;
    }
}
