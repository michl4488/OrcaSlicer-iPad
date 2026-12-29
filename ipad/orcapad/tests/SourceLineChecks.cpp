// SPDX-License-Identifier: AGPL-3.0-only
// Verify physical file lines through the patched OrcaPad bridge.
#include "orca_bridge.h"
#include <filesystem>
#include <fstream>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

static void check(orca_result result, bool expected = true)
{
    const bool ok = result.code == ORCA_STATUS_OK;
    const std::string message(result.diagnostic.data ? result.diagnostic.data : "");
    orca_result_dispose(&result);
    if (ok != expected) throw std::runtime_error("Unexpected bridge status " + message);
}

int main(int argc, char **argv)
try {
    if (argc != 3 || std::filesystem::exists(argv[2])) return 2;
    // Reuse a real OrcaSlicer configuration. The processor rejects partial profiles.
    std::ifstream reference(argv[1]);
    std::ofstream file(argv[2], std::ios::binary);
    uint32_t base = 0;
    bool complete = false;
    for (std::string line; std::getline(reference, line); ) {
        if (line.empty() || line[0] != ';') continue;
        file << line << '\n';
        ++base;
        if (line.find("; CONFIG_BLOCK_END") == 0) { complete = true; break; }
    }
    if (!complete) throw std::runtime_error("Expected an OrcaSlicer reference with a configuration block");
    file << "; source navigation\r\nG90\r\nM83\r\n\r\n;LAYER_CHANGE\r\n"
         << "G1 X10 Y10 Z0.2 F1200\r\n; comment\r\nG1 X20 Y10 E1\r\n"
         << "G1 X20 Y20 E1\r\n;LAYER_CHANGE\r\nG1 Z0.4\r\n"
         << "G1 X10 Y20 E1\r\nG1 X10 Y10 E1";
    file.close();
    if (!file) return 2;
    orca_gcode *handle = nullptr;
    check(orca_gcode_load(argv[2], &handle));
    std::unique_ptr<orca_gcode, decltype(&orca_gcode_free)> owner(handle, orca_gcode_free);
    orca_toolpath path{};
    check(orca_gcode_toolpath(handle, &path));
    std::unique_ptr<orca_toolpath, decltype(&orca_toolpath_dispose)> dispose(&path, orca_toolpath_dispose);
    const auto count = path.segment_count;
    if (count < 5) throw std::runtime_error("Missing movement segments");
    std::vector<uint32_t> ids(count + 1, 999);
    check(ipad_orca_gcode_source_lines(nullptr, ids.data(), count), false);
    check(ipad_orca_gcode_source_lines(handle, nullptr, count), false);
    check(ipad_orca_gcode_source_lines(handle, ids.data(), count - 1), false);
    if (ids[count - 1] != 999) throw std::runtime_error("Short buffer overwritten");
    check(ipad_orca_gcode_source_lines(handle, ids.data(), count + 1), false);
    check(ipad_orca_gcode_source_lines(handle, ids.data(), count));
    if (ids.back() != 999) throw std::runtime_error("Buffer overwritten");
    std::vector<uint32_t> motion;
    float endpoint = 0;
    for (uint32_t i = 0; i < count; ++i) {
        ids[i] -= base;
        const auto &move = path.segments[i];
        if (move.move_type == 8 || move.move_type == 10) {
            if (motion.empty() || motion.back() != ids[i]) motion.push_back(ids[i]);
            if (ids[i] == 8) endpoint = move.end[0];
        }
    }
    if (endpoint != 20) throw std::runtime_error("Wrong command endpoint");
    for (auto id : motion) std::cout << id << " ";
    if (motion != std::vector<uint32_t>{6, 8, 9, 11, 12, 13})
        throw std::runtime_error("Line numbers do not match physical commands");
    std::cout << "source lines and bounded bridge writes passed\n";
    return 0;
} catch (const std::exception &e) {
    std::cerr << e.what() << '\n';
    return 1;
}
